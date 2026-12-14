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

/// Result of one translation lookup: [lines] is null when nothing was found
/// (including a definite "this track has no translation"); [networkError]
/// means the miss may just be a network problem, so callers don't cache it.
typedef NeteaseTranslationLookup = TranslationSourceLookup;

/// Fetches word-synced YRC / line-synced LRC originals, community translations
/// and romanized pronunciation from NetEase Cloud Music.
///
/// Flow: on a cache hit, parse/align directly → otherwise search "title + lead
/// artist" → (if empty, title only) → pick a track whose title matches (after
/// stripping version suffixes, see [baseTitle]), whose artist matches and whose
/// duration is close → fetch `/api/song/lyric/v1` (`yrc` / `ytlrc` /
/// `yromalrc` / `lrc` / `tlyric` / `romalrc`) → parse, or align to the existing
/// original lines.
///
/// Alignment (NetEase translation timestamps follow NetEase's own original,
/// which doesn't necessarily line up with Spotify's):
/// 1. Text anchoring: translation lines are first attached to NetEase original
///    lines by time, then mapped back to our original lines by lyric text.
///    A merged NetEase line may match up to three consecutive original lines,
///    and is split only when the translation has clear separators; original
///    timestamps are never changed. When the same line occurs several times
///    (a chorus), it is attached to the closest occurrence in time: lines that
///    occur only once estimate the overall offset between the two timelines,
///    and the pick uses offset-corrected times, so a chorus missing its
///    translation doesn't shift all later translations forward.
/// 2. Nearest-time fallback: unanchored translations attach to the nearest
///    original line without a translation within ±1.5 s (offset-corrected).
/// 3. If the original match rate is below [_minCoverage], the track is treated
///    as a mismatch and everything is dropped; untranslated foreign text is
///    never passed off as a Chinese translation.
class NeteaseTranslationSource
    implements TranslationSource, OriginalLyricsSource, PronunciationSource {
  @override
  LyricsProvider get provider => LyricsProvider.netease;

  final NeteaseClient _client;

  /// Local cache (nullable: for tests or when persistence isn't needed);
  /// stores NetEase's raw `lrc` / `tlyric` / `yrc` etc.
  @override
  final LyricsDiskCache? cache;
  final Future<void> Function(Duration) _sleep;

  /// Bundles loaded in this session, used only so [cachedPronunciation] can
  /// reuse them without extra requests.
  final Map<String, ({int? generation, NeteaseLyricBundle bundle})>
  _recentBundles = {};

  NeteaseTranslationSource(
    this._client, {
    this.cache,
    Future<void> Function(Duration)? sleep,
  }) : _sleep = sleep ?? Future.delayed;

  /// Minimum ratio of non-empty original lines that must match. Foreign text
  /// kept as-is can confirm alignment but is not shown as a translation.
  static const double _minCoverage = 0.4;

  /// Chinese originals skip the translation lookup: Chinese songs on NetEase
  /// almost never have a tlyric, so skipping saves two requests for most
  /// tracks.
  static bool needsTranslation(List<LyricLine> originals) =>
      lyricLang(TranslationMerge.originalText(originals)) != LyricLang.zh;

  /// Cache key: prefers the Spotify track ID (search results for a track don't
  /// change; alignment is recomputed on read).
  /// v4: moved to `/api/song/lyric/v1` (with word-synced YRC, `ytlrc`,
  /// `yromalrc`, `romalrc`).
  /// v5: the cache includes the NetEase track ID so AMLL TTML DB can look up by
  /// NetEase track.
  static String cacheKey(LyricsQuery q) => q.trackId.isNotEmpty
      ? 'netease|v5|${q.trackId}'
      : 'netease|v5|${q.title} ${q.artist}';

  /// Deletes this track's local translation cache ("refetch lyrics").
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

  /// Looks up translations for [originals]; returned lines map one-to-one to
  /// [originals] by index (see [NeteaseTranslationLookup.lines]).
  @override
  Future<NeteaseTranslationLookup> find(
    LyricsQuery query,
    List<LyricLine> originals,
  ) async {
    if (originals.isEmpty || !needsTranslation(originals)) {
      return const NeteaseTranslationLookup(null);
    }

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

  /// Reads the cache; on a miss, searches and fetches lyrics and writes the
  /// cache. A null [bundle] means no usable result.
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
      // Finding results but no matching track is also a definite result
      // (store an empty bundle) so we don't search again on every launch;
      // network problems are not cached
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
    // "This NetEase track has no translation" is also a definite result and
    // is cached too (refetching lyrics can force a refresh)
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

  /// NetEase's own original lyrics (prefers word-synced YRC + `ytlrc` +
  /// `yromalrc`, falling back to LRC when there is no YRC); shares the cache
  /// with translation lookups.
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

    // Parse once without translations first to detect the original language,
    // so Chinese songs don't get unrelated text in the translation slot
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

    // If `tlyric` and `yrc` are offset by more than 500ms overall, attach
    // translations via text-anchored alignment (keeping all word-level fields)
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

  /// Picks a track: the title must match exactly (NetEase titles usually have
  /// no version suffix), artists are compared one by one, and when both sides
  /// have a duration they must be within 5 seconds.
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
    // The title-only retry is for "no results": if the first search already
    // hit a network error (offline / rate-limit cooldown), retrying just waits
    // for nothing, and the result isn't cached anyway
    if (pickSong(songs, query) == null && !networkError) {
      songs = (await search(title)).value ?? const <NeteaseSong>[];
    }
    final pick = pickSong(songs, query);
    return NeteaseResponse(pick, networkError: pick == null && networkError);
  }

  /// Version markers: Spotify titles often carry " - Remastered 2011",
  /// " - Live", "(feat. X)", while NetEase usually has just the original title.
  static final RegExp _versionWord = RegExp(
    r'\b(?:feat|ft|with|remaster\w*|live|version|ver|edit|re-?mix|mix|mono|stereo|acoustic|unplugged|'
    r'from|deluxe|radio|explicit|clean|bonus|demo|single|album|extended|session)\b',
    caseSensitive: false,
  );
  static final RegExp _dashSuffix = RegExp(r'\s+[-–—]\s+(.+)$');
  static final RegExp _bracketed = RegExp(r'\s*[\(\[（【]([^\)\]）】]*)[\)\]）】]');

  /// Title with version suffixes removed (case preserved, used for search):
  /// " - xxx" suffixes and bracketed parts are removed only when they contain a
  /// version marker. Things like `Lemon（Cover 米津玄师）` or `（伴奏）` are not the
  /// same lyrics, so they're left alone and naturally fail to match.
  static String baseTitle(String title) {
    var t = LyricsTitle.search(title);
    final dash = _dashSuffix.firstMatch(t);
    if (dash != null && _versionWord.hasMatch(dash.group(1)!)) {
      t = t.substring(0, dash.start);
    }
    t = t.replaceAllMapped(
      _bracketed,
      (m) => _versionWord.hasMatch(m.group(1)!) ? '' : m.group(0)!,
    );
    t = t.trim();
    return t.isEmpty ? title.trim() : t;
  }

  /// Picks the matching track from search results; returns null when unsure
  /// (a wrong track's translation is worse than none). The title only needs to
  /// match after stripping version suffixes (remix / live etc. are told apart
  /// by duration); exact matches come first, then the original version.
  static NeteaseSong? pickSong(List<NeteaseSong> songs, LyricsQuery query) {
    final wanted = baseTitle(query.title).toLowerCase();
    NeteaseSong? best;
    var bestScore = -1;
    for (final s in songs) {
      if (baseTitle(s.name).toLowerCase() != wanted) continue;
      // Artist is comparable and doesn't match: a different song with the same
      // name (same rule as LRCLIB lyric selection)
      if (ArtistMatcher.compare(query.artist, s.artists) ==
          ArtistMatch.mismatch) {
        continue;
      }
      // Exact title match ranks highest; next, NetEase entries that carry no
      // version marker themselves (the original, not Live / Remix)
      var score =
          s.name.trim().toLowerCase() == query.title.trim().toLowerCase()
          ? 2
          : (baseTitle(s.name) == s.name.trim() ? 1 : 0);
      if (ArtistMatcher.compare(query.artist, s.artists) == ArtistMatch.match) {
        score += 4;
      }
      if (query.durationMs > 0 && s.durationMs > 0) {
        final dd = (s.durationMs - query.durationMs).abs();
        if (dd > 5000) continue; // Other version / song with the same title
        score += 2;
      }
      if (score > bestScore) {
        bestScore = score;
        best = s;
      }
    }
    return best;
  }

  /// Aligns NetEase `tlyric` to our original lines; returns null when matches
  /// are insufficient or there are no real translations.
  /// Returns translation lines the same length as [originals], matched by index
  /// (empty string where there's no translation, including instrumental blank
  /// lines in the original).
  static List<LyricLine>? align(
    String lrc,
    String tlyric,
    List<LyricLine> originals,
  ) => alignParsed(LrcParser.parse(lrc), LrcParser.parse(tlyric), originals);

  /// Aligns already-parsed reference original lines and translation lines to
  /// [originals] (shared by QRC / YRC and LRC).
  static List<LyricLine>? alignParsed(
    List<LyricLine> refLines,
    List<LyricLine> rawTransLines,
    List<LyricLine> originals,
  ) {
    final transLines = rawTransLines
        .where((l) => l.words.trim().isNotEmpty && l.words.trim() != '//')
        .toList();
    // Non-empty original lines and their indices in originals
    final originalIdx = [
      for (final (i, l) in originals.indexed)
        if (_normalize(l.words).isNotEmpty) i,
    ];
    final originalLines = [for (final i in originalIdx) originals[i]];
    if (transLines.isEmpty || originalLines.isEmpty) return null;

    final attached = <int, String>{}; // originalLines index → translation
    final usedOriginals = <int>{};
    final usedTrans = <int>{};

    // 1. Text anchoring: translation → (same time bucket) → NetEase original
    //    → (same text) → our original
    final byText = <String, List<({int start, int end})>>{};
    for (var i = 0; i < originalLines.length; i++) {
      var joined = '';
      // Only span truly adjacent originals close in time; never across blank
      // lines / breaks, and never stitch a whole chorus together.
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
    // Lines sharing a time bucket (0.5 s) with a NetEase original are its
    // original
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

    // Overall offset between the two timelines (ours − NetEase's): the median
    // over lines that occur only once; choruses pick the nearest occurrence
    // after correcting by it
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
          // Includes English fragments without a translation: this position
          // is already matched and must not be taken by the time fallback.
          usedOriginals.add(i);
          attached[i] = parts[i - best.start];
        }
        break;
      }
    }

    // 2. Nearest-time fallback: the closest unused original line within
    //    ±1500ms after offset correction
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

  /// Aligns line-level pronunciation / romanization to [originals] (text
  /// anchoring + offset-corrected nearest-time matching; not limited to
  /// Chinese-script lyrics).
  ///
  /// Returns a list of strings the same length as [originals]; returns null
  /// when coverage is insufficient or everything equals the original.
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
        final delta = (originalLines[i].startTimeMs - aux.startTimeMs - offset)
            .abs();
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

  /// tlyric holds Chinese community translations; untranslated foreign text and
  /// pure romanization are not Chinese translations.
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
    // Untranslated English in a merged line is often left as-is at the start
    // or end. Establish its boundaries from the original first, so English
    // isn't split word by word on spaces and the next English line isn't left
    // under the previous Chinese line.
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
      // Without a clear separator, keep the full translated line; don't split
      // it evenly by length or make up translations.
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
    // Things like `Oh（哦）` are the original plus a translator's note, not an
    // untranslated Oh; keep the whole phrase.
    if (tail
        ? RegExp(r'[（(【\[]\s*$').hasMatch(text.substring(0, cut))
        : RegExp(r'^\s*[（(【\[]').hasMatch(text.substring(cut))) {
      return null;
    }
    // Don't mistake a word suffix (e.g. the "art" in heart) for a standalone
    // untranslated original.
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
