import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import 'artist_match.dart';
import 'community_lyrics.dart';
import 'lrc_parser.dart';
import 'lyric_script.dart';
import 'lyrics_disk_cache.dart';
import 'lyrics_language.dart';
import 'lyrics_title.dart';
import 'netease_client.dart';
import 'rich_lyrics_mapper.dart';
import 'translation_merge.dart';
import 'translation_source.dart';

/// 一次译文查询的结果：[lines] 为 null 表示没找到（含「这首歌没有译文」这种确定结果）；
/// [networkError] 表示没找到可能只是网络问题，调用方不缓存本次结果。
typedef NeteaseTranslationLookup = TranslationSourceLookup;

/// 从网易云音乐获取逐字 YRC / 逐行 LRC 原文、社区译文与罗马音发音。
///
/// 流程：缓存命中直接解析/对齐 → 否则「曲名 + 主唱」搜索 →（无结果就只按曲名）→ 按曲名一致
///（去掉版本后缀后比，见 [baseTitle]）、歌手对上、时长接近挑歌 → 取 `/api/song/lyric/v1`
///（`yrc` / `ytlrc` / `yromalrc` / `lrc` / `tlyric` / `romalrc`）→ 解析或对齐到现有原文行。
///
/// 对齐（网易云译文的时间轴对应它自己的原文，与 Spotify 的不一定重合）：
/// 1. 文本锚定：译文行先按时间贴到网易云原文行，再按歌词文字贴回我们的原文行；
///    网易云合句可匹配最多三句连续原文，只有译文分隔明确时才拆分，不改原文时间轴；
///    同一句歌词出现多次（副歌）时贴到时间最近的那次——先用只出现一次的句子估出两条时间轴的
///    整体偏移，再按偏移校正后的时间就近挑，某次副歌缺译文时不会把后面的译文整体前移；
/// 2. 时间近邻兜底：没锚上的译文按（偏移校正后）±1.5 秒就近贴到还没译文的原文行；
/// 3. 原文匹配率低于 [_minCoverage] 视为歌配错了，全盘放弃；原样外语不冒充中文译文。
class NeteaseTranslationSource
    implements TranslationSource, OriginalLyricsSource, PronunciationSource {
  @override
  LyricsProvider get provider => LyricsProvider.netease;

  final NeteaseClient _client;

  /// 本地缓存（可空：测试或不需要持久化时），存的是网易云的 `lrc` / `tlyric` / `yrc` 等原文。
  @override
  final LyricsDiskCache? cache;
  final Future<void> Function(Duration) _sleep;

  /// 最近一次加载的会话内包体，仅用于 [cachedPronunciation] 零额外请求复用。
  final Map<String, ({int? generation, NeteaseLyricBundle bundle})>
  _recentBundles = {};

  NeteaseTranslationSource(
    this._client, {
    this.cache,
    Future<void> Function(Duration)? sleep,
  }) : _sleep = sleep ?? Future.delayed;

  /// 至少匹配的非空原文行比例。原样保留的外语可确认对齐，但不作为译文显示。
  static const double _minCoverage = 0.4;

  /// 中文原文不查译文：网易云上中文歌基本没有 tlyric，跳过能为绝大多数曲目省掉两次请求。
  static bool needsTranslation(List<LyricLine> originals) =>
      lyricLang(TranslationMerge.originalText(originals)) != LyricLang.zh;

  /// 缓存键：优先用 Spotify 曲目 ID（同一首歌多次搜歌结果不变，对齐在读取时重算）。
  /// v4：升级至 `/api/song/lyric/v1`（含逐字 YRC、`ytlrc`、`yromalrc`、`romalrc`）。
  /// v5：缓存里带上网易云歌曲 ID，供 AMLL TTML DB 按网易云曲目补查。
  static String cacheKey(LyricsQuery q) => q.trackId.isNotEmpty
      ? 'netease|v5|${q.trackId}'
      : 'netease|v5|${q.title} ${q.artist}';

  /// 删除这首歌的本地译文缓存（「重新获取歌词」）。
  @override
  Future<void> forget(LyricsQuery cacheKeyHint) async {
    final key = cacheKey(cacheKeyHint);
    _recentBundles.remove(key);
    await cache?.remove(key);
  }

  void _rememberRecent(String key, int? generation, NeteaseLyricBundle bundle) {
    _recentBundles.remove(key);
    _recentBundles[key] = (generation: generation, bundle: bundle);
    while (_recentBundles.length > 8) {
      _recentBundles.remove(_recentBundles.keys.first);
    }
  }

  /// 为 [originals] 查译文；返回的译文行与 [originals] 按下标一一对应（见 [NeteaseTranslationLookup.lines]）。
  @override
  Future<NeteaseTranslationLookup> find(
    LyricsQuery query,
    List<LyricLine> originals,
  ) async {
    if (originals.isEmpty || !needsTranslation(originals))
      return const NeteaseTranslationLookup(null);

    final loaded = await _loadBundle(query);
    final bundle = loaded.bundle;
    if (bundle == null) {
      return NeteaseTranslationLookup(null, networkError: loaded.networkError);
    }

    final tlyric = bundle.tlyric.trim().isNotEmpty
        ? bundle.tlyric
        : bundle.ytlrc;
    if (tlyric.trim().isEmpty) return const NeteaseTranslationLookup(null);
    if (bundle.lrc.trim().isNotEmpty) {
      return NeteaseTranslationLookup(align(bundle.lrc, tlyric, originals));
    }
    if (bundle.yrc.trim().isNotEmpty) {
      final parsedYrc = RichLyricsMapper.parseYrc(
        bundle.yrc,
        provider: provider,
        stripEarlyCredits: false,
      );
      if (parsedYrc != null) {
        return NeteaseTranslationLookup(
          alignParsed(parsedYrc.lines, LrcParser.parse(tlyric), originals),
        );
      }
    }
    return const NeteaseTranslationLookup(null);
  }

  List<String>? _extractPronunciation(
    NeteaseLyricBundle bundle,
    List<LyricLine> originals,
  ) {
    if (originals.isEmpty) return null;
    final roma = bundle.romalrc.trim().isNotEmpty
        ? bundle.romalrc
        : bundle.yromalrc;
    if (roma.trim().isEmpty) return null;
    List<LyricLine> refLines = bundle.lrc.trim().isNotEmpty
        ? LrcParser.parse(bundle.lrc)
        : const [];
    if (refLines.isEmpty && bundle.yrc.trim().isNotEmpty) {
      refLines =
          RichLyricsMapper.parseYrc(
            bundle.yrc,
            provider: provider,
            stripEarlyCredits: false,
          )?.lines ??
          const [];
    }
    return alignAuxiliary(refLines, LrcParser.parse(roma), originals);
  }

  @override
  List<String>? cachedPronunciation(
    LyricsQuery query,
    List<LyricLine> originals,
  ) {
    final key = cacheKey(query);
    final hit = _recentBundles[key];
    if (hit == null || hit.generation != cache?.generation) return null;
    return _extractPronunciation(hit.bundle, originals);
  }

  @override
  Future<PronunciationSourceLookup> findPronunciation(
    LyricsQuery query,
    List<LyricLine> originals,
  ) async {
    if (originals.isEmpty || query.title.trim().isEmpty) {
      return const PronunciationSourceLookup(null);
    }
    final loaded = await _loadBundle(query);
    final bundle = loaded.bundle;
    if (bundle == null) {
      return PronunciationSourceLookup(null, networkError: loaded.networkError);
    }
    return PronunciationSourceLookup(_extractPronunciation(bundle, originals));
  }

  /// 读缓存，未命中则搜歌取词并写缓存；[bundle] 为 null 表示没有可用结果。
  Future<({NeteaseLyricBundle? bundle, bool networkError})> _loadBundle(
    LyricsQuery query,
  ) async {
    final cacheGeneration = cache?.generation;
    final key = cacheKey(query);
    final hit = await cache?.read(key);
    if (hit != null) {
      final cached = NeteaseLyricBundle.decode(hit);
      if (cached != null) {
        _rememberRecent(key, cache?.generation, cached);
        return (bundle: cached, networkError: false);
      }
    }
    final song = await _findSong(query);
    if (song.value == null) {
      // 搜到了但没有对得上的歌也是确定结果（存空 bundle），免得每次启动都重搜；网络问题不缓存
      if (!song.networkError) {
        await cache?.write(
          key,
          const NeteaseLyricBundle().encode(),
          expectedGeneration: cacheGeneration,
        );
      }
      return (bundle: null, networkError: song.networkError);
    }
    final lyric = await _client.lyric(song.value!.id);
    if (lyric.value == null) {
      return (bundle: null, networkError: lyric.networkError);
    }
    final bundle = lyric.value!.withSongId('${song.value!.id}');
    // 「这首网易云歌没有译文」也是确定结果，一并缓存（重新获取歌词可强制刷新）
    await cache?.write(
      key,
      bundle.encode(),
      expectedGeneration: cacheGeneration,
    );
    if (cacheGeneration == cache?.generation) {
      _rememberRecent(key, cache?.generation, bundle);
    }
    return (bundle: bundle, networkError: false);
  }

  /// 网易云自带的原文（优先解析逐字 YRC + `ytlrc` + `yromalrc`，无 YRC 时回退至 LRC）：
  /// 与译文查询共用同一份缓存。
  @override
  Future<SourceLyricsLookup> findLyrics(LyricsQuery query) async {
    if (query.title.trim().isEmpty) return const SourceLyricsLookup(null);
    final loaded = await _loadBundle(query);
    final bundle = loaded.bundle;
    if (bundle == null) {
      return SourceLyricsLookup(null, networkError: loaded.networkError);
    }
    final platformId = bundle.songId.isEmpty
        ? null
        : PlatformTrackId.netease(bundle.songId);
    if (bundle.yrc.trim().isNotEmpty) {
      final rich = _buildFromYrc(bundle);
      if (rich != null) {
        return SourceLyricsLookup(
          CommunityLyrics.stripTitleLine(rich, query),
          platformId: platformId,
        );
      }
    }
    return SourceLyricsLookup(
      CommunityLyrics.stripTitleLine(
        CommunityLyrics.build(
          bundle.lrc,
          bundle.tlyric,
          provider,
          roma: bundle.romalrc,
        ),
        query,
      ),
      platformId: platformId,
    );
  }

  SpotifyLyrics? _buildFromYrc(NeteaseLyricBundle bundle) {
    final romaLrc = bundle.yromalrc.trim().isNotEmpty
        ? bundle.yromalrc
        : (bundle.romalrc.trim().isNotEmpty ? bundle.romalrc : null);
    final transLrc = bundle.ytlrc.trim().isNotEmpty
        ? bundle.ytlrc
        : (bundle.tlyric.trim().isNotEmpty ? bundle.tlyric : null);

    // 先不带译文解析一次确认原文语言，避免中文歌把无关文本挂进译文槽
    final base = RichLyricsMapper.parseYrc(
      bundle.yrc,
      romaLrc: romaLrc,
      provider: provider,
      stripEarlyCredits: true,
      minNonEmptyLines: CommunityLyrics.minLines,
    );
    if (base == null) return null;

    final lang = lyricLang(TranslationMerge.originalText(base.lines));
    if (transLrc == null || lang == LyricLang.zh) {
      return base;
    }

    final withTrans = RichLyricsMapper.parseYrc(
      bundle.yrc,
      translationLrc: transLrc,
      romaLrc: romaLrc,
      provider: provider,
      stripEarlyCredits: true,
      minNonEmptyLines: CommunityLyrics.minLines,
    );
    if (withTrans != null &&
        withTrans.lines.any((l) => l.translation.trim().isNotEmpty) &&
        LyricsLanguage.of(
          'und',
          withTrans.lines.map((l) => l.translation).join('\n'),
        ).startsWith('zh')) {
      return withTrans;
    }

    // 若 `tlyric` 与 `yrc` 存在超过 500ms 的整体偏移，用文本锚定对齐补挂译文（保留全部逐字字段）
    if (bundle.lrc.trim().isNotEmpty && bundle.tlyric.trim().isNotEmpty) {
      final aligned = align(bundle.lrc, bundle.tlyric, base.lines);
      if (aligned != null &&
          LyricsLanguage.of(
            'und',
            aligned.map((l) => l.words).join('\n'),
          ).startsWith('zh')) {
        return SpotifyLyrics(
          syncType: base.syncType,
          language: base.language,
          provider: base.provider,
          translationProvider: provider,
          alternatives: base.alternatives,
          songwriters: base.songwriters,
          lines: [
            for (final (i, l) in base.lines.indexed)
              l.copyWith(translation: aligned[i].words),
          ],
        );
      }
    }
    return base;
  }
  /// 挑歌：曲名完全一致（网易云歌名通常不带版本后缀），多位艺人逐一比对，
  /// 两边都有时长时要求相差 ≤ 5 秒。
  Future<NeteaseResponse<NeteaseSong>> _findSong(LyricsQuery query) async {
    var networkError = false;
    var first = true;
    Future<NeteaseResponse<List<NeteaseSong>>> search(String keyword) async {
      if (!first) await _sleep(const Duration(milliseconds: 300));
      first = false;
      final res = await _client.search(keyword);
      networkError |= res.networkError;
      return res;
    }

    final title = baseTitle(query.title);
    var songs =
        (await search('$title ${query.primaryArtist}')).value ??
        const <NeteaseSong>[];
    // 只按曲名重搜是给「没搜到」用的：第一次就网络错误（断网 / 风控冷却中）时重搜也是白等，结果反正不缓存
    if (pickSong(songs, query) == null && !networkError)
      songs = (await search(title)).value ?? const <NeteaseSong>[];
    final pick = pickSong(songs, query);
    return NeteaseResponse(pick, networkError: pick == null && networkError);
  }

  /// 版本标记：Spotify 曲名常带「 - Remastered 2011」「 - Live」「(feat. X)」，网易云多半只有原曲名。
  static final RegExp _versionWord = RegExp(
    r'\b(?:feat|ft|with|remaster\w*|live|version|ver|edit|re-?mix|mix|mono|stereo|acoustic|unplugged|'
    r'from|deluxe|radio|explicit|clean|bonus|demo|single|album|extended|session)\b',
    caseSensitive: false,
  );
  static final RegExp _dashSuffix = RegExp(r'\s+[-–—]\s+(.+)$');
  static final RegExp _bracketed = RegExp(r'\s*[\(\[（【]([^\)\]）】]*)[\)\]）】]');

  /// 去掉版本后缀的曲名（保留大小写，搜索用）：「 - xxx」后缀与括号段只在含版本标记时去掉，
  /// 「Lemon（Cover 米津玄师）」「（伴奏）」这类不是同一份歌词的不动，挑歌时自然对不上。
  static String baseTitle(String title) {
    var t = LyricsTitle.search(title);
    final dash = _dashSuffix.firstMatch(t);
    if (dash != null && _versionWord.hasMatch(dash.group(1)!))
      t = t.substring(0, dash.start);
    t = t.replaceAllMapped(
      _bracketed,
      (m) => _versionWord.hasMatch(m.group(1)!) ? '' : m.group(0)!,
    );
    t = t.trim();
    return t.isEmpty ? title.trim() : t;
  }

  /// 从搜索结果里挑出对应曲目；都没有把握返回 null（配错歌的译文比没有更糟）。
  /// 曲名去版本后缀后一致即可（remix / live 等不同版本靠时长区分），完全一致的优先、原版次之。
  static NeteaseSong? pickSong(List<NeteaseSong> songs, LyricsQuery query) {
    final wanted = baseTitle(query.title).toLowerCase();
    NeteaseSong? best;
    var bestScore = -1;
    for (final s in songs) {
      if (baseTitle(s.name).toLowerCase() != wanted) continue;
      // 歌手可比且对不上：同名的另一首歌（与 LRCLIB 选词同一标准）
      if (ArtistMatcher.compare(query.artist, s.artists) ==
          ArtistMatch.mismatch)
        continue;
      // 曲名完全一致最优先；其次网易云这条本身不带版本标记（原版，而不是 Live / Remix）
      var score =
          s.name.trim().toLowerCase() == query.title.trim().toLowerCase()
          ? 2
          : (baseTitle(s.name) == s.name.trim() ? 1 : 0);
      if (ArtistMatcher.compare(query.artist, s.artists) == ArtistMatch.match)
        score += 4;
      if (query.durationMs > 0 && s.durationMs > 0) {
        final dd = (s.durationMs - query.durationMs).abs();
        if (dd > 5000) continue; // 曲名相同的不同版本 / 不同歌
        score += 2;
      }
      if (score > bestScore) {
        bestScore = score;
        best = s;
      }
    }
    return best;
  }

  /// 把网易云 `tlyric` 对齐到我们的原文行；匹配不足或没有真正译词返回 null。
  /// 返回与 [originals] 等长、按下标对应的译文行（没有译文的为空串，含原文里的间奏空行）。
  static List<LyricLine>? align(
    String lrc,
    String tlyric,
    List<LyricLine> originals,
  ) => alignParsed(LrcParser.parse(lrc), LrcParser.parse(tlyric), originals);

  /// 使用已解析的参考原文行与译文行对齐到 [originals]（供 QRC / YRC 与 LRC 共用）。
  static List<LyricLine>? alignParsed(
    List<LyricLine> refLines,
    List<LyricLine> rawTransLines,
    List<LyricLine> originals,
  ) {
    final transLines = rawTransLines
        .where((l) => l.words.trim().isNotEmpty && l.words.trim() != '//')
        .toList();
    // 非空原文行及其在 originals 里的下标
    final originalIdx = [
      for (final (i, l) in originals.indexed)
        if (_normalize(l.words).isNotEmpty) i,
    ];
    final originalLines = [for (final i in originalIdx) originals[i]];
    if (transLines.isEmpty || originalLines.isEmpty) return null;

    final attached = <int, String>{}; // originalLines 索引 → 译文
    final usedOriginals = <int>{};
    final usedTrans = <int>{};

    // 1. 文本锚定：译文 →（同一时间桶）→ 网易云原文 →（文字相同）→ 我们的原文
    final byText = <String, List<({int start, int end})>>{};
    for (var i = 0; i < originalLines.length; i++) {
      var joined = '';
      // 只跨真正相邻、时间接近的原文，不跨空行 / 间奏，也不拼接整段副歌。
      for (var end = i; end < originalLines.length && end < i + 3; end++) {
        if (originalIdx[end] != originalIdx[i] + end - i ||
            originalLines[end].startTimeMs - originalLines[i].startTimeMs >
                10000) {
          break;
        }
        joined += _normalize(originalLines[end].words);
        byText.putIfAbsent(joined, () => []).add((start: i, end: end));
      }
    }
    // 与网易云原文共享时间桶（0.5 秒）的行即其原文
    final refTexts = [
      for (final trans in transLines)
        {
          for (final r in refLines)
            if ((r.startTimeMs / 500).round() ==
                    (trans.startTimeMs / 500).round() &&
                r.words.trim().isNotEmpty)
              _normalize(r.words),
        },
    ];

    // 两条时间轴的整体偏移（我们的 − 网易云的）：取只出现一次的句子算中位数，副歌按它校正后就近挑
    final deltas = <int>[
      for (final (ti, trans) in transLines.indexed)
        for (final text in refTexts[ti])
          if (byText[text]?.length == 1)
            originalLines[byText[text]!.single.start].startTimeMs -
                trans.startTimeMs,
    ]..sort();
    final offset = deltas.isEmpty ? 0 : deltas[deltas.length ~/ 2];

    for (final (ti, trans) in transLines.indexed) {
      final expected = trans.startTimeMs + offset;
      for (final text in refTexts[ti]) {
        ({int start, int end})? best;
        for (final span in byText[text] ?? const []) {
          if ([
            for (var i = span.start; i <= span.end; i++) i,
          ].any(usedOriginals.contains)) {
            continue;
          }
          if (best == null ||
              (originalLines[span.start].startTimeMs - expected).abs() <
                  (originalLines[best.start].startTimeMs - expected).abs()) {
            best = span;
          }
        }
        if (best == null) continue;
        usedTrans.add(ti);
        final parts = _splitTranslation(
          trans.words,
          originalLines.sublist(best.start, best.end + 1),
        );
        for (var i = best.start; i <= best.end; i++) {
          // 包括没有译词的英文片段：该位置已匹配，不能再被时间兜底占用。
          usedOriginals.add(i);
          attached[i] = parts[i - best.start];
        }
        break;
      }
    }

    // 2. 时间近邻兜底：偏移校正后 ±1500ms 内最近且未占用的原文行
    for (final (ti, trans) in transLines.indexed) {
      if (usedTrans.contains(ti)) continue;
      var best = -1, bestDelta = 1501;
      for (var i = 0; i < originalLines.length; i++) {
        if (usedOriginals.contains(i)) continue;
        final delta =
            (originalLines[i].startTimeMs - trans.startTimeMs - offset).abs();
        if (delta < bestDelta) {
          bestDelta = delta;
          best = i;
        }
      }
      if (best >= 0) {
        usedOriginals.add(best);
        usedTrans.add(ti);
        attached[best] = _translatedText(
          trans.words,
          originalLines[best].words,
        );
      }
    }

    if (usedOriginals.length < originalLines.length * _minCoverage ||
        attached.values.every((text) => text.isEmpty)) {
      return null;
    }
    final byOriginal = {
      for (final e in attached.entries) originalIdx[e.key]: e.value,
    };
    return [
      for (final (i, l) in originals.indexed)
        LyricLine(startTimeMs: l.startTimeMs, words: byOriginal[i] ?? ''),
    ];
  }

  /// 将行级发音 / 罗马音对齐到 [originals]（支持文本锚定 + 偏移校正时间近邻，不限制汉字文种）。
  ///
  /// 返回与 [originals] 等长的字符串列表；覆盖不足或全部与原文相同时返回 null。
  static List<String>? alignAuxiliary(
    List<LyricLine> refLines,
    List<LyricLine> rawAuxLines,
    List<LyricLine> originals,
  ) {
    final auxLines = rawAuxLines
        .where((l) => l.words.trim().isNotEmpty && l.words.trim() != '//')
        .toList();
    final originalIdx = [
      for (final (i, l) in originals.indexed)
        if (_normalize(l.words).isNotEmpty) i,
    ];
    final originalLines = [for (final i in originalIdx) originals[i]];
    if (auxLines.isEmpty || originalLines.isEmpty) return null;

    final attached = <int, String>{};
    final usedOriginals = <int>{};
    final usedAux = <int>{};

    final byText = <String, List<int>>{};
    for (var i = 0; i < originalLines.length; i++) {
      final norm = _normalize(originalLines[i].words);
      if (norm.isNotEmpty) {
        byText.putIfAbsent(norm, () => []).add(i);
      }
    }

    final refTexts = [
      for (final aux in auxLines)
        {
          for (final r in refLines)
            if ((r.startTimeMs / 500).round() ==
                    (aux.startTimeMs / 500).round() &&
                r.words.trim().isNotEmpty)
              _normalize(r.words),
        },
    ];

    final deltas = <int>[
      for (final (ai, aux) in auxLines.indexed)
        for (final text in refTexts[ai])
          if (byText[text]?.length == 1)
            originalLines[byText[text]!.single].startTimeMs - aux.startTimeMs,
    ]..sort();
    final offset = deltas.isEmpty ? 0 : deltas[deltas.length ~/ 2];

    for (final (ai, aux) in auxLines.indexed) {
      final expected = aux.startTimeMs + offset;
      for (final text in refTexts[ai]) {
        int? best;
        for (final idx in byText[text] ?? const []) {
          if (usedOriginals.contains(idx)) continue;
          if (best == null ||
              (originalLines[idx].startTimeMs - expected).abs() <
                  (originalLines[best].startTimeMs - expected).abs()) {
            best = idx;
          }
        }
        if (best == null) continue;
        usedAux.add(ai);
        usedOriginals.add(best);
        attached[best] = aux.words.trim();
        break;
      }
    }

    for (final (ai, aux) in auxLines.indexed) {
      if (usedAux.contains(ai)) continue;
      var best = -1, bestDelta = 1501;
      for (var i = 0; i < originalLines.length; i++) {
        if (usedOriginals.contains(i)) continue;
        final delta =
            (originalLines[i].startTimeMs - aux.startTimeMs - offset).abs();
        if (delta < bestDelta) {
          bestDelta = delta;
          best = i;
        }
      }
      if (best >= 0) {
        usedOriginals.add(best);
        usedAux.add(ai);
        attached[best] = aux.words.trim();
      }
    }

    if (usedOriginals.length < originalLines.length * _minCoverage) {
      return null;
    }
    final hasDistinct = attached.entries.any(
      (e) =>
          e.value.isNotEmpty &&
          _normalize(e.value) != _normalize(originalLines[e.key].words),
    );
    if (!hasDistinct) return null;

    final byOriginal = {
      for (final e in attached.entries) originalIdx[e.key]: e.value,
    };
    return List<String>.unmodifiable([
      for (var i = 0; i < originals.length; i++) byOriginal[i] ?? '',
    ]);
  }

  static final _letters = RegExp(r'[\p{L}\p{N}]', unicode: true);
  static final _nonLetters = RegExp(r'[^\p{L}\p{N}]', unicode: true);
  static final _clauseBreak = RegExp(r'[\s　，,。！？!?；;／/|]+');
  static final _edgePunctuation = RegExp(
    r'^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$',
    unicode: true,
  );

  static String _normalize(String text) =>
      text.toLowerCase().replaceAll(_nonLetters, '');

  /// tlyric 是中文社区译词；原样外语和纯罗马音不是中文翻译。
  static String _translatedText(String text, String original) =>
      ScriptCounts.of(text)[Script.han] > 0 &&
          _normalize(text) != _normalize(original)
      ? text.trim()
      : '';

  static List<String> _splitTranslation(
    String text,
    List<LyricLine> originals,
  ) {
    final result = List.filled(originals.length, '');
    var start = 0, end = originals.length - 1;
    var remaining = text.trim();
    // 合句里未翻译的英文常被原样放在首尾。先按原文证明其边界，
    // 避免把英文逐词按空格切开，或把下一句英文留在上一句中文下面。
    while (start < end) {
      final afterHead = _removeCopiedEdge(remaining, originals[start].words);
      if (afterHead != null) {
        remaining = afterHead;
        start++;
        continue;
      }
      final beforeTail = _removeCopiedEdge(
        remaining,
        originals[end].words,
        tail: true,
      );
      if (beforeTail == null) break;
      remaining = beforeTail;
      end--;
    }
    if (start == end) {
      result[start] = _translatedText(remaining, originals[start].words);
      return result;
    }
    final clauses = remaining
        .split(_clauseBreak)
        .where((part) => _normalize(part).isNotEmpty)
        .toList();
    if (clauses.length == end - start + 1 &&
        clauses.every((part) => ScriptCounts.of(part)[Script.han] > 0)) {
      for (var i = start; i <= end; i++) {
        result[i] = _translatedText(clauses[i - start], originals[i].words);
      }
    } else {
      // 没有明确分隔时保留完整译句，不按字数均分或凭空补译。
      result[start] = _translatedText(remaining, originals[start].words);
    }
    return result;
  }

  static String? _removeCopiedEdge(
    String text,
    String original, {
    bool tail = false,
  }) {
    final needle = _normalize(original);
    final normalized = _normalize(text);
    if (needle.isEmpty ||
        !(tail ? normalized.endsWith(needle) : normalized.startsWith(needle))) {
      return null;
    }
    final letters = _letters.allMatches(text).toList();
    final count = _letters.allMatches(original).length;
    if (count == 0 || count > letters.length) return null;
    final cut = tail
        ? letters[letters.length - count].start
        : letters[count - 1].end;
    // Oh（哦）之类是原文加译注，而不是未翻译的 Oh；保留整个词组。
    if (tail
        ? RegExp(r'[（(【\[]\s*$').hasMatch(text.substring(0, cut))
        : RegExp(r'^\s*[（(【\[]').hasMatch(text.substring(cut))) {
      return null;
    }
    // 不把单词后缀（例如 heart 中的 art）误当成独立的未译原文。
    if (cut > 0 && cut < text.length) {
      Script? wordScript(int code) =>
          code >= 0x30 && code <= 0x39 ? Script.latin : scriptOf(code);
      final left = wordScript(text.codeUnitAt(cut - 1));
      final right = wordScript(text.codeUnitAt(cut));
      if (left != null && left == right) return null;
    }
    final copied = tail ? text.substring(cut) : text.substring(0, cut);
    if (_normalize(copied) != needle) return null;
    return (tail ? text.substring(0, cut) : text.substring(cut))
        .replaceAll(_edgePunctuation, '')
        .trim();
  }
}
