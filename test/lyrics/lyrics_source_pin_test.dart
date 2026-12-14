import 'dart:async';
import 'dart:io';

import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/models/lyrics_source.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/lyrics/lrclib_client.dart';
import 'package:flutify_app/services/lyrics/lrclib_lyrics_source.dart';
import 'package:flutify_app/services/lyrics/lyrics_resolver.dart';
import 'package:flutify_app/services/lyrics/smart_lyrics_cache.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _query = LyricsQuery(
  trackId: 'paper-stars',
  title: 'Paper Stars',
  artist: 'Test Artist',
);

const _official = SpotifyLyrics(
  language: 'en',
  lines: [
    LyricLine(startTimeMs: 1000, words: 'Paper stars'),
    LyricLine(startTimeMs: 4000, words: 'Draw a circle'),
  ],
);

const _lrclib = SpotifyLyrics(
  language: 'en',
  provider: LyricsProvider.lrclib,
  lines: [
    LyricLine(startTimeMs: 1200, words: 'Paper stars (lrclib)'),
    LyricLine(startTimeMs: 4200, words: 'Draw a circle (lrclib)'),
  ],
);

class _FakeLrclib extends LrclibLyricsSource {
  SpotifyLyrics? original;
  bool networkError = false;
  int findCalls = 0;

  /// When non-null, queries hang until it completes (simulating a very slow
  /// source, such as a mirror that times out).
  Future<void>? gate;

  _FakeLrclib({this.original})
    : super(
        LrclibClient(
          MockClient((_) async => throw StateError('unexpected HTTP')),
        ),
      );

  @override
  Future<LrclibLookup> find(LyricsQuery query) async {
    findCalls++;
    await gate;
    return LrclibLookup(
      networkError ? null : original,
      networkError: networkError,
    );
  }
}

void main() {
  group('LyricsResolver preferred source', () {
    late _FakeLrclib lrclib;
    late int officialCalls;
    late LyricsResolver resolver;
    var fallbackOn = true;

    setUp(() {
      lrclib = _FakeLrclib(original: _lrclib);
      officialCalls = 0;
      fallbackOn = true;
      resolver = LyricsResolver(
        (_) async {
          officialCalls++;
          return _official;
        },
        fallback: lrclib,
        fallbackEnabled: () => fallbackOn,
      );
    });

    test('auto keeps the priority order', () async {
      final resolved = await resolver.resolve(_query);
      expect(resolved.lyrics.provider, LyricsProvider.spotify);
      expect(lrclib.findCalls, 0);
    });

    test('a pinned source wins over higher-priority sources', () async {
      final resolved = await resolver.resolve(
        _query,
        preferred: LyricsSource.lrclib,
      );
      expect(resolved.lyrics.provider, LyricsProvider.lrclib);
      expect(resolved.cacheable, isTrue);
      expect(officialCalls, 0);
    });

    test('an explicit pick ignores the fallback switch', () async {
      fallbackOn = false;
      final resolved = await resolver.resolve(
        _query,
        preferred: LyricsSource.lrclib,
      );
      expect(resolved.lyrics.provider, LyricsProvider.lrclib);
    });

    test('a pinned source without lyrics falls back to auto', () async {
      lrclib.original = null;
      final resolved = await resolver.resolve(
        _query,
        preferred: LyricsSource.lrclib,
      );
      expect(resolved.lyrics.provider, LyricsProvider.spotify);
      expect(resolved.cacheable, isTrue);
    });

    test('a pinned source network error is not cached', () async {
      lrclib.networkError = true;
      final resolved = await resolver.resolve(
        _query,
        preferred: LyricsSource.lrclib,
      );
      expect(resolved.lyrics.provider, LyricsProvider.spotify);
      expect(resolved.cacheable, isFalse);
    });

    test('selectable sources follow the order and skip missing ones', () {
      expect(resolver.selectableSources, [
        LyricsSource.spotify,
        LyricsSource.lrclib,
      ]);
    });

    test('a slow pinned source shows the auto result first', () async {
      final gate = Completer<void>();
      lrclib.gate = gate.future;
      final slow = LyricsResolver(
        (_) async => _official,
        fallback: lrclib,
        pinnedSourceGrace: const Duration(milliseconds: 20),
      );
      final preliminaries = <SpotifyLyrics>[];
      final future = slow.resolve(
        _query,
        preferred: LyricsSource.lrclib,
        onPreliminary: preliminaries.add,
      );
      for (var i = 0; i < 100 && preliminaries.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      // The pinned source has not returned yet: hand over the auto-resolved result
      // first so the view doesn't stay stuck loading
      expect(preliminaries.map((l) => l.provider), [LyricsProvider.spotify]);
      gate.complete();
      final resolved = await future;
      expect(resolved.lyrics.provider, LyricsProvider.lrclib);
      expect(resolved.cacheable, isTrue);
      expect(preliminaries, hasLength(1));
    });

    test('a fast pinned source emits no preliminary', () async {
      final preliminaries = <SpotifyLyrics>[];
      final resolved = await resolver.resolve(
        _query,
        preferred: LyricsSource.lrclib,
        onPreliminary: preliminaries.add,
      );
      expect(resolved.lyrics.provider, LyricsProvider.lrclib);
      expect(preliminaries, isEmpty);
      expect(officialCalls, 0);
    });

    test(
      'a slow pinned source that fails falls back to the auto result',
      () async {
        final gate = Completer<void>();
        lrclib
          ..gate = gate.future
          ..networkError = true;
        final slow = LyricsResolver(
          (_) async => _official,
          fallback: lrclib,
          pinnedSourceGrace: const Duration(milliseconds: 20),
        );
        final preliminaries = <SpotifyLyrics>[];
        final future = slow.resolve(
          _query,
          preferred: LyricsSource.lrclib,
          onPreliminary: preliminaries.add,
        );
        await Future<void>.delayed(const Duration(milliseconds: 80));
        gate.complete();
        final resolved = await future;
        expect(resolved.lyrics.provider, LyricsProvider.spotify);
        expect(resolved.cacheable, isFalse);
        expect(preliminaries.single, same(resolved.lyrics));
      },
    );

    test('lookupSource reports a miss', () async {
      lrclib.original = null;
      final found = await resolver.lookupSource(_query, LyricsSource.lrclib);
      expect(found.lyrics, isNull);
      expect(found.networkError, isFalse);
    });
  });

  group('SpotifyProvider remembers the lyrics source per track', () {
    late StorageService storage;
    late Directory dir;
    late _FakeLrclib lrclib;
    final providers = <SpotifyProvider>[];

    SpotifyProvider create({
      Future<SpotifyLyrics> Function(String trackId)? official,
    }) {
      final api = SpotifyApiService(
        storage.auth,
        MockClient((_) async => http.Response('{}', 404)),
      );
      final provider = SpotifyProvider(
        api,
        storage.library,
        lyrics: LyricsResolver(
          official ?? (_) async => _official,
          fallback: lrclib,
        ),
        smartLyricsCache: SmartLyricsCache(dir),
      );
      providers.add(provider);
      return provider;
    }

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      storage = await StorageService.init();
      dir = Directory.systemTemp.createTempSync('flutify_lyrics_pin_test');
      lrclib = _FakeLrclib(original: _lrclib);
    });

    tearDown(() async {
      for (final p in providers) {
        await p.flushLyricsCache();
        p.dispose();
      }
      providers.clear();
      if (dir.existsSync()) dir.deleteSync(recursive: true);
    });

    test('switching replaces the lyrics and survives a restart', () async {
      final first = create();
      expect(
        (await first.fetchLyrics(_query)).provider,
        LyricsProvider.spotify,
      );
      final generation = first.lyricsGenerationFor(_query.trackId);

      final switched = await first.setLyricsSource(_query, LyricsSource.lrclib);
      expect(switched.provider, LyricsProvider.lrclib);
      expect(
        first.cachedLyrics(_query.trackId)?.provider,
        LyricsProvider.lrclib,
      );
      expect(
        first.lyricsGenerationFor(_query.trackId),
        greaterThan(generation),
      );
      expect(first.lyricsSourceFor(_query.trackId), LyricsSource.lrclib);
      expect(storage.library.lyricsSourcePins, {_query.trackId: 'lrclib'});
      await first.flushLyricsCache();

      final restarted = create();
      await restarted.smartCacheReady;
      expect(restarted.lyricsSourceFor(_query.trackId), LyricsSource.lrclib);
      expect(
        (await restarted.fetchLyrics(_query)).provider,
        LyricsProvider.lrclib,
      );
    });

    test('choosing automatic forgets the pick', () async {
      final provider = create();
      await provider.setLyricsSource(_query, LyricsSource.lrclib);
      final auto = await provider.setLyricsSource(_query, null);
      expect(auto.provider, LyricsProvider.spotify);
      expect(provider.lyricsSourceFor(_query.trackId), isNull);
      expect(storage.library.lyricsSourcePins, isEmpty);
    });

    test('probing a source does not change the shown lyrics', () async {
      final provider = create();
      await provider.fetchLyrics(_query);
      final probe = await provider.probeLyricsSource(
        _query,
        LyricsSource.lrclib,
      );
      expect(probe.lyrics?.provider, LyricsProvider.lrclib);
      await provider.probeLyricsSource(_query, LyricsSource.lrclib);
      expect(lrclib.findCalls, 1, reason: 'probe results are memoized');
      expect(
        provider.cachedLyrics(_query.trackId)?.provider,
        LyricsProvider.spotify,
      );
    });

    const other = LyricsQuery(
      trackId: 'next-song',
      title: 'Next Song',
      artist: 'Test Artist',
    );

    for (final refetch in [false, true]) {
      final action = refetch ? 'refetching' : 'switching the source';
      test('$action on one track keeps another track\'s request', () async {
        final gate = Completer<void>();
        final provider = create(
          official: (id) async {
            if (id == other.trackId) await gate.future;
            return _official;
          },
        );
        await provider.smartCacheReady;
        await provider.fetchLyrics(_query);
        // The next track is being prefetched
        final pending = provider.fetchLyrics(other);
        final otherGeneration = provider.lyricsGenerationFor(other.trackId);

        if (refetch) {
          await provider.refetchLyrics(_query);
        } else {
          await provider.setLyricsSource(_query, LyricsSource.lrclib);
        }
        expect(provider.lyricsGenerationFor(other.trackId), otherGeneration);

        gate.complete();
        final lyrics = await pending;
        expect(lyrics.lines, isNotEmpty);
        // Requests for other tracks were not invalidated: results go into the cache
        // as usual and the next open needs no network
        expect(provider.cachedLyrics(other.trackId), same(lyrics));
      });
    }

    test('switching twice only applies the last pick', () async {
      final gate = Completer<void>();
      lrclib.gate = gate.future;
      final provider = create();
      await provider.fetchLyrics(_query);
      final first = provider.setLyricsSource(_query, LyricsSource.lrclib);
      final second = provider.setLyricsSource(_query, null);
      expect((await second).provider, LyricsProvider.spotify);
      gate.complete();
      await first;
      expect(
        provider.cachedLyrics(_query.trackId)?.provider,
        LyricsProvider.spotify,
      );
      expect(provider.lyricsSourceFor(_query.trackId), isNull);
    });

    test(
      'a pinned source network error keeps the result in memory only',
      () async {
        lrclib.networkError = true;
        final provider = create();
        await provider.smartCacheReady;
        final shown = await provider.setLyricsSource(
          _query,
          LyricsSource.lrclib,
        );
        expect(shown.provider, LyricsProvider.spotify);
        // Not written to disk or the long-term memory cache, only kept in the
        // time-limited memory cache, so rebuilding the view does not refetch
        expect(provider.cachedLyricsCount, 0);
        expect(provider.cachedLyrics(_query.trackId), same(shown));
        final calls = lrclib.findCalls;
        expect(await provider.fetchLyrics(_query), same(shown));
        expect(lrclib.findCalls, calls);
      },
    );

    test('clearing the lyrics cache forgets the picked sources', () async {
      final provider = create();
      await provider.setLyricsSource(_query, LyricsSource.lrclib);
      expect(provider.hasLyricsSourcePins, isTrue);
      await provider.clearLyricsCache();
      expect(provider.lyricsSourceFor(_query.trackId), isNull);
      expect(provider.hasLyricsSourcePins, isFalse);
      expect(storage.library.lyricsSourcePins, isEmpty);
      expect(
        (await provider.fetchLyrics(_query)).provider,
        LyricsProvider.spotify,
      );
    });

    test('signing out resets the picked sources to automatic', () async {
      final provider = create();
      await provider.fetchLyrics(other);
      await provider.setLyricsSource(_query, LyricsSource.lrclib);
      final pinnedGeneration = provider.lyricsGenerationFor(_query.trackId);
      final otherGeneration = provider.lyricsGenerationFor(other.trackId);
      provider.clearLyricsSourcePins();
      expect(provider.lyricsSourceFor(_query.trackId), isNull);
      expect(storage.library.lyricsSourcePins, isEmpty);
      // Tracks with a pinned source are re-resolved by priority; other tracks are
      // unaffected
      expect(provider.cachedLyrics(_query.trackId), isNull);
      expect(
        provider.lyricsGenerationFor(_query.trackId),
        greaterThan(pinnedGeneration),
      );
      expect(provider.lyricsGenerationFor(other.trackId), otherGeneration);
      expect(provider.cachedLyrics(other.trackId), isNotNull);
      expect(
        (await provider.fetchLyrics(_query)).provider,
        LyricsProvider.spotify,
      );
    });
  });
}
