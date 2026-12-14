import 'dart:async';

import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import '../../models/lyrics_source.dart';
import 'amll_ttml_source.dart';
import 'community_lyrics.dart';
import 'lrclib_lyrics_source.dart';
import 'lyrics_disk_cache.dart';
import 'lyrics_language.dart';
import 'lyrics_translation.dart';
import 'netease_translation_source.dart';
import 'qq_translation_source.dart';
import 'translation_source.dart';
import 'zh_script.dart';

/// The merged lyrics and whether they can be cached (results caused by
/// network problems aren't cached and are retried next time).
class ResolvedLyrics {
  final SpotifyLyrics lyrics;
  final bool cacheable;

  const ResolvedLyrics(this.lyrics, {this.cacheable = true});
}

/// Lyrics source merging: looks up original lyrics, word-synced rich lyrics,
/// Chinese translations and line-level pronunciation (romaji / pinyin) in the
/// priority order the user configured in settings ([LyricsSource]).
///
/// When [preferRichLyrics] and [fallbackEnabled] are both on, a
/// **quality-aware** strategy is used:
/// - The first rich source that returns `SYLLABLE_SYNCED` is adopted
///   immediately;
/// - If a source earlier in the order (e.g. official Spotify) only returns
///   `LINE_SYNCED`, it's kept as `bestLineFallback` and immediately passed up
///   through the `onPreliminary` callback for a fast first frame, while the
///   remaining rich sources (`amllTtml` / `qqMusic` / `netease` / `lrclib`)
///   are still queried in turn;
/// - A `SYLLABLE_SYNCED` hit is returned as an upgrade; if none has
///   word-level data, falls back to `bestLineFallback` (marked
///   `cacheable: false` if a network error occurred while querying the rich
///   sources, so it's retried next time).
///
/// When attaching external translations and pronunciation, all of the
/// original's rich-sync fields are preserved (interval end, word timeline,
/// backing vocals, duet voices and songwriter credits).
class LyricsResolver {
  final Future<SpotifyLyrics> Function(String trackId) _official;

  /// AMLL TTML DB word-synced rich lyrics source; skipped when null.
  final AmllTtmlLyricsSource? amllTtml;

  /// LRCLIB fill-in source; only official lyrics are used when null.
  final LrclibLyricsSource? fallback;

  /// NetEase Cloud Music translation / YRC rich lyrics source; NetEase isn't
  /// queried when null (compatible with the original constructor
  /// parameters).
  final TranslationSource? translation;

  /// QQ Chinese translation / QRC rich lyrics source; when empty, the
  /// original source chain is kept.
  final TranslationSource? qqTranslation;

  Iterable<TranslationSource> get translationSources sync* {
    if (qqTranslation != null) yield qqTranslation!;
    if (translation != null) yield translation!;
  }

  /// The current resolution config signature: changing any setting that
  /// affects the result changes the signature, invalidating the old
  /// resolution cache automatically.
  String get configSignature {
    final rich = _richLyricsEnabled();
    return [
      'v3',
      rich ? '1' : '0',
      _sourceOrder().map((s) => s.name).join(','),
      _fallbackEnabled() ? '1' : '0',
      _translationEnabled() ? '1' : '0',
      (rich && _preferRichLyrics()) ? '1' : '0',
      (rich && _pronunciationEnabled()) ? '1' : '0',
      rich ? (amllTtml?.effectiveMirrorUrl ?? '') : '',
    ].join('|');
  }

  /// This track's keys in all external lyrics sources' disk caches, for
  /// cleaning them up together when the smart cache expires.
  List<String> sourceCacheKeys(LyricsQuery query) => [
    if (_richLyricsEnabled()) AmllTtmlLyricsSource.cacheKey(query),
    LrclibLyricsSource.cacheKey(query),
    QqTranslationSource.cacheKey(query),
    NeteaseTranslationSource.cacheKey(query),
  ];

  /// All de-duplicated external source disk cache instances tied to this
  /// resolver.
  List<LyricsDiskCache> get sourceDiskCaches {
    final result = <LyricsDiskCache>[];
    void add(LyricsDiskCache? cache) {
      if (cache != null && !result.contains(cache)) result.add(cache);
    }

    add(amllTtml?.cache);
    add(fallback?.cache);
    for (final source in translationSources) {
      add(source.cache);
    }
    return result;
  }

  /// Master switch for Apple Music style line-by-line / word-synced rich
  /// lyrics (bound to `prefs.richLyricsEnabled` in the app, off by default;
  /// defaults to true when constructed standalone in unit tests, to keep their
  /// minimal contract).
  final bool Function() _richLyricsEnabled;

  /// Whether fill-in is enabled in settings; when false, behaves the same as
  /// using only official lyrics.
  final bool Function() _fallbackEnabled;

  /// Whether to prefer word-synced rich lyrics (bound to
  /// `prefs.richLyricsEnabled && prefs.lyricsPreferRich` in the app; defaults
  /// to false when constructed standalone, to keep the old unit tests'
  /// minimal request contract).
  final bool Function() _preferRichLyrics;

  /// Whether to prefetch bilingual lyrics when loading the original; explicit
  /// translation is handled separately by translate.
  final bool Function() _translationEnabled;

  /// Whether to actively query external sources and attach line-level
  /// pronunciation / romaji (bound to
  /// `prefs.richLyricsEnabled && prefs.lyricsAutoPronunciation`).
  final bool Function() _pronunciationEnabled;

  /// Lyrics source priority, read on each query (if the order changes
  /// mid-resolution, the new order wins).
  final List<LyricsSource> Function() _sourceOrder;

  /// When the pinned source hasn't returned after this long, automatic
  /// resolution by priority starts in parallel and its result is handed up as
  /// the first frame, replaced once the pinned source returns (e.g. an AMLL
  /// mirror timeout takes about 10 seconds before falling back to GitHub).
  final Duration pinnedSourceGrace;

  LyricsResolver(
    this._official, {
    this.amllTtml,
    this.fallback,
    bool Function()? richLyricsEnabled,
    bool Function()? fallbackEnabled,
    bool Function()? preferRichLyrics,
    this.translation,
    this.qqTranslation,
    bool Function()? translationEnabled,
    bool Function()? pronunciationEnabled,
    List<LyricsSource> Function()? sourceOrder,
    this.pinnedSourceGrace = const Duration(milliseconds: 1500),
  }) : _richLyricsEnabled = richLyricsEnabled ?? (() => true),
       _fallbackEnabled = fallbackEnabled ?? (() => true),
       _preferRichLyrics = preferRichLyrics ?? (() => false),
       _translationEnabled = translationEnabled ?? (() => true),
       _pronunciationEnabled = pronunciationEnabled ?? (() => false),
       _sourceOrder = sourceOrder ?? (() => LyricsSource.defaultOrder);

  /// A lookup explicitly started by the translate button or auto-translate,
  /// independent of the "preload bilingual lyrics" switch.
  /// QQ / NetEase provide Chinese translations; only the translation's
  /// character forms are converted, never passing off a converted original
  /// as a translation. A partial translation may keep querying available
  /// backup sources; it's only replaced by a whole translation that covers
  /// more without dropping lines, keeping the accurate source label. If the
  /// extra lookup fails, the existing translation is returned; a network
  /// error is only reported when there's no translation at all.
  Future<LyricsTranslation?> translate(
    LyricsQuery query,
    SpotifyLyrics lyrics,
    String target,
  ) async {
    final found = await _findTranslation(query, lyrics, target);
    if (found.translation == null && found.networkError) {
      throw StateError('Lyrics translation source unavailable');
    }
    return found.translation;
  }

  /// Preloading, explicit translation and auto-translate share the same
  /// coverage rules and source order.
  Future<({LyricsTranslation? translation, bool networkError})>
  _findTranslation(
    LyricsQuery query,
    SpotifyLyrics lyrics,
    String target,
  ) async {
    var best = LyricsTranslationController.official(lyrics, target);
    if ((best?.isCompleteFor(lyrics) ?? false) ||
        !lyrics.isSynced ||
        lyrics.lines.isEmpty) {
      return (translation: best, networkError: false);
    }
    void consider(LyricsTranslation? candidate) {
      if (candidate?.improvesCoverageOf(best, lyrics) ?? false) {
        best = candidate;
      }
    }

    final language = LyricsLanguage.normalize(target);
    var networkError = false;
    // Query in the priority order from settings: QQ / NetEase only provide
    // Chinese translations, and LRCLIB is gated by the "fill in lyrics"
    // switch.
    for (final id in _sourceOrder()) {
      if (id == LyricsSource.lrclib) {
        if (!_fallbackEnabled()) continue;
        try {
          consider(await fallback?.findTranslation(query, lyrics, target));
        } catch (_) {
          networkError = true;
        }
      } else {
        final source = switch (id) {
          LyricsSource.qqMusic => qqTranslation,
          LyricsSource.netease => translation,
          _ => null,
        };
        if (source == null || !language.startsWith('zh')) continue;
        if (best?.provider == source.provider) continue;
        try {
          final found = await source.find(query, lyrics.lines);
          networkError |= found.networkError;
          final lines = found.lines;
          if (lines != null &&
              lines.length == lyrics.lines.length &&
              lines.any((line) => line.words.trim().isNotEmpty)) {
            final code = LyricsLanguage.of(
              'und',
              lines.map((l) => l.words).join('\n'),
            );
            if (code.startsWith('zh')) {
              consider(
                LyricsTranslation(
                  List.unmodifiable(
                    lines.map(
                      (line) => ZhScript.convert(
                        line.words,
                        toSimplified: language != 'zh-Hant',
                      ),
                    ),
                  ),
                  source.provider,
                ),
              );
            }
          }
        } catch (_) {
          networkError = true;
        }
      }
      if (best?.isCompleteFor(lyrics) ?? false) {
        return (translation: best, networkError: networkError);
      }
    }
    return (translation: best, networkError: networkError);
  }

  /// Sources that can be picked manually under "lyrics source" on the lyrics
  /// page, in the priority order from settings:
  /// only sources that are wired up are listed; AMLL TTML is hidden along
  /// with the rich lyrics master switch (same as the settings page).
  List<LyricsSource> get selectableSources => [
    for (final id in _sourceOrder())
      if (switch (id) {
        LyricsSource.spotify => true,
        LyricsSource.amllTtml => _richLyricsEnabled() && amllTtml != null,
        LyricsSource.qqMusic => qqTranslation is OriginalLyricsSource,
        LyricsSource.netease => translation is OriginalLyricsSource,
        LyricsSource.lrclib => fallback != null,
      })
        id,
  ];

  /// Queries only the one source [source] for the original (an explicit user
  /// choice under "lyrics source", not affected by the "fill in lyrics"
  /// switch), with no cross-source upgrade or AMLL replacement; rich fields
  /// are stripped when rich lyrics are off. Returns an empty result when the
  /// source isn't wired up.
  Future<SourceLyricsLookup> lookupSource(
    LyricsQuery query,
    LyricsSource source,
  ) async {
    SpotifyLyrics? lyrics;
    var networkError = false;
    if (source == LyricsSource.spotify) {
      try {
        lyrics = await _official(query.trackId);
      } catch (_) {
        networkError = true;
      }
    } else {
      final found = await _lookupSource(source, query, explicit: true);
      lyrics = found?.lyrics;
      networkError = (found?.networkError ?? false) || (found?.failed ?? false);
    }
    if (lyrics == null || lyrics.lines.isEmpty) {
      return SourceLyricsLookup(null, networkError: networkError);
    }
    return SourceLyricsLookup(
      _richLyricsEnabled() ? lyrics : _stripRichFields(lyrics),
    );
  }

  /// Resolves the final lyrics. If [onPreliminary] is given, when "prefer
  /// rich synced lyrics" is on and line-synced lyrics arrive first, the fast
  /// line-synced result is passed to the caller before querying the rich
  /// sources, for a zero-latency first frame.
  ///
  /// [preferred] is the source the user pinned for this song: query only it
  /// first, and if it has lyrics, adopt them directly (no upgrade from other
  /// sources). When it has no lyrics, pick automatically by priority; if it
  /// came up empty due to a network error, the result isn't cached, and the
  /// pinned source is still tried first next time.
  /// When the pinned source hasn't returned after [pinnedSourceGrace],
  /// automatic resolution starts in parallel, and the automatic result (or
  /// its line-synced first frame) is handed out through [onPreliminary]
  /// first, so it doesn't just show loading for a long time.
  Future<ResolvedLyrics> resolve(
    LyricsQuery query, {
    void Function(SpotifyLyrics preliminary)? onPreliminary,
    LyricsSource? preferred,
  }) async {
    ResolvedLyrics? resolved;
    var pinnedFailed = false;
    Future<ResolvedLyrics>? auto;
    if (preferred != null) {
      final pinnedFuture = lookupSource(query, preferred);
      if (onPreliminary != null && !await _settlesWithin(pinnedFuture)) {
        // Once the pinned source has been adopted, the automatic result is no
        // longer handed out as a first frame (it finishes in the background
        // and is discarded)
        var pinnedWon = false;
        var emitted = false;
        void emit(SpotifyLyrics lyrics) {
          if (pinnedWon || emitted) return;
          emitted = true;
          onPreliminary(lyrics);
        }

        final started = _resolveOriginal(query, onPreliminary: emit);
        auto = started;
        unawaited(
          started.then((r) {
            if (r.lyrics.lines.isNotEmpty) emit(r.lyrics);
          }, onError: (_) {}),
        );
        final pinned = await pinnedFuture;
        final lyrics = pinned.lyrics;
        if (lyrics != null) {
          pinnedWon = true;
          resolved = ResolvedLyrics(lyrics);
        } else {
          pinnedFailed = pinned.networkError;
        }
      } else {
        final pinned = await pinnedFuture;
        final lyrics = pinned.lyrics;
        if (lyrics != null) {
          resolved = ResolvedLyrics(lyrics);
        } else {
          pinnedFailed = pinned.networkError;
        }
      }
    }
    resolved ??=
        await (auto ?? _resolveOriginal(query, onPreliminary: onPreliminary));
    if (pinnedFailed && resolved.cacheable) {
      resolved = ResolvedLyrics(resolved.lyrics, cacheable: false);
    }
    final translated = await _attachTranslation(query, resolved);
    if (translated != null) resolved = translated;
    final withPronunciation = await _attachPronunciation(query, resolved);
    return withPronunciation ?? resolved;
  }

  /// Whether [future] completes (success or failure) within
  /// [pinnedSourceGrace]. Uses a cancelable Timer, so no pending timer is
  /// left behind when it finishes early.
  Future<bool> _settlesWithin(Future<Object?> future) {
    if (pinnedSourceGrace <= Duration.zero) return Future.value(false);
    final settled = Completer<bool>();
    final timer = Timer(pinnedSourceGrace, () {
      if (!settled.isCompleted) settled.complete(false);
    });
    future.then<void>((_) {}, onError: (_) {}).whenComplete(() {
      timer.cancel();
      if (!settled.isCompleted) settled.complete(true);
    });
    return settled.future;
  }

  /// Deletes every local cache ("re-fetch lyrics") and invalidates in-flight
  /// cache writes inside the sources.
  Future<void> forget(LyricsQuery query) async {
    await amllTtml?.forget(query);
    await fallback?.forget(query);
    for (final source in translationSources) {
      await source.forget(query);
    }
  }

  Future<ResolvedLyrics> _resolveOriginal(
    LyricsQuery query, {
    void Function(SpotifyLyrics preliminary)? onPreliminary,
  }) async {
    SpotifyLyrics? official;
    Object? error;
    StackTrace? stack;
    var officialLoaded = false;
    var cacheable = true;

    /// The official Spotify lyrics request failed (network / auth / 5xx).
    /// Results filled in by later sources must not be persisted then:
    /// otherwise the idle TTL renews with every play, and the official lyrics
    /// would never be requested again.
    var officialFailed = false;

    Future<void> loadOfficial() async {
      officialLoaded = true;
      try {
        official = await _official(query.trackId);
      } catch (e, s) {
        error = e;
        stack = s;
        officialFailed = true;
        cacheable = false;
      }
    }

    final order = _sourceOrder();
    final richEnabled = _richLyricsEnabled();
    final wantRich = richEnabled && _preferRichLyrics() && _fallbackEnabled();
    SpotifyLyrics? bestLineFallback;
    var preliminaryEmitted = false;

    bool hasRemainingRichSource(int afterIndex) {
      if (!wantRich) return false;
      for (var j = afterIndex + 1; j < order.length; j++) {
        switch (order[j]) {
          case LyricsSource.amllTtml:
            if (amllTtml != null) return true;
          case LyricsSource.qqMusic:
            if (qqTranslation is OriginalLyricsSource) return true;
          case LyricsSource.netease:
            if (translation is OriginalLyricsSource) return true;
          case LyricsSource.lrclib:
            if (fallback != null) return true;
          case LyricsSource.spotify:
            break;
        }
      }
      return false;
    }

    void emitPreliminary(SpotifyLyrics lyrics) {
      if (preliminaryEmitted) return;
      preliminaryEmitted = true;
      onPreliminary?.call(lyrics);
    }

    // When word-synced lyrics are wanted, query concurrently: the top rich
    // source goes out together with Spotify, and AMLL together with the rich
    // source after it (AMLL goes through an overseas CDN and is the slowest);
    // results are still adopted strictly one by one in priority order, never
    // skipping ahead of an earlier source that hasn't returned.
    final pending = <int, Future<_SourceResult?>>{};
    Future<_SourceResult?> lookup(int index) =>
        pending.putIfAbsent(index, () => _lookupSource(order[index], query));
    void prefetchNextRich(int afterIndex) {
      for (var j = afterIndex + 1; j < order.length; j++) {
        if (order[j] == LyricsSource.spotify) continue;
        lookup(j);
        if (order[j] != LyricsSource.amllTtml) return;
      }
    }

    if (wantRich) prefetchNextRich(-1);

    for (var i = 0; i < order.length; i++) {
      final id = order[i];
      if (id == LyricsSource.spotify) {
        // With a line-synced fallback already in hand, don't go back to
        // Spotify for rich sync (Spotify only provides line-synced lyrics)
        if (bestLineFallback != null) continue;
        await loadOfficial();
        final lyrics = official;
        if (lyrics != null && lyrics.isSynced) {
          if (!richEnabled) {
            return ResolvedLyrics(_stripRichFields(lyrics));
          }
          if (lyrics.isSyllableSynced) return ResolvedLyrics(lyrics);
          if (!hasRemainingRichSource(i)) {
            return ResolvedLyrics(
              lyrics,
              cacheable: wantRich ? cacheable : true,
            );
          }
          bestLineFallback = lyrics;
          emitPreliminary(lyrics);
        }
        continue;
      }
      if (wantRich && id == LyricsSource.amllTtml) prefetchNextRich(i);
      final found = await lookup(i);
      if (found == null) continue;
      if (found.failed) {
        cacheable = false;
        continue;
      }
      var lyrics = found.lyrics;
      // QQ Music / NetEase word timelines are often 100–200ms behind the
      // actual singing; if AMLL, ranked before them, has hand-tuned
      // word-synced lyrics indexed under the same song's platform ID, use
      // AMLL (the Spotify ID is often another single / album version).
      var retryAmll = false;
      final platformId = found.platformId;
      if (richEnabled &&
          platformId != null &&
          lyrics != null &&
          lyrics.isSynced &&
          _amllRanksBefore(order, i)) {
        final byId = await _amllByPlatformId(query, platformId);
        final amll = byId.lyrics;
        if (amll != null &&
            amll.isSynced &&
            (amll.isSyllableSynced || !lyrics.isSyllableSynced)) {
          lyrics = amll;
        } else {
          retryAmll = byId.networkError;
        }
      }
      if (lyrics != null && lyrics.isSynced) {
        if (!richEnabled) {
          return ResolvedLyrics(
            _stripRichFields(lyrics),
            cacheable: !officialFailed,
          );
        }
        if (lyrics.isSyllableSynced) {
          // A few Spotify tracks come with word-level timing; when ranked
          // first they should be preferred, and failures aren't persisted
          // either
          return ResolvedLyrics(
            lyrics,
            cacheable: !retryAmll && !officialFailed,
          );
        }
        if (retryAmll) cacheable = false;
        bestLineFallback ??= lyrics;
        if (!hasRemainingRichSource(i)) {
          return ResolvedLyrics(
            bestLineFallback,
            cacheable: (wantRich ? cacheable : true) && !officialFailed,
          );
        }
        emitPreliminary(bestLineFallback);
      } else if (found.networkError) {
        cacheable = false;
      }
    }

    if (bestLineFallback != null) {
      return ResolvedLyrics(
        richEnabled ? bestLineFallback : _stripRichFields(bestLineFallback),
        cacheable: cacheable,
      );
    }

    // Even if Spotify is missing from the order (shouldn't happen), still
    // produce the official result or an error
    if (!officialLoaded) await loadOfficial();
    if (error != null) Error.throwWithStackTrace(error!, stack!);
    final result = official ?? const SpotifyLyrics(lines: []);
    return ResolvedLyrics(
      richEnabled ? result : _stripRichFields(result),
      cacheable: cacheable,
    );
  }

  bool _amllRanksBefore(List<LyricsSource> order, int index) {
    final amll = order.indexOf(LyricsSource.amllTtml);
    return amllTtml != null && amll >= 0 && amll < index;
  }

  Future<SourceLyricsLookup> _amllByPlatformId(
    LyricsQuery query,
    PlatformTrackId platformId,
  ) async {
    final amll = amllTtml;
    if (amll == null || !_fallbackEnabled()) {
      return const SourceLyricsLookup(null);
    }
    try {
      return await amll.findByPlatformId(query, platformId);
    } catch (_) {
      return const SourceLyricsLookup(null, networkError: true);
    }
  }

  /// Queries the original from a single non-Spotify source; returns null when
  /// the source isn't configured or is turned off in settings, and records a
  /// throw as [_SourceResult.failed].
  /// Switches are read when the query starts; with [explicit] (the user
  /// picked the source manually) the "fill in lyrics" switch doesn't apply.
  Future<_SourceResult?> _lookupSource(
    LyricsSource id,
    LyricsQuery query, {
    bool explicit = false,
  }) async {
    if (!explicit && !_fallbackEnabled()) return null;
    try {
      switch (id) {
        case LyricsSource.amllTtml:
          final amll = amllTtml;
          if (!_richLyricsEnabled() || amll == null) return null;
          final found = await amll.findLyrics(query);
          return _SourceResult(found.lyrics, networkError: found.networkError);
        case LyricsSource.lrclib:
          final fallback = this.fallback;
          if (fallback == null) return null;
          final found = await fallback.find(query);
          return _SourceResult(found.lyrics, networkError: found.networkError);
        case LyricsSource.qqMusic || LyricsSource.netease:
          // QQ Music / NetEase also come with word- and line-synced originals,
          // translations and pronunciation, likewise gated by "fill in lyrics"
          final source = id == LyricsSource.qqMusic
              ? qqTranslation
              : translation;
          if (source is! OriginalLyricsSource) return null;
          final found = await (source as OriginalLyricsSource).findLyrics(
            query,
          );
          return _SourceResult(
            found.lyrics,
            networkError: found.networkError,
            platformId: found.platformId,
          );
        case LyricsSource.spotify:
          return null;
      }
    } catch (_) {
      return const _SourceResult(null, failed: true);
    }
  }

  /// In classic mode, strips the rich lyrics fields (word timeline, backing
  /// vocals, duet voices, pronunciation and songwriter credits), downgrading
  /// `SYLLABLE_SYNCED` to a clean `LINE_SYNCED` for the classic view and the
  /// cache.
  static SpotifyLyrics _stripRichFields(SpotifyLyrics lyrics) {
    final nextSyncType = lyrics.syncType == 'SYLLABLE_SYNCED'
        ? 'LINE_SYNCED'
        : lyrics.syncType;
    final needsStrip =
        nextSyncType != lyrics.syncType ||
        lyrics.songwriters.isNotEmpty ||
        lyrics.lines.any(
          (l) =>
              l.endTimeMs != null ||
              l.wordTimings.isNotEmpty ||
              l.backgroundWords.isNotEmpty ||
              l.backgroundText.isNotEmpty ||
              l.backgroundTranslation.isNotEmpty ||
              l.backgroundPronunciation.isNotEmpty ||
              l.pronunciation.isNotEmpty ||
              l.agentId != null ||
              l.alignment != LyricAlignment.full,
        );
    if (!needsStrip) return lyrics;
    return SpotifyLyrics(
      syncType: nextSyncType,
      language: lyrics.language,
      provider: lyrics.provider,
      translationProvider: lyrics.translationProvider,
      alternatives: lyrics.alternatives,
      songwriters: const [],
      lines: [
        for (final l in lyrics.lines)
          LyricLine(
            startTimeMs: l.startTimeMs,
            words: l.words,
            translation: l.translation,
            syllables: l.syllables,
          ),
      ],
    );
  }

  /// Prefetches the Chinese translation; a complete embedded translation is
  /// kept as is, and a partial one is only replaced by a more complete source
  /// that doesn't drop lines.
  /// The switch is read at this moment; toggling it mid-resolution means the
  /// new value wins.
  Future<ResolvedLyrics?> _attachTranslation(
    LyricsQuery query,
    ResolvedLyrics resolved,
  ) async {
    if (translationSources.isEmpty || !_translationEnabled()) return null;
    final lyrics = resolved.lyrics;
    final lines = lyrics.lines;
    if (!lyrics.isSynced || lines.isEmpty) return null;
    // Preload only adds Chinese translations to foreign originals. Preserve
    // the existing skip before reaching LRCLIB, not merely inside QQ/NetEase.
    if (LyricsLanguage.of(
      'und',
      lines.map((line) => line.words).join('\n'),
    ).startsWith('zh')) {
      return null;
    }
    final inline = LyricsTranslation(
      lines.map((line) => line.translation).toList(),
      lyrics.translationProvider ?? lyrics.provider,
    );
    if (inline.isCompleteFor(lyrics)) return null;
    // Preloading has no target locale: do not replace a complete supplied
    // translation in any language just to fetch another Chinese version.
    for (final alternative in lyrics.alternatives) {
      if (LyricsTranslationController.official(
            lyrics,
            alternative.language,
          )?.isCompleteFor(lyrics) ??
          false) {
        return null;
      }
    }
    final existing =
        LyricsTranslationController.official(lyrics, 'zh-Hans') ??
        LyricsTranslationController.official(lyrics, 'zh-Hant');
    // Preserve partial embedded translations in another language as before;
    // an explicit target-language request may independently query sources.
    if (existing == null &&
        inline.lines.any((line) => line.trim().isNotEmpty)) {
      return null;
    }
    final target = existing == null
        ? 'zh-Hans'
        : LyricsLanguage.of('und', existing.lines.join('\n'));
    final found = await _findTranslation(query, lyrics, target);
    final selected = found.translation;
    final cacheable = resolved.cacheable && !found.networkError;
    if (selected == null || !selected.improvesCoverageOf(existing, lyrics)) {
      return cacheable == resolved.cacheable
          ? null
          : ResolvedLyrics(lyrics, cacheable: cacheable);
    }
    // Align by index (the translation source guarantees the same length as
    // lines): two original lines with the same timestamp each get their own
    // translation, fully keeping line ends, word timelines, backing vocals,
    // pronunciation, voices and songwriter credits.
    return ResolvedLyrics(
      SpotifyLyrics(
        syncType: lyrics.syncType,
        language: lyrics.language,
        provider: lyrics.provider,
        translationProvider: selected.provider,
        alternatives: lyrics.alternatives,
        songwriters: lyrics.songwriters,
        lines: [
          for (final (i, l) in lines.indexed)
            l.copyWith(translation: selected.lines[i]),
        ],
      ),
      cacheable: cacheable,
    );
  }

  static bool _hasPronunciation(SpotifyLyrics lyrics) => lyrics.lines.any(
    (l) =>
        l.pronunciation.trim().isNotEmpty ||
        l.wordTimings.any((w) => w.pronunciation.trim().isNotEmpty),
  );

  static SpotifyLyrics _copyWithPronunciation(
    SpotifyLyrics lyrics,
    List<String> pronunciations,
  ) => SpotifyLyrics(
    syncType: lyrics.syncType,
    language: lyrics.language,
    provider: lyrics.provider,
    translationProvider: lyrics.translationProvider,
    alternatives: lyrics.alternatives,
    songwriters: lyrics.songwriters,
    lines: [
      for (final (i, l) in lyrics.lines.indexed)
        l.copyWith(pronunciation: pronunciations[i]),
    ],
  );

  /// Attaches external line-level pronunciation / romaji (when the original
  /// doesn't include pronunciation yet).
  ///
  /// 1. First check the QQ/NetEase session payload just hit in memory (zero
  ///    I/O, zero network requests); its romaji can be reused for free even
  ///    if that payload has no translation;
  /// 2. If [pronunciationEnabled] is on, then actively query
  ///    [PronunciationSource] by source priority.
  Future<ResolvedLyrics?> _attachPronunciation(
    LyricsQuery query,
    ResolvedLyrics resolved,
  ) async {
    if (!_richLyricsEnabled()) return null;
    final lyrics = resolved.lyrics;
    final lines = lyrics.lines;
    if (!lyrics.isSynced || lines.isEmpty || _hasPronunciation(lyrics)) {
      return null;
    }

    for (final id in _sourceOrder()) {
      final source = switch (id) {
        LyricsSource.qqMusic => qqTranslation,
        LyricsSource.netease => translation,
        _ => null,
      };
      if (source is! PronunciationSource) continue;
      final cached = (source as PronunciationSource).cachedPronunciation(
        query,
        lines,
      );
      if (cached != null &&
          cached.length == lines.length &&
          cached.any((p) => p.trim().isNotEmpty)) {
        return ResolvedLyrics(
          _copyWithPronunciation(lyrics, cached),
          cacheable: resolved.cacheable,
        );
      }
    }

    if (!_pronunciationEnabled()) return null;
    var cacheable = resolved.cacheable;
    for (final id in _sourceOrder()) {
      final source = switch (id) {
        LyricsSource.qqMusic => qqTranslation,
        LyricsSource.netease => translation,
        _ => null,
      };
      if (source is! PronunciationSource) continue;
      try {
        final found = await (source as PronunciationSource).findPronunciation(
          query,
          lines,
        );
        if (found.networkError) cacheable = false;
        final pronLines = found.lines;
        if (pronLines != null &&
            pronLines.length == lines.length &&
            pronLines.any((p) => p.trim().isNotEmpty)) {
          return ResolvedLyrics(
            _copyWithPronunciation(lyrics, pronLines),
            cacheable: cacheable,
          );
        }
      } catch (_) {
        cacheable = false;
      }
    }

    return cacheable == resolved.cacheable
        ? null
        : ResolvedLyrics(lyrics, cacheable: cacheable);
  }
}

class _SourceResult {
  final SpotifyLyrics? lyrics;
  final bool networkError;
  final bool failed;
  final PlatformTrackId? platformId;

  const _SourceResult(
    this.lyrics, {
    this.networkError = false,
    this.failed = false,
    this.platformId,
  });
}
