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

/// QQ Music source for rich lyrics, Chinese translations and romanization.
///
/// Prefers encrypted QRC + translation + per-word romanization
/// (`GetPlayLyricInfo` `crypt:1, qrc:1, roma:1`), decrypted and parsed into
/// `SYLLABLE_SYNCED` by Rust `decryptAndParseQrc`; when that's missing or
/// can't be decrypted, falls back cleanly to `crypt:0` plain Base64 LRC.
/// Artist + title + `±5s` duration and text-anchoring gates are strictly
/// enforced to avoid matching the wrong song.
class QqTranslationSource
    implements TranslationSource, OriginalLyricsSource, PronunciationSource {
  final QqMusicClient _client;
  @override
  final LyricsDiskCache? cache;
  final QrcDecoder? qrcDecoder;

  /// Bundles loaded in this session, used only so [cachedPronunciation] can
  /// reuse them without extra requests; invalidated immediately when the cache
  /// is cleared (generation changes) or on [forget].
  final Map<String, ({int? generation, QqMusicLyrics bundle})> _recentBundles =
      {};

  /// Decrypted + decompressed + parsed QRC results, keyed by ciphertext
  /// payload (main QRC / translation / romanization): matching ([_findBundle]),
  /// originals ([findLyrics]), translations ([find]) and pronunciation each
  /// need it once for the same track, so the FFI runs synchronously only once
  /// on the UI isolate.
  final Map<(String, String, String), rust.RichLyricsDto?> _decodedQrc = {};
  static const int _maxDecodedQrc = 8;

  QqTranslationSource(this._client, {this.cache, this.qrcDecoder});

  @override
  LyricsProvider get provider => LyricsProvider.qqMusic;

  /// v5: the cache includes the QQ songmid so AMLL TTML DB can look up by QQ
  /// track.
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
    // Failures while Rust isn't ready aren't cached, so decryption can still
    // work once it is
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
      // Isolate a corrupted trans/roma auxiliary track: keep the healthy
      // auxiliary track if possible, at worst decrypt only the main QRC, so
      // valid word-synced originals aren't discarded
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

  /// Reads the cache; on a miss, searches and fetches lyrics and writes the
  /// cache. A null [bundle] means no usable result.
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

  /// QQ Music's own original lyrics (with word-synced QRC, translation and
  /// per-word romanization); shares the cache with translation lookups.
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
    // The details API appends Chinese translated names to Japanese, Korean and
    // other foreign titles (`アイドル (偶像)`); the title was already compared
    // against the search results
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
      // QRC ciphertext exists but can't be decrypted right now (corrupted or
      // Rust not ready): fall back to plain Base64 LRC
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
