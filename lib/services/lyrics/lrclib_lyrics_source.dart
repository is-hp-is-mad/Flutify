import 'dart:async';
import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import 'lrc_parser.dart';
import 'lrclib_candidate.dart';
import 'lrclib_client.dart';
import 'lrclib_selector.dart';
import 'lrclib_translation.dart';
import 'lyric_script.dart';
import 'lyrics_disk_cache.dart';
import 'lyrics_title.dart';
import 'lyrics_translation.dart';
import 'translation_merge.dart';
import 'zh_script.dart';

/// Result of one fill-in lookup: a null [lyrics] means nothing was found;
/// [networkError] means "not found" may just be a network problem.
class LrclibLookup {
  final SpotifyLyrics? lyrics;
  final bool networkError;

  const LrclibLookup(this.lyrics, {this.networkError = false});
}

/// Fills in line-synced lyrics from LRCLIB (used when Spotify has no lyrics,
/// or only plain-text lyrics that don't scroll).
///
/// Lookup order (ported from "taskbar lyrics"; stops early once there are
/// enough candidates to vote):
/// 1. Exact get: title + artist + album + duration;
/// 2. Title + lead artist search (artist names in the database often differ
///    from Spotify: covers, stage names, Simplified/Traditional);
/// 3. Search by title only (when there are fewer than 4 candidates);
/// 4. Full-text q search as a fallback, also trying the title in the
///    opposite Simplified/Traditional form (when there are fewer than 3
///    candidates).
/// Adjacent requests are spaced by [requestGap] to avoid tripping LRCLIB's
/// rate limit. See [LrclibSelector] for the selection rules.
class LrclibLyricsSource {
  final LrclibClient _client;

  /// Local cache (nullable: for tests or when persistence isn't needed).
  final LyricsDiskCache? cache;
  final Duration requestGap;
  final Future<void> Function(Duration) _sleep;
  final _pending = <String, Future<LrclibResponse>>{};
  final _recent = <String, ({DateTime at, LrclibResponse response})>{};

  void clearCandidates() {
    _pending.clear();
    _recent.clear();
  }

  LrclibLyricsSource(
    this._client, {
    this.cache,
    this.requestGap = const Duration(milliseconds: 600),
    Future<void> Function(Duration)? sleep,
  }) : _sleep = sleep ?? Future.delayed;

  /// Cache key: prefers the Spotify track ID (a song's localized title can
  /// change, its ID can't).
  /// The version is bumped with the selection rules (v5: bilingual pair
  /// splitting keeps translations), invalidating results the old rules may
  /// have picked wrongly.
  static String cacheKey(LyricsQuery q) => q.trackId.isNotEmpty
      ? 'v5|${q.trackId}'
      : 'v5|${q.title}\u0001${q.artist}\u0001${q.album}';

  /// Deletes this song's local cache ("re-fetch lyrics").
  Future<void> forget(LyricsQuery query) async {
    unawaited(_pending.remove(cacheKey(query)));
    _recent.remove(cacheKey(query));
    await cache?.remove(cacheKey(query));
  }

  Future<LyricsTranslation?> findTranslation(
    LyricsQuery query,
    SpotifyLyrics original,
    String target,
  ) async {
    if (!original.isSynced || query.title.trim().isEmpty) return null;
    final response = await _candidates(query);
    final result = LrclibTranslation.select(
      response.candidates,
      query,
      original,
      target,
    );
    if (result == null && response.networkError) {
      throw StateError('LRCLIB translation lookup failed');
    }
    return result;
  }

  Future<LrclibResponse> _candidates(LyricsQuery query) {
    final key = cacheKey(query);
    final recent = _recent[key];
    if (recent != null &&
        DateTime.now().difference(recent.at) < const Duration(minutes: 10)) {
      return Future.value(recent.response);
    }
    final pending = _pending[key];
    if (pending != null) return pending;
    late final Future<LrclibResponse> request;
    request = _collect(query)
        .then((response) {
          if (identical(_pending[key], request) && !response.networkError) {
            if (_recent.length >= 8) _recent.remove(_recent.keys.first);
            _recent[key] = (at: DateTime.now(), response: response);
          }
          return response;
        })
        .whenComplete(() {
          if (identical(_pending[key], request)) _pending.remove(key);
        });
    _pending[key] = request;
    return request;
  }

  Future<LrclibLookup> find(LyricsQuery query) async {
    final cacheGeneration = cache?.generation;
    if (query.title.trim().isEmpty) return const LrclibLookup(null);

    final key = cacheKey(query);
    final hit = await cache?.read(key);
    if (hit != null) {
      final parsed = LrcParser.parseEnhanced(hit);
      if (parsed.lines.isNotEmpty) {
        final lines = parsed.isSyllableSynced
            ? parsed.lines
            : _withTranslation(parsed.lines);
        return LrclibLookup(
          _lyrics(
            lines,
            lyricLang(TranslationMerge.originalText(lines)),
            isSyllableSynced: parsed.isSyllableSynced,
          ),
        );
      }
    }

    final response = await _candidates(query);
    final selection = LrclibSelector.select(response.candidates, query);
    if (selection == null) {
      return LrclibLookup(null, networkError: response.networkError);
    }
    final parsed = LrcParser.parseEnhanced(selection.synced);
    if (parsed.lines.isEmpty) {
      return LrclibLookup(null, networkError: response.networkError);
    }
    await cache?.write(
      key,
      selection.synced,
      expectedGeneration: cacheGeneration,
    );
    final lines = parsed.isSyllableSynced
        ? parsed.lines
        : _withTranslation(parsed.lines);
    return LrclibLookup(
      _lyrics(lines, selection.lang, isSyllableSynced: parsed.isSyllableSynced),
    );
  }

  Future<LrclibResponse> _collect(LyricsQuery query) async {
    final candidates = <LrclibCandidate>[];
    var networkError = false;
    var first = true;
    Future<void> add(Future<LrclibResponse> Function() request) async {
      if (!first) await _sleep(requestGap);
      first = false;
      final res = await request();
      networkError |= res.networkError;
      candidates.addAll(res.candidates);
    }

    final title = LyricsTitle.search(query.title);
    await add(
      () => _client.get(
        track: query.title,
        artist: query.artist,
        album: query.album,
        durationSec: (query.durationMs / 1000).round(),
      ),
    );
    if (networkError) return LrclibResponse(candidates, networkError: true);
    await add(() => _client.search(track: title, artist: query.primaryArtist));
    if (networkError) return LrclibResponse(candidates, networkError: true);
    // Translated records can live beside an already plentiful set of originals.
    await add(() => _client.search(track: title));
    if (networkError) return LrclibResponse(candidates, networkError: true);
    if (candidates.length < 3) {
      final altTitle = detectLang('$title ${query.artist}') == LyricLang.zh
          ? ZhScript.convert(
              title,
              toSimplified: LrclibSelector.wantsTraditional(query),
            )
          : null;
      final queries = [
        if (query.primaryArtist.isNotEmpty) '$title ${query.primaryArtist}',
        title,
        if (altTitle != null && altTitle != title) altTitle,
      ];
      for (final q in queries) {
        if (candidates.length >= 3) break;
        await add(() => _client.search(q: q));
        if (networkError) break;
      }
    }

    return LrclibResponse(candidates, networkError: networkError);
  }

  static SpotifyLyrics _lyrics(
    List<LyricLine> lines,
    LyricLang lang, {
    bool isSyllableSynced = false,
  }) => SpotifyLyrics(
    syncType: isSyllableSynced ? 'SYLLABLE_SYNCED' : 'LINE_SYNCED',
    lines: lines,
    language: switch (lang) {
      LyricLang.zh => 'zh',
      LyricLang.ja => 'ja',
      LyricLang.ko => 'ko',
      // Latin script alone does not identify English (French, German, …).
      _ => 'und',
    },
    provider: LyricsProvider.lrclib,
  );

  static List<LyricLine> _withTranslation(List<LyricLine> lines) =>
      TranslationMerge.tryMerge(lines) ?? lines;
}
