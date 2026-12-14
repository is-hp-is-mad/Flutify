import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/cache/cache_location.dart';
import 'package:flutify_app/services/lyrics/amll_ttml_source.dart';
import 'package:flutify_app/services/lyrics/lrclib_client.dart';
import 'package:flutify_app/services/lyrics/lrclib_lyrics_source.dart';
import 'package:flutify_app/services/lyrics/lyrics_disk_cache.dart';
import 'package:flutify_app/services/lyrics/lyrics_resolver.dart';
import 'package:flutify_app/services/lyrics/netease_client.dart';
import 'package:flutify_app/services/lyrics/netease_translation_source.dart';
import 'package:flutify_app/services/lyrics/qq_music_client.dart';
import 'package:flutify_app/services/lyrics/qq_translation_source.dart';
import 'package:flutify_app/services/lyrics/smart_lyrics_cache.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/settings/sections/lyrics_section.dart';
import 'package:flutify_app/ui/screens/settings/sections/privacy_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _richSyllableLyrics = SpotifyLyrics(
  syncType: 'SYLLABLE_SYNCED',
  language: 'ja',
  provider: LyricsProvider.amllTtml,
  translationProvider: LyricsProvider.qqMusic,
  songwriters: ['Kenshi Yonezu'],
  alternatives: [
    LyricsAlternative(language: 'en', lines: ['If it were a dream']),
  ],
  lines: [
    LyricLine(
      startTimeMs: 1500,
      endTimeMs: 5200,
      words: '夢ならばどれほど',
      translation: '如果这一切都是梦境',
      pronunciation: 'yu me na ra ba do re ho do',
      agentId: 'v2',
      alignment: LyricAlignment.end,
      wordTimings: [
        LyricWord(
          startTimeMs: 1500,
          endTimeMs: 2400,
          text: '夢',
          pronunciation: 'yume',
        ),
        LyricWord(
          startTimeMs: 2400,
          endTimeMs: 2450,
          text: ' ',
          isWhitespace: true,
        ),
        LyricWord(
          startTimeMs: 2450,
          endTimeMs: 5200,
          text: 'ならばどれほど',
          pronunciation: 'naraba dorehodo',
        ),
      ],
      backgroundWords: [
        LyricWord(
          startTimeMs: 4200,
          endTimeMs: 5100,
          text: '(oh)',
          pronunciation: 'o',
        ),
      ],
      backgroundText: '(oh)',
      backgroundTranslation: '（哦）',
      backgroundPronunciation: 'o',
    ),
  ],
);

const _spotifyLineSynced = SpotifyLyrics(
  syncType: 'LINE_SYNCED',
  language: 'ja',
  provider: LyricsProvider.spotify,
  lines: [
    LyricLine(startTimeMs: 1500, words: '夢ならばどれほど'),
    LyricLine(startTimeMs: 7000, words: '未だにあなたのことを夢にみる'),
  ],
);

const _queryA = LyricsQuery(
  trackId: 'track-a',
  title: 'Lemon',
  artist: 'Kenshi Yonezu',
  album: 'Lemon',
  durationMs: 255000,
);

const _queryB = LyricsQuery(
  trackId: 'track-b',
  title: 'Night Dancer',
  artist: 'imase',
  album: 'Night Dancer',
  durationMs: 210000,
);

void main() {
  late Directory tempDir;
  late StorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
    await storage.auth.setAccessToken('test-token');
    tempDir = Directory.systemTemp.createTempSync('flutify_smart_cache_test_');
  });

  tearDown(() {
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  SpotifyApiService makeApi({
    http.Response Function(http.Request req)? handler,
  }) => SpotifyApiService(
    storage.auth,
    MockClient((req) async => handler?.call(req) ?? http.Response('{}', 404)),
  );

  test(
    'cold restart replays full rich SYLLABLE_SYNCED SpotifyLyrics with 0 network calls',
    () async {
      var clock = DateTime.utc(2026, 11, 1, 12);
      var amllNetworkCalls = 0;
      var officialCalls = 0;
      final sharedLock = CacheLock();

      SpotifyProvider createProvider() {
        final amllCache = LyricsDiskCache(tempDir, lock: sharedLock);
        final smartCache = SmartLyricsCache(
          tempDir,
          lock: sharedLock,
          now: () => clock,
          sourceCaches: [amllCache],
        );
        final amll = AmllTtmlLyricsSource(
          MockClient((_) async {
            amllNetworkCalls++;
            return http.Response('<tt/>', 200);
          }),
          cache: amllCache,
          parser: (_) => _richSyllableLyrics,
        );
        return SpotifyProvider(
          makeApi(),
          storage.library,
          now: () => clock,
          smartLyricsCache: smartCache,
          lyricsCacheTtlDays: () => 30,
          lyrics: LyricsResolver(
            (_) async {
              officialCalls++;
              return _spotifyLineSynced;
            },
            amllTtml: amll,
            sourceOrder: () => const [
              LyricsSource.amllTtml,
              LyricsSource.spotify,
              LyricsSource.qqMusic,
              LyricsSource.netease,
              LyricsSource.lrclib,
            ],
            preferRichLyrics: () => true,
            fallbackEnabled: () => true,
            translationEnabled: () => false,
          ),
        );
      }

      // Session 1: resolves via AMLL and writes rich resolved lyrics to disk.
      final session1 = createProvider();
      await session1.smartCacheReady;
      final first = await session1.fetchLyrics(_queryA);
      expect(amllNetworkCalls, 1);
      expect(officialCalls, 0);
      expect(first.isSyllableSynced, isTrue);
      expect(session1.cachedLyricsCount, 1);
      session1.dispose();

      // Session 2 (cold restart over same directory): 0 network calls!
      clock = clock.add(const Duration(days: 5));
      final session2 = createProvider();
      addTearDown(session2.dispose);
      await session2.smartCacheReady;
      expect(session2.cachedLyricsCount, 1);

      final replayed = await session2.fetchLyrics(_queryA);
      expect(
        amllNetworkCalls,
        1,
        reason: 'cold restart must hit smart disk cache',
      );
      expect(officialCalls, 0);
      expect(replayed.syncType, 'SYLLABLE_SYNCED');
      expect(replayed.provider, LyricsProvider.amllTtml);
      expect(replayed.translationProvider, LyricsProvider.qqMusic);
      expect(replayed.language, 'ja');
      expect(replayed.songwriters, ['Kenshi Yonezu']);
      expect(replayed.alternatives, hasLength(1));
      expect(replayed.alternatives.first.language, 'en');
      expect(replayed.alternatives.first.lines, ['If it were a dream']);
      final line = replayed.lines.single;
      expect(line.startTimeMs, 1500);
      expect(line.endTimeMs, 5200);
      expect(line.words, '夢ならばどれほど');
      expect(line.translation, '如果这一切都是梦境');
      expect(line.pronunciation, 'yu me na ra ba do re ho do');
      expect(line.agentId, 'v2');
      expect(line.alignment, LyricAlignment.end);
      expect(line.wordTimings, hasLength(3));
      expect(line.wordTimings[0].pronunciation, 'yume');
      expect(line.wordTimings[1].isWhitespace, isTrue);
      expect(line.wordTimings[2].endTimeMs, 5200);
      expect(line.backgroundWords, hasLength(1));
      expect(line.backgroundText, '(oh)');
      expect(line.backgroundTranslation, '（哦）');
      expect(line.backgroundPronunciation, 'o');
    },
  );

  test(
    'Spotify official color-lyrics are cached persistently across cold restarts',
    () async {
      var clock = DateTime.utc(2026, 11, 1);
      var colorLyricsRequests = 0;

      SpotifyProvider createProvider() {
        final api = makeApi(
          handler: (req) {
            if (req.url.path.contains('/color-lyrics/')) {
              colorLyricsRequests++;
              return http.Response(
                jsonEncode({
                  'lyrics': {
                    'syncType': 'LINE_SYNCED',
                    'lines': [
                      {'startTimeMs': '1000', 'words': 'hello official'},
                      {'startTimeMs': '2500', 'words': 'second line'},
                    ],
                  },
                }),
                200,
              );
            }
            return http.Response('{}', 404);
          },
        );
        return SpotifyProvider(
          api,
          storage.library,
          now: () => clock,
          smartLyricsCache: SmartLyricsCache(tempDir, now: () => clock),
          lyricsCacheTtlDays: () => 30,
        );
      }

      final p1 = createProvider();
      await p1.smartCacheReady;
      final first = await p1.fetchLyrics(_queryA);
      expect(first.lines.map((l) => l.words), [
        'hello official',
        'second line',
      ]);
      expect(colorLyricsRequests, 1);
      p1.dispose();

      clock = clock.add(const Duration(days: 10));
      final p2 = createProvider();
      addTearDown(p2.dispose);
      await p2.smartCacheReady;
      final replayed = await p2.fetchLyrics(_queryA);
      expect(replayed.lines.map((l) => l.words), [
        'hello official',
        'second line',
      ]);
      expect(
        colorLyricsRequests,
        1,
        reason: 'official Spotify lyrics must persist',
      );
    },
  );

  test(
    'playing song A at day 20 resets lastPlayedAt so day 35 keeps A and deletes unplayed B (resolved + source caches)',
    () async {
      var clock = DateTime.utc(2026, 11, 1, 10);
      var networkCalls = 0;
      final sharedLock = CacheLock();

      SpotifyProvider createProvider({int ttlDays = 30}) {
        final sourceCache = LyricsDiskCache(tempDir, lock: sharedLock);
        final smartCache = SmartLyricsCache(
          tempDir,
          lock: sharedLock,
          now: () => clock,
          sourceCaches: [sourceCache],
        );
        final amll = AmllTtmlLyricsSource(
          MockClient((_) async {
            networkCalls++;
            return http.Response('<tt/>', 200);
          }),
          cache: sourceCache,
          parser: (_) => _richSyllableLyrics,
        );
        final lrclib = LrclibLyricsSource(
          LrclibClient(MockClient((_) async => http.Response('[]', 200))),
          cache: sourceCache,
        );
        final qq = QqTranslationSource(
          QqMusicClient(MockClient((_) async => http.Response('{}', 200))),
          cache: sourceCache,
        );
        final netease = NeteaseTranslationSource(
          NeteaseClient(MockClient((_) async => http.Response('{}', 200))),
          cache: sourceCache,
        );
        return SpotifyProvider(
          makeApi(),
          storage.library,
          now: () => clock,
          smartLyricsCache: smartCache,
          lyricsCacheTtlDays: () => ttlDays,
          lyrics: LyricsResolver(
            (_) async => _spotifyLineSynced,
            amllTtml: amll,
            fallback: lrclib,
            qqTranslation: qq,
            translation: netease,
            sourceOrder: () => const [
              LyricsSource.amllTtml,
              LyricsSource.spotify,
              LyricsSource.qqMusic,
              LyricsSource.netease,
              LyricsSource.lrclib,
            ],
            preferRichLyrics: () => true,
            fallbackEnabled: () => true,
            translationEnabled: () => false,
          ),
        );
      }

      // Day 0: cache both Track A and Track B, plus seed extra source cache blobs for both.
      final day0 = createProvider();
      await day0.smartCacheReady;
      await day0.fetchLyrics(_queryA);
      await day0.fetchLyrics(_queryB);
      expect(networkCalls, 2);
      expect(day0.cachedLyricsCount, 2);

      final probeSourceCache = LyricsDiskCache(tempDir, lock: sharedLock);
      await probeSourceCache.write(
        QqTranslationSource.cacheKey(_queryA),
        '{"lrc":"a"}',
      );
      await probeSourceCache.write(
        QqTranslationSource.cacheKey(_queryB),
        '{"lrc":"b"}',
      );
      await probeSourceCache.write(
        NeteaseTranslationSource.cacheKey(_queryB),
        '{"lrc":"b"}',
      );
      await probeSourceCache.write(
        LrclibLyricsSource.cacheKey(_queryB),
        '[00:01.00]b',
      );
      expect(
        await probeSourceCache.read(AmllTtmlLyricsSource.cacheKey(_queryA)),
        isNotNull,
      );
      expect(
        await probeSourceCache.read(AmllTtmlLyricsSource.cacheKey(_queryB)),
        isNotNull,
      );
      day0.dispose();

      // Day 20: user plays Track A (even without opening lyrics panel) -> refreshes lastPlayedAt.
      clock = clock.add(const Duration(days: 20));
      final day20 = createProvider();
      await day20.smartCacheReady;
      day20.recordTrackPlayed(_queryA.trackId);
      await day20.flushLyricsCache();
      day20.dispose();

      // Day 35 (ttl = 30d): startup sweep keeps A (15d idle) and deletes B (35d idle).
      clock = clock.add(const Duration(days: 15));
      final day35 = createProvider(ttlDays: 30);
      addTearDown(day35.dispose);
      await day35.smartCacheReady;

      expect(day35.cachedLyricsCount, 1);
      // Track A: resolved JSON and source blobs survive; 0 network calls on replay!
      final resolvedFileA = File(
        '${tempDir.path}${Platform.pathSeparator}${SmartLyricsCache.resolvedFileName(_queryA.trackId)}',
      );
      final resolvedFileB = File(
        '${tempDir.path}${Platform.pathSeparator}${SmartLyricsCache.resolvedFileName(_queryB.trackId)}',
      );
      expect(await resolvedFileA.exists(), isTrue);
      expect(await resolvedFileB.exists(), isFalse);
      expect(
        await probeSourceCache.read(AmllTtmlLyricsSource.cacheKey(_queryA)),
        isNotNull,
      );
      expect(
        await probeSourceCache.read(QqTranslationSource.cacheKey(_queryA)),
        isNotNull,
      );
      // Track B: ALL associated source blobs were purged too!
      expect(
        await probeSourceCache.read(AmllTtmlLyricsSource.cacheKey(_queryB)),
        isNull,
      );
      expect(
        await probeSourceCache.read(QqTranslationSource.cacheKey(_queryB)),
        isNull,
      );
      expect(
        await probeSourceCache.read(NeteaseTranslationSource.cacheKey(_queryB)),
        isNull,
      );
      expect(
        await probeSourceCache.read(LrclibLyricsSource.cacheKey(_queryB)),
        isNull,
      );

      final callsBeforeReplayA = networkCalls;
      final replayedA = await day35.fetchLyrics(_queryA);
      expect(replayedA.isSyllableSynced, isTrue);
      expect(
        networkCalls,
        callsBeforeReplayA,
        reason: 'Track A should still hit disk at day 35',
      );

      // Track B must re-fetch over network because it was deleted.
      await day35.fetchLyrics(_queryB);
      expect(networkCalls, callsBeforeReplayA + 1);
    },
  );

  test(
    'transient network error (cacheable: false) is NEVER persisted; confirmed empty uses 3-day short TTL',
    () async {
      var clock = DateTime.utc(2026, 11, 1);
      var amllStatus = 503;
      var officialStatus = 404;
      var amllCalls = 0;
      var officialCalls = 0;

      SpotifyProvider createProvider() {
        final amll = AmllTtmlLyricsSource(
          MockClient((_) async {
            amllCalls++;
            if (amllStatus == 200) return http.Response('<tt/>', 200);
            return http.Response('', amllStatus);
          }),
          parser: (_) => _richSyllableLyrics,
        );
        return SpotifyProvider(
          makeApi(),
          storage.library,
          now: () => clock,
          smartLyricsCache: SmartLyricsCache(tempDir, now: () => clock),
          lyricsCacheTtlDays: () => 30,
          lyrics: LyricsResolver(
            (_) async {
              officialCalls++;
              if (officialStatus == 404) return const SpotifyLyrics(lines: []);
              throw StateError('503');
            },
            amllTtml: amll,
            sourceOrder: () => const [
              LyricsSource.amllTtml,
              LyricsSource.spotify,
              LyricsSource.qqMusic,
              LyricsSource.netease,
              LyricsSource.lrclib,
            ],
            fallbackEnabled: () => true,
            preferRichLyrics: () => true,
          ),
        );
      }

      // Case 1: AMLL 503 + Spotify 404 -> ResolvedLyrics(empty, cacheable: false) -> NOT persisted!
      final p1 = createProvider();
      await p1.smartCacheReady;
      final transient = await p1.fetchLyrics(_queryA);
      expect(transient.lines, isEmpty);
      expect(p1.cachedLyricsCount, 0);
      final fileA = File(
        '${tempDir.path}${Platform.pathSeparator}${SmartLyricsCache.resolvedFileName(_queryA.trackId)}',
      );
      expect(await fileA.exists(), isFalse);
      p1.dispose();

      // Cold restart retries AMLL immediately and succeeds when AMLL recovers!
      amllStatus = 200;
      final p2 = createProvider();
      await p2.smartCacheReady;
      final recovered = await p2.fetchLyrics(_queryA);
      expect(recovered.isSyllableSynced, isTrue);
      // After the default mirror returns 503, fall back to GitHub once more
      expect(amllCalls, 3);
      p2.dispose();

      // Case 2: Confirmed empty (AMLL 404 + Spotify 404, cacheable: true) -> cached for 3 days.
      amllStatus = 404;
      officialStatus = 404;
      amllCalls = 0;
      officialCalls = 0;

      final p3 = createProvider();
      await p3.smartCacheReady;
      final confirmedEmpty = await p3.fetchLyrics(_queryB);
      expect(confirmedEmpty.lines, isEmpty);
      expect(amllCalls, 1);
      expect(officialCalls, 1);
      p3.dispose();

      // Day 1: cold restart hits cached empty without network calls.
      clock = clock.add(const Duration(days: 1));
      final p4 = createProvider();
      await p4.smartCacheReady;
      final cachedEmpty = await p4.fetchLyrics(_queryB);
      expect(cachedEmpty.lines, isEmpty);
      expect(amllCalls, 1, reason: 'confirmed empty is cached within 3 days');
      expect(officialCalls, 1);
      p4.dispose();

      // Day 4 (> 3d empty TTL): expired, retries network and picks up newly published lyrics!
      clock = clock.add(const Duration(days: 3, hours: 1));
      amllStatus = 200;
      final p5 = createProvider();
      addTearDown(p5.dispose);
      await p5.smartCacheReady;
      final nowAvailable = await p5.fetchLyrics(_queryB);
      expect(nowAvailable.isSyllableSynced, isTrue);
      expect(amllCalls, 2);
    },
  );

  test(
    'configSignature change bypasses mismatched disk cache; refetchLyrics and clearLyricsCache purge disk',
    () async {
      final clock = DateTime.utc(2026, 11, 1);
      var sourceOrder = LyricsSource.defaultOrder;
      var preferRich = false;
      var officialCalls = 0;
      var amllCalls = 0;
      final sharedLock = CacheLock();

      SpotifyProvider createProvider() {
        final amllCache = LyricsDiskCache(tempDir, lock: sharedLock);
        final smartCache = SmartLyricsCache(
          tempDir,
          lock: sharedLock,
          now: () => clock,
          sourceCaches: [amllCache],
        );
        return SpotifyProvider(
          makeApi(),
          storage.library,
          now: () => clock,
          smartLyricsCache: smartCache,
          lyricsCacheTtlDays: () => 30,
          lyrics: LyricsResolver(
            (_) async {
              officialCalls++;
              return _spotifyLineSynced;
            },
            amllTtml: AmllTtmlLyricsSource(
              MockClient((_) async {
                amllCalls++;
                return http.Response('<tt/>', 200);
              }),
              cache: amllCache,
              parser: (_) => _richSyllableLyrics,
            ),
            sourceOrder: () => sourceOrder,
            preferRichLyrics: () => preferRich,
            fallbackEnabled: () => true,
            translationEnabled: () => false,
          ),
        );
      }

      // Start with Spotify first & preferRich = false -> caches LINE_SYNCED Spotify result.
      sourceOrder = const [
        LyricsSource.spotify,
        LyricsSource.amllTtml,
        LyricsSource.qqMusic,
        LyricsSource.netease,
        LyricsSource.lrclib,
      ];
      preferRich = false;
      final p1 = createProvider();
      await p1.smartCacheReady;
      final lineSynced = await p1.fetchLyrics(_queryA);
      expect(lineSynced.provider, LyricsProvider.spotify);
      expect(officialCalls, 1);
      expect(amllCalls, 0);
      p1.dispose();

      Future<void> waitForUpgrade(SpotifyProvider p, int genBefore) {
        final id = _queryA.trackId;
        if (p.lyricsGenerationFor(id) > genBefore) return Future.value();
        final done = Completer<void>();
        void listener() {
          if (p.lyricsGenerationFor(id) > genBefore && !done.isCompleted) {
            p.removeListener(listener);
            done.complete();
          }
        }

        p.addListener(listener);
        return done.future.timeout(const Duration(seconds: 5));
      }

      // Switch preferRich = true -> configSignature changes -> bypasses stale LINE_SYNCED disk cache!
      preferRich = true;
      final p2 = createProvider();
      await p2.smartCacheReady;
      final p2Gen = p2.lyricsGenerationFor(_queryA.trackId);
      final upgraded = await p2.fetchLyrics(_queryA);
      // Note: preliminary emits LINE_SYNCED first, then upgrades to SYLLABLE_SYNCED in background.
      expect(upgraded.provider, LyricsProvider.spotify);
      await waitForUpgrade(p2, p2Gen);
      expect(
        p2.cachedLyrics(_queryA.trackId)?.provider,
        LyricsProvider.amllTtml,
      );
      expect(amllCalls, 1);

      // Cold restart with preferRich = true replays upgraded SYLLABLE_SYNCED directly (0 network calls)!
      p2.dispose();
      final p3 = createProvider();
      await p3.smartCacheReady;
      final directRich = await p3.fetchLyrics(_queryA);
      expect(directRich.provider, LyricsProvider.amllTtml);
      expect(directRich.isSyllableSynced, isTrue);
      expect(amllCalls, 1);
      expect(officialCalls, 2);

      // refetchLyrics purges RAM + SmartLyricsCache + AMLL disk cache and fetches fresh.
      final p3GenBeforeRefetch = p3.lyricsGenerationFor(_queryA.trackId);
      final refetched = await p3.refetchLyrics(_queryA);
      // refetchLyrics bumps the track's lyrics generation twice: once for the
      // reset and once for the background upgrade.
      await waitForUpgrade(p3, p3GenBeforeRefetch + 1);
      expect(refetched.provider, LyricsProvider.spotify);
      expect(
        p3.cachedLyrics(_queryA.trackId)?.provider,
        LyricsProvider.amllTtml,
      );
      expect(amllCalls, 2);

      // clearLyricsCache purges all disk files cleanly (0 failed, 0 cached).
      final clearResult = await p3.clearLyricsCache();
      expect(clearResult.failed, 0);
      expect(p3.cachedLyricsCount, 0);
      expect(tempDir.listSync(), isEmpty);
      p3.dispose();
    },
  );

  test(
    'LRU maxEntries evicts least-recently-played tracks (resolved + source) and recovers corrupted index',
    () async {
      var clock = DateTime.utc(2026, 11, 1);
      final lock = CacheLock();
      final sourceCache = LyricsDiskCache(tempDir, lock: lock);
      final smart = SmartLyricsCache(
        tempDir,
        lock: lock,
        now: () => clock,
        maxEntries: 2,
        sourceCaches: [sourceCache],
      );

      LyricsQuery q(String id) => LyricsQuery(trackId: id, title: id);

      // Write t1 (day 0) and t2 (day 1)
      await sourceCache.write('amll|v1|t1', '<tt>1</tt>');
      await smart.write(
        q('t1'),
        _spotifyLineSynced,
        configSignature: 'sig',
        sourceKeys: const ['amll|v1|t1'],
      );

      clock = clock.add(const Duration(days: 1));
      await sourceCache.write('amll|v1|t2', '<tt>2</tt>');
      await smart.write(
        q('t2'),
        _spotifyLineSynced,
        configSignature: 'sig',
        sourceKeys: const ['amll|v1|t2'],
      );

      // Touch t1 on day 2 so t2 becomes LRU!
      clock = clock.add(const Duration(days: 1));
      smart.touch('t1');
      await smart.flush();

      // Write t3 on day 3 -> maxEntries=2 evicts t2 (not t1!)
      clock = clock.add(const Duration(days: 1));
      await sourceCache.write('amll|v1|t3', '<tt>3</tt>');
      await smart.write(
        q('t3'),
        _spotifyLineSynced,
        configSignature: 'sig',
        sourceKeys: const ['amll|v1|t3'],
      );

      expect(smart.cachedTrackIds, {'t1', 't3'});
      expect(await sourceCache.read('amll|v1|t2'), isNull);
      expect(await sourceCache.read('amll|v1|t1'), isNotNull);
      expect(await sourceCache.read('amll|v1|t3'), isNotNull);

      // Verify flat directory (no subdirectories) and index corruption recovery!
      expect(tempDir.listSync().every((e) => e is File), isTrue);
      final indexFile = File(
        '${tempDir.path}${Platform.pathSeparator}${SmartLyricsCache.indexFileName}',
      );
      await indexFile.writeAsString('{corrupt json');

      final recovered = SmartLyricsCache(tempDir, lock: lock, now: () => clock);
      await recovered.initialize();
      expect(recovered.cachedTrackIds, {'t1', 't3'});
      final hit = await recovered.read(
        't1',
        expectedConfigSignature: 'sig',
        ttlDays: 30,
      );
      expect(hit, isNotNull);
      expect(hit!.lines.first.words, '夢ならばどれほど');

      // CacheLocation.clearDirectory removes everything with 0 failures.
      final cleared = await CacheLocation.clearDirectory(tempDir.path);
      expect(cleared.failed, 0);
      expect(tempDir.listSync(), isEmpty);
    },
  );

  test(
    'pending touch before initialize protects active track from startup TTL sweep and ttl=0 disables expiry',
    () async {
      var clock = DateTime.utc(2026, 11, 1);
      final first = SmartLyricsCache(tempDir, now: () => clock);
      await first.write(_queryA, _spotifyLineSynced, configSignature: 'sig');
      await first.write(_queryB, _spotifyLineSynced, configSignature: 'sig');

      // Jump 60 days forward: ttl=0 keeps everything.
      clock = clock.add(const Duration(days: 60));
      final neverExpire = SmartLyricsCache(tempDir, now: () => clock);
      final noEvict = await neverExpire.sweepExpired(ttlDays: 0);
      expect(noEvict.evictedCount, 0);
      expect(neverExpire.countSync, 2);

      // Fresh instance: touch Track A BEFORE initialize/sweep -> A survives 30d sweep, B is evicted.
      final fresh = SmartLyricsCache(tempDir, now: () => clock);
      fresh.touch(_queryA.trackId);
      final swept = await fresh.sweepExpired(ttlDays: 30);
      expect(swept.evictedTrackIds, {_queryB.trackId});
      expect(fresh.cachedTrackIds, {_queryA.trackId});
      fresh.cancelPendingFlush();
    },
  );

  testWidgets(
    'LyricsSection and PrivacySection display cached count and update lyricsCacheTtlDays',
    (tester) async {
      final prefs = PreferencesProvider(storage.preferences);
      addTearDown(prefs.dispose);
      final smartCache = SmartLyricsCache(tempDir);
      late SpotifyProvider spotify;
      await tester.runAsync(() async {
        await smartCache.write(
          _queryA,
          _richSyllableLyrics,
          configSignature: 'sig',
        );
        spotify = SpotifyProvider(
          makeApi(),
          storage.library,
          smartLyricsCache: smartCache,
          lyricsCacheTtlDays: () => prefs.prefs.lyricsCacheTtlDays,
        );
        await spotify.smartCacheReady;
      });
      addTearDown(spotify.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: prefs),
            ChangeNotifierProvider.value(value: spotify),
          ],
          child: const MaterialApp(
            locale: Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(children: [LyricsSection(), PrivacySection()]),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('歌词智能缓存期限'), findsOneWidget);
      expect(find.textContaining('已缓存 1 首'), findsWidgets);
      expect(prefs.prefs.lyricsCacheTtlDays, 30);

      final sevenDays = find.text('7 天');
      await tester.ensureVisible(sevenDays);
      await tester.tap(sevenDays);
      await tester.pumpAndSettle();

      expect(prefs.prefs.lyricsCacheTtlDays, 7);
      expect(
        AppPreferences.decode(
          storage.preferences.preferencesJson,
        ).lyricsCacheTtlDays,
        7,
      );
      expect(tester.takeException(), isNull);
    },
  );

  test(
    'AppLifecycleState.paused immediately flushes pending lastPlayedAt touches on mobile backgrounding',
    () async {
      final binding = TestWidgetsFlutterBinding.ensureInitialized();
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      addTearDown(
        () => binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed),
      );

      var clock = DateTime.utc(2026, 11, 1, 10);
      final smartCache = SmartLyricsCache(
        tempDir,
        now: () => clock,
        // Long debounce guarantees the timer alone cannot fire before lifecycle pause.
        flushDebounce: const Duration(minutes: 10),
      );
      await smartCache.write(
        _queryA,
        _richSyllableLyrics,
        configSignature: 'sig',
      );
      final spotify = SpotifyProvider(
        makeApi(),
        storage.library,
        now: () => clock,
        smartLyricsCache: smartCache,
        lyricsCacheTtlDays: () => 30,
      );
      addTearDown(() {
        spotify.dispose();
        smartCache.cancelPendingFlush();
      });
      await spotify.smartCacheReady;

      // Advance 15 days and record playback without manual flush.
      clock = clock.add(const Duration(days: 15));
      final expectedMs = clock.millisecondsSinceEpoch;
      spotify.recordTrackPlayed(_queryA.trackId);

      // Simulate Android/iOS backgrounding before debounce timer fires.
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      // Serialize behind any in-flight flush on smartCache.lock to wait deterministically.
      await smartCache.lock.run(() async {});

      // Cold-read disk index in a brand new instance to verify durability!
      final reloaded = SmartLyricsCache(tempDir, now: () => clock);
      await reloaded.initialize();
      expect(reloaded.entrySync(_queryA.trackId)?.lastPlayedAtMs, expectedMs);
      reloaded.cancelPendingFlush();
    },
  );

  test(
    'refetchLyrics evicts recorded sourceKeys from SmartLyricsCache even when query metadata changes',
    () async {
      final sharedLock = CacheLock();
      final sourceCache = LyricsDiskCache(tempDir, lock: sharedLock);
      final smartCache = SmartLyricsCache(
        tempDir,
        lock: sharedLock,
        sourceCaches: [sourceCache],
      );
      const customSourceKey = 'custom|v1|legacy-track-a';
      await sourceCache.write(customSourceKey, '[00:01.00]stale source');
      await smartCache.write(
        _queryA,
        _spotifyLineSynced,
        configSignature: 'v1|amllTtml,spotify,qqMusic,netease,lrclib|1|0|0|0|',
        sourceKeys: const [customSourceKey],
      );
      expect(await sourceCache.read(customSourceKey), isNotNull);

      final provider = SpotifyProvider(
        makeApi(),
        storage.library,
        smartLyricsCache: smartCache,
        lyrics: LyricsResolver(
          (_) async => _spotifyLineSynced,
          fallback: LrclibLyricsSource(
            LrclibClient(MockClient((_) async => http.Response('[]', 200))),
            cache: sourceCache,
          ),
        ),
      );
      addTearDown(provider.dispose);
      await provider.smartCacheReady;

      await provider.refetchLyrics(
        const LyricsQuery(trackId: 'track-a', title: 'Lemon (Remastered)'),
      );
      expect(await sourceCache.read(customSourceKey), isNull);
    },
  );

  test(
    'toggling richLyricsEnabled false -> true -> false separates configSignature, skips AMLL/rich upgrade when OFF, strips fallback syllable fields, and upgrades when ON',
    () async {
      final clock = DateTime.utc(2026, 11, 1);
      var richEnabled = false;
      var amllCalls = 0;
      var officialCalls = 0;
      final sharedLock = CacheLock();
      final amllCache = LyricsDiskCache(tempDir, lock: sharedLock);
      final smartCache = SmartLyricsCache(
        tempDir,
        lock: sharedLock,
        now: () => clock,
        sourceCaches: [amllCache],
      );
      final amll = AmllTtmlLyricsSource(
        MockClient((_) async {
          amllCalls++;
          return http.Response('<tt/>', 200);
        }),
        cache: amllCache,
        parser: (_) => _richSyllableLyrics,
      );
      final resolver = LyricsResolver(
        (id) async {
          officialCalls++;
          if (id == _queryB.trackId) {
            // Simulate a fallback/source returning SYLLABLE_SYNCED while rich mode is OFF.
            return _richSyllableLyrics;
          }
          return _spotifyLineSynced;
        },
        amllTtml: amll,
        richLyricsEnabled: () => richEnabled,
        preferRichLyrics: () => richEnabled,
        pronunciationEnabled: () => richEnabled,
        fallbackEnabled: () => true,
        translationEnabled: () => false,
        // Even if AMLL is ranked first, richLyricsEnabled == false must skip it!
        sourceOrder: () => const [
          LyricsSource.amllTtml,
          LyricsSource.spotify,
          LyricsSource.qqMusic,
          LyricsSource.netease,
          LyricsSource.lrclib,
        ],
      );
      final provider = SpotifyProvider(
        makeApi(),
        storage.library,
        now: () => clock,
        smartLyricsCache: smartCache,
        lyricsCacheTtlDays: () => 30,
        lyrics: resolver,
      );
      addTearDown(provider.dispose);
      await provider.smartCacheReady;

      // 1. richLyricsEnabled == false: skips AMLL, separates configSignature, excludes AMLL cache key.
      final classicSig = resolver.configSignature;
      expect(
        resolver.sourceCacheKeys(_queryA),
        isNot(contains(AmllTtmlLyricsSource.cacheKey(_queryA))),
      );
      final classic = await provider.fetchLyrics(_queryA);
      expect(classic.provider, LyricsProvider.spotify);
      expect(classic.syncType, 'LINE_SYNCED');
      expect(classic.isSyllableSynced, isFalse);
      expect(amllCalls, 0);
      expect(officialCalls, 1);

      // Fallback SYLLABLE_SYNCED source is cleanly stripped to pure LINE_SYNCED when OFF.
      final stripped = await provider.fetchLyrics(_queryB);
      expect(stripped.syncType, 'LINE_SYNCED');
      expect(stripped.isSyllableSynced, isFalse);
      expect(stripped.songwriters, isEmpty);
      final strippedLine = stripped.lines.single;
      expect(strippedLine.endTimeMs, isNull);
      expect(strippedLine.wordTimings, isEmpty);
      expect(strippedLine.backgroundWords, isEmpty);
      expect(strippedLine.backgroundText, isEmpty);
      expect(strippedLine.pronunciation, isEmpty);
      expect(strippedLine.agentId, isNull);
      expect(strippedLine.alignment, LyricAlignment.full);
      expect(strippedLine.translation, '如果这一切都是梦境');

      // 2. Toggle richLyricsEnabled -> true + invalidateResolvedLyrics():
      //    configSignature changes, bypasses classic disk cache, upgrades via AMLL!
      richEnabled = true;
      final richSig = resolver.configSignature;
      expect(richSig, isNot(classicSig));
      expect(
        resolver.sourceCacheKeys(_queryA),
        contains(AmllTtmlLyricsSource.cacheKey(_queryA)),
      );
      final genBeforeOn = provider.lyricsGeneration;
      provider.invalidateResolvedLyrics();
      expect(provider.lyricsGeneration, genBeforeOn + 1);
      expect(provider.cachedLyrics(_queryA.trackId), isNull);

      final upgraded = await provider.fetchLyrics(_queryA);
      expect(upgraded.provider, LyricsProvider.amllTtml);
      expect(upgraded.syncType, 'SYLLABLE_SYNCED');
      expect(upgraded.isSyllableSynced, isTrue);
      expect(upgraded.lines.single.wordTimings, hasLength(3));
      expect(amllCalls, 1);

      // 3. Toggle richLyricsEnabled -> false + invalidateResolvedLyrics():
      //    configSignature flips back, bypasses rich disk cache, returns classic LINE_SYNCED without AMLL!
      richEnabled = false;
      expect(resolver.configSignature, classicSig);
      final genBeforeOff = provider.lyricsGeneration;
      provider.invalidateResolvedLyrics();
      expect(provider.lyricsGeneration, genBeforeOff + 1);

      final backToClassic = await provider.fetchLyrics(_queryA);
      expect(backToClassic.provider, LyricsProvider.spotify);
      expect(backToClassic.syncType, 'LINE_SYNCED');
      expect(backToClassic.isSyllableSynced, isFalse);
      expect(
        amllCalls,
        1,
        reason: 'AMLL must not be queried after toggling OFF',
      );
      expect(officialCalls, 3);
    },
  );

  test('智能缓存写盘失败不抛错，也不写入索引', () async {
    // The cache directory's path is taken by a regular file: creating the
    // directory / writing temp files both fail (like a full disk or a removed
    // SD card)
    final blocker = File('${tempDir.path}${Platform.pathSeparator}blocked')
      ..writeAsStringSync('x');
    final smart = SmartLyricsCache(Directory(blocker.path));
    await smart.initialize();
    await smart.write(_queryA, _spotifyLineSynced, configSignature: 'sig');
    expect(smart.countSync, 0);
    expect(
      await smart.read(
        _queryA.trackId,
        expectedConfigSignature: 'sig',
        ttlDays: 30,
      ),
      isNull,
    );
  });

  test('智能缓存写盘失败时仍显示已解析的歌词（含后台逐字升级）', () async {
    final blocker = File('${tempDir.path}${Platform.pathSeparator}blocked')
      ..writeAsStringSync('x');
    final amllGate = Completer<void>();
    final provider = SpotifyProvider(
      makeApi(),
      storage.library,
      smartLyricsCache: SmartLyricsCache(Directory(blocker.path)),
      lyrics: LyricsResolver(
        (id) async => _spotifyLineSynced,
        amllTtml: AmllTtmlLyricsSource(
          MockClient((req) async {
            if (!req.url.path.contains(_queryB.trackId)) {
              return http.Response('', 404);
            }
            await amllGate.future;
            return http.Response('<tt/>', 200);
          }),
          parser: (_) => _richSyllableLyrics,
        ),
        sourceOrder: () => const [LyricsSource.spotify, LyricsSource.amllTtml],
        preferRichLyrics: () => true,
        translationEnabled: () => false,
      ),
    );
    addTearDown(provider.dispose);
    await provider.smartCacheReady;

    // No first frame: resolves in one go, and still returns and stays in memory
    // when writing to disk fails
    final a = await provider.fetchLyrics(_queryA);
    expect(a.lines.map((l) => l.words), ['夢ならばどれほど', '未だにあなたのことを夢にみる']);
    expect(provider.cachedLyrics(_queryA.trackId), same(a));

    // Line-synced first frame, then a background upgrade to word-synced: the
    // upgrade must reach the view even when writing to disk fails
    final genB = provider.lyricsGenerationFor(_queryB.trackId);
    final first = await provider.fetchLyrics(_queryB);
    expect(first.isSyllableSynced, isFalse);
    amllGate.complete();
    for (
      var i = 0;
      i < 100 && provider.lyricsGenerationFor(_queryB.trackId) == genB;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(provider.lyricsGenerationFor(_queryB.trackId), genB + 1);
    expect(provider.cachedLyrics(_queryB.trackId)?.isSyllableSynced, isTrue);
    expect(provider.cachedLyricsCount, 2);
  });

  test('另一首歌的后台升级只改变那首歌的歌词代数', () async {
    final amllGate = Completer<void>();
    final provider = SpotifyProvider(
      makeApi(),
      storage.library,
      lyrics: LyricsResolver(
        (id) async => _spotifyLineSynced,
        amllTtml: AmllTtmlLyricsSource(
          MockClient((req) async {
            if (!req.url.path.contains(_queryA.trackId)) {
              return http.Response('', 404);
            }
            await amllGate.future;
            return http.Response('<tt/>', 200);
          }),
          parser: (_) => _richSyllableLyrics,
        ),
        sourceOrder: () => const [LyricsSource.spotify, LyricsSource.amllTtml],
        preferRichLyrics: () => true,
        translationEnabled: () => false,
      ),
    );
    addTearDown(provider.dispose);
    await provider.fetchLyrics(_queryA);
    await provider.fetchLyrics(_queryB);
    final genA = provider.lyricsGenerationFor(_queryA.trackId);
    final genB = provider.lyricsGenerationFor(_queryB.trackId);
    final global = provider.lyricsGeneration;
    amllGate.complete();
    for (
      var i = 0;
      i < 100 && provider.lyricsGenerationFor(_queryA.trackId) == genA;
      i++
    ) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(provider.lyricsGenerationFor(_queryA.trackId), genA + 1);
    expect(provider.lyricsGenerationFor(_queryB.trackId), genB);
    expect(provider.lyricsGeneration, global);

    // Invalidating everything still changes the generation of every track
    provider.invalidateResolvedLyrics();
    expect(provider.lyricsGenerationFor(_queryB.trackId), genB + 1);
  });

  test('Spotify 官方歌词请求失败时，后面来源补上的结果不落盘、只在内存里保留一段时间', () async {
    var clock = DateTime.utc(2026, 11, 1);
    var officialCalls = 0;
    var officialFails = true;
    final smart = SmartLyricsCache(tempDir, now: () => clock);
    final provider = SpotifyProvider(
      makeApi(),
      storage.library,
      now: () => clock,
      smartLyricsCache: smart,
      lyricsCacheTtlDays: () => 30,
      lyrics: LyricsResolver(
        (_) async {
          officialCalls++;
          if (officialFails) throw StateError('503');
          return _spotifyLineSynced;
        },
        amllTtml: AmllTtmlLyricsSource(
          MockClient((_) async => http.Response('<tt/>', 200)),
          parser: (_) => _richSyllableLyrics,
        ),
        // Spotify ranked first, word sync not required: with Spotify healthy the
        // official line-synced lyrics should be used directly
        sourceOrder: () => const [LyricsSource.spotify, LyricsSource.amllTtml],
        preferRichLyrics: () => false,
        translationEnabled: () => false,
      ),
    );
    addTearDown(provider.dispose);
    await provider.smartCacheReady;

    final fallback = await provider.fetchLyrics(_queryA);
    expect(fallback.provider, LyricsProvider.amllTtml);
    expect(officialCalls, 1);
    expect(smart.countSync, 0, reason: 'Spotify 出错时补上的结果不能落盘');
    expect(
      File(
        '${tempDir.path}${Platform.pathSeparator}${SmartLyricsCache.resolvedFileName(_queryA.trackId)}',
      ).existsSync(),
      isFalse,
    );

    // Within the memory retention period: neither view rebuilds nor reopening
    // refetch
    clock = clock.add(const Duration(minutes: 5));
    expect(await provider.fetchLyrics(_queryA), same(fallback));
    expect(officialCalls, 1);

    // After the retention period Spotify is requested again; once it recovers,
    // the official lyrics are used and written to disk
    clock = clock.add(const Duration(minutes: 6));
    officialFails = false;
    final official = await provider.fetchLyrics(_queryA);
    expect(officialCalls, 2);
    expect(official.provider, LyricsProvider.spotify);
    expect(smart.countSync, 1);
  });

  test('LyricsResolver：Spotify 正常返回时同一结果照常可缓存', () async {
    final resolver = LyricsResolver(
      (_) async => const SpotifyLyrics(lines: []),
      amllTtml: AmllTtmlLyricsSource(
        MockClient((_) async => http.Response('<tt/>', 200)),
        parser: (_) => _richSyllableLyrics,
      ),
      sourceOrder: () => const [LyricsSource.spotify, LyricsSource.amllTtml],
      translationEnabled: () => false,
    );
    final ok = await resolver.resolve(_queryA);
    expect(ok.lyrics.provider, LyricsProvider.amllTtml);
    expect(ok.cacheable, isTrue);

    final failing = LyricsResolver(
      (_) async => throw StateError('401'),
      amllTtml: AmllTtmlLyricsSource(
        MockClient((_) async => http.Response('<tt/>', 200)),
        parser: (_) => _richSyllableLyrics,
      ),
      sourceOrder: () => const [LyricsSource.spotify, LyricsSource.amllTtml],
      translationEnabled: () => false,
    );
    final viaFallback = await failing.resolve(_queryA);
    expect(viaFallback.lyrics.provider, LyricsProvider.amllTtml);
    expect(viaFallback.cacheable, isFalse);
  });
}
