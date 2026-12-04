import 'dart:convert';

import '../../core/rust_core.dart';
import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../../src/rust/api/lyrics.dart' as rust;
import 'artist_match.dart';
import 'community_lyrics.dart';
import 'lrc_parser.dart';
import 'lyrics_disk_cache.dart';
import 'lyrics_language.dart';
import 'netease_translation_source.dart';
import 'qq_music_client.dart';
import 'rich_lyrics_mapper.dart';
import 'translation_source.dart';

typedef QrcDecoder =
    rust.RichLyricsDto? Function(
      String lyricHex,
      String? transHexOrText,
      String? romaHexOrText,
    );

/// QQ 音乐富歌词与中文译词 / 罗马音来源。
///
/// 优先请求加密 QRC + 译文 + 逐词罗马音（`GetPlayLyricInfo` `crypt:1, qrc:1, roma:1`），
/// 经 Rust `decryptAndParseQrc` 解密解析为 `SYLLABLE_SYNCED`；缺失或无法解密时平滑回退到
/// `crypt:0` 明文 Base64 LRC。严格执行歌手 + 曲名 + `±5s` 时长与文本锚定门禁防串歌。
class QqTranslationSource
    implements TranslationSource, OriginalLyricsSource, PronunciationSource {
  final QqMusicClient _client;
  @override
  final LyricsDiskCache? cache;
  final QrcDecoder? qrcDecoder;

  /// 最近一次加载的会话内包体，仅用于 [cachedPronunciation] 零额外请求复用；
  /// 缓存清空（generation 变化）或 [forget] 时立即失效。
  final Map<String, ({int? generation, QqMusicLyrics bundle})> _recentBundles =
      {};

  /// 解密 + 解压 + 解析 QRC 结果，按密文载荷（主 QRC / 译文 / 罗马音）缓存：
  /// 同一首歌的匹配（[_findBundle]）、原文（[findLyrics]）、译文（[find]）与发音
  /// 各自要用一次，只在 UI isolate 上同步跑一次 FFI。
  final Map<(String, String, String), rust.RichLyricsDto?> _decodedQrc = {};
  static const int _maxDecodedQrc = 8;

  QqTranslationSource(
    this._client, {
    this.cache,
    this.qrcDecoder,
  });

  @override
  LyricsProvider get provider => LyricsProvider.qqMusic;

  /// v5：缓存里带上 QQ songmid，供 AMLL TTML DB 按 QQ 曲目补查。
  static String cacheKey(LyricsQuery query) =>
      'qqmusic|v5|${query.trackId.isNotEmpty ? query.trackId : jsonEncode([query.title, query.artist, query.durationMs])}';

  @override
  Future<void> forget(LyricsQuery query) async {
    final key = cacheKey(query);
    _recentBundles.remove(key);
    await cache?.remove(key);
  }

  rust.RichLyricsDto? _decodeQrc(QqMusicLyrics bundle) {
    if (!bundle.hasQrc) return null;
    final key = (bundle.qrcHex, bundle.transHex, bundle.romaHex);
    if (_decodedQrc.containsKey(key)) {
      final hit = _decodedQrc.remove(key);
      _decodedQrc[key] = hit;
      return hit;
    }
    // Rust 尚未就绪时的失败不缓存，就绪后还能解密
    if (qrcDecoder == null && !RustCore.ready) return null;
    final decoded = _decodeQrcUncached(bundle);
    _decodedQrc[key] = decoded;
    while (_decodedQrc.length > _maxDecodedQrc) {
      _decodedQrc.remove(_decodedQrc.keys.first);
    }
    return decoded;
  }

  rust.RichLyricsDto? _decodeQrcUncached(QqMusicLyrics bundle) {
    final trans = bundle.transHex.isEmpty ? null : bundle.transHex;
    final roma = bundle.romaHex.isEmpty ? null : bundle.romaHex;

    rust.RichLyricsDto? invoke(String? t, String? r) {
      final custom = qrcDecoder;
      if (custom != null) {
        try {
          return custom(bundle.qrcHex, t, r);
        } catch (_) {
          return null;
        }
      }
      if (!RustCore.ready) return null;
      try {
        return rust.decryptAndParseQrc(
          lyricHex: bundle.qrcHex,
          transHexOrText: t,
          romaHexOrText: r,
        );
      } catch (_) {
        return null;
      }
    }

    final full = invoke(trans, roma);
    if (full != null) return full;
    if (trans != null || roma != null) {
      // 隔离损坏的 trans/roma 辅助轨：优先保留健康的辅助轨，最差仅解密主 QRC，避免丢弃有效逐字原文
      if (trans != null && roma != null) {
        final withTrans = invoke(trans, null);
        if (withTrans != null) return withTrans;
        final withRoma = invoke(null, roma);
        if (withRoma != null) return withRoma;
      }
      return invoke(null, null);
    }
    return null;
  }

  void _rememberRecent(String key, int? generation, QqMusicLyrics bundle) {
    _recentBundles.remove(key);
    _recentBundles[key] = (generation: generation, bundle: bundle);
    while (_recentBundles.length > 8) {
      _recentBundles.remove(_recentBundles.keys.first);
    }
  }

  @override
  Future<TranslationSourceLookup> find(
    LyricsQuery query,
    List<LyricLine> originals,
  ) async {
    if (originals.isEmpty ||
        query.title.trim().isEmpty ||
        query.artist.trim().isEmpty ||
        !NeteaseTranslationSource.needsTranslation(originals)) {
      return const TranslationSourceLookup(null);
    }
    final loaded = await _loadBundle(query);
    final bundle = loaded.bundle;
    if (bundle == null) {
      return TranslationSourceLookup(null, networkError: loaded.networkError);
    }

    List<LyricLine> refLines;
    List<LyricLine> transLines;
    if (bundle.hasQrc) {
      final dto = _decodeQrc(bundle);
      if (dto == null) return const TranslationSourceLookup(null);
      final mapped = [for (final l in dto.lines) RichLyricsMapper.mapLine(l)];
      refLines = mapped;
      transLines = [
        for (final l in mapped)
          if (l.translation.trim().isNotEmpty)
            LyricLine(startTimeMs: l.startTimeMs, words: l.translation),
      ];
    } else {
      if (bundle.tlyric.isEmpty) return const TranslationSourceLookup(null);
      refLines = LrcParser.parse(bundle.lrc);
      transLines = LrcParser.parse(bundle.tlyric);
    }

    if (transLines.isEmpty || !_hasTextAnchorsFromLines(refLines, originals)) {
      return const TranslationSourceLookup(null);
    }
    // The existing alignment handles offsets, repeated choruses, and duplicate
    // timestamps. QQ adds a text-overlap gate so timing alone cannot match a song.
    final lines = NeteaseTranslationSource.alignParsed(
      refLines,
      transLines,
      originals,
    );
    if (lines == null ||
        !LyricsLanguage.of(
          'und',
          lines.map((l) => l.words).join('\n'),
        ).startsWith('zh')) {
      return const TranslationSourceLookup(null);
    }
    return TranslationSourceLookup(lines);
  }

  List<String>? _extractPronunciation(
    QqMusicLyrics bundle,
    List<LyricLine> originals,
  ) {
    if (originals.isEmpty) return null;
    List<LyricLine> refLines;
    List<LyricLine> pronLines;
    if (bundle.hasQrc) {
      final dto = _decodeQrc(bundle);
      if (dto == null) return null;
      final mapped = [for (final l in dto.lines) RichLyricsMapper.mapLine(l)];
      refLines = mapped;
      pronLines = [
        for (final l in mapped)
          if (l.pronunciation.trim().isNotEmpty)
            LyricLine(startTimeMs: l.startTimeMs, words: l.pronunciation),
      ];
    } else {
      if (bundle.roma.trim().isEmpty) return null;
      refLines = LrcParser.parse(bundle.lrc);
      pronLines = LrcParser.parse(bundle.roma);
    }
    if (pronLines.isEmpty || !_hasTextAnchorsFromLines(refLines, originals)) {
      return null;
    }
    return NeteaseTranslationSource.alignAuxiliary(
      refLines,
      pronLines,
      originals,
    );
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
    if (originals.isEmpty ||
        query.title.trim().isEmpty ||
        query.artist.trim().isEmpty) {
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
  Future<({QqMusicLyrics? bundle, bool networkError})> _loadBundle(
    LyricsQuery query,
  ) async {
    final generation = cache?.generation;
    final key = cacheKey(query);
    final raw = await cache?.read(key);
    final cached = raw == null ? null : QqMusicLyrics.decode(raw);
    if (cached != null) {
      _rememberRecent(key, cache?.generation, cached);
      return (bundle: cached, networkError: false);
    }
    final result = await _findBundle(query);
    if (result.networkError || result.value == null) {
      return (bundle: null, networkError: result.networkError);
    }
    await cache?.write(
      key,
      result.value!.encode(),
      expectedGeneration: generation,
    );
    if (generation == cache?.generation) {
      _rememberRecent(key, cache?.generation, result.value!);
    }
    return (bundle: result.value!, networkError: false);
  }

  /// QQ 音乐自带的原文（含 QRC 逐字、译文与逐词罗马音）：与译文查询共用同一份缓存。
  @override
  Future<SourceLyricsLookup> findLyrics(LyricsQuery query) async {
    if (query.title.trim().isEmpty || query.artist.trim().isEmpty) {
      return const SourceLyricsLookup(null);
    }
    final loaded = await _loadBundle(query);
    final bundle = loaded.bundle;
    if (bundle == null) {
      return SourceLyricsLookup(null, networkError: loaded.networkError);
    }
    final platformId = bundle.mid.isEmpty
        ? null
        : PlatformTrackId.qq(bundle.mid);
    if (bundle.hasQrc) {
      final dto = _decodeQrc(bundle);
      if (dto != null) {
        final rich = RichLyricsMapper.fromDto(
          dto,
          provider: provider,
          stripEarlyCredits: true,
          minNonEmptyLines: CommunityLyrics.minLines,
        );
        if (rich != null) {
          return SourceLyricsLookup(
            CommunityLyrics.stripTitleLine(rich, query),
            platformId: platformId,
          );
        }
      }
    }
    if (bundle.lrc.trim().isEmpty) {
      return const SourceLyricsLookup(null);
    }
    return SourceLyricsLookup(
      CommunityLyrics.stripTitleLine(
        CommunityLyrics.build(
          bundle.lrc,
          bundle.tlyric,
          provider,
          roma: bundle.roma,
        ),
        query,
      ),
      platformId: platformId,
    );
  }

  Future<QqMusicResult<QqMusicLyrics>> _findBundle(LyricsQuery query) async {
    final title = NeteaseTranslationSource.baseTitle(query.title);
    QqMusicSong? candidate;
    for (final keyword in {'$title ${query.primaryArtist}'.trim(), title}) {
      final found = await _client.search(keyword);
      if (found.networkError) {
        return const QqMusicResult(null, networkError: true);
      }
      final matches = (found.value ?? [])
          .where((song) => _matches(song, query))
          .toList();
      // Prefer a matching artist, then the exact requested version over a
      // normalized Live/Remix title. Smartbox itself provides no duration.
      matches.sort((a, b) => _rank(b, query).compareTo(_rank(a, query)));
      if (matches.isNotEmpty) {
        candidate = matches.first;
        break;
      }
    }
    if (candidate == null) return const QqMusicResult(QqMusicLyrics());
    final detail = await _client.detail(candidate.id);
    if (detail.networkError || detail.value == null) {
      return const QqMusicResult(null, networkError: true);
    }
    final song = detail.value!;
    // 详情接口会给日韩等外语歌名附上中文译名（「アイドル (偶像)」），曲名已在搜索结果上比对过
    if (ArtistMatcher.compare(query.artist, song.artists) ==
            ArtistMatch.mismatch ||
        (query.durationMs > 0 &&
            (song.durationMs - query.durationMs).abs() > 5000)) {
      return const QqMusicResult(QqMusicLyrics());
    }
    final mid = song.mid.isNotEmpty ? song.mid : candidate.mid;
    var rich = await _client.lyricRich(song.id, songType: song.songType);
    if (rich.value case final bundle?
        when bundle.hasQrc && _decodeQrc(bundle) == null) {
      // QRC 密文存在但当前无法解密（损坏或 Rust 未就绪）：回退到明文 Base64 LRC
      rich = await _client.lyric(song.id, songType: song.songType);
    }
    final bundle = rich.value;
    if (rich.networkError || bundle == null || mid.isEmpty) return rich;
    return QqMusicResult(bundle.withMid(mid));
  }

  static int _rank(QqMusicSong song, LyricsQuery query) {
    final artist =
        ArtistMatcher.compare(query.artist, song.artists) == ArtistMatch.match
        ? 4
        : 0;
    final title =
        song.title.trim().toLowerCase() == query.title.trim().toLowerCase()
        ? 2
        : (NeteaseTranslationSource.baseTitle(song.title) == song.title.trim()
              ? 1
              : 0);
    return artist + title;
  }

  static bool _matches(QqMusicSong song, LyricsQuery query) =>
      NeteaseTranslationSource.baseTitle(song.title).toLowerCase() ==
          NeteaseTranslationSource.baseTitle(query.title).toLowerCase() &&
      ArtistMatcher.compare(query.artist, song.artists) != ArtistMatch.mismatch;

  static bool _hasTextAnchorsFromLines(
    List<LyricLine> refLines,
    List<LyricLine> originals,
  ) {
    String normalize(String text) => text.toLowerCase().replaceAll(
      RegExp(r'[^\p{L}\p{N}]', unicode: true),
      '',
    );
    final reference = refLines
        .map((line) => normalize(line.words))
        .where((text) => text.isNotEmpty)
        .toSet();
    final texts = originals.map((line) => normalize(line.words)).toList();
    final count = texts.where((text) => text.isNotEmpty).length;
    final anchored = <int>{};
    for (var start = 0; start < texts.length; start++) {
      var joined = '';
      // Match the same bounded, adjacent spans accepted by the alignment. Do
      // not join across interludes or allow timestamps alone to identify a song.
      for (var end = start; end < texts.length && end < start + 3; end++) {
        if (texts[end].isEmpty ||
            originals[end].startTimeMs - originals[start].startTimeMs > 10000) {
          break;
        }
        joined += texts[end];
        if (reference.contains(joined)) {
          anchored.addAll([for (var i = start; i <= end; i++) i]);
        }
      }
    }
    return count > 0 && anchored.length >= count * 0.4;
  }
}
