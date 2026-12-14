import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/services/lyrics/amll_ttml_source.dart';
import 'package:flutify_app/services/lyrics/community_lyrics.dart';
import 'package:flutify_app/services/lyrics/lyrics_disk_cache.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

const _sampleTtml = '''
<?xml version="1.0" encoding="utf-8"?>
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
    xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
    itunes:timing="Word"
    xml:lang="ja">
  <head>
    <metadata>
      <ttm:agent type="person" xml:id="v1"/>
      <ttm:agent type="person" xml:id="v2"/>
      <itunes:songwriters>
        <itunes:songwriter>Kenshi Yonezu</itunes:songwriter>
      </itunes:songwriters>
    </metadata>
  </head>
  <body>
    <div>
      <p begin="00:01.500" end="00:04.200" ttm:agent="v1">
        <span begin="00:01.500" end="00:02.100">夢</span><span begin="00:02.100" end="00:03.000">ならば</span>
        <span ttm:role="x-bg">(<span begin="00:03.100" end="00:04.000">ooh</span><span ttm:role="x-translation">哦</span>)</span>
        <span ttm:role="x-translation">如果这一切都是梦境</span>
        <span ttm:role="x-roman">yu me na ra ba</span>
      </p>
      <p begin="00:05.000" end="00:07.800" ttm:agent="v2">
        <span begin="00:05.000" end="00:06.100">Hello</span> <span begin="00:06.200" end="00:07.800">world</span>
        <span ttm:role="x-translation">你好世界</span>
      </p>
    </div>
  </body>
</tt>
''';

const _query = LyricsQuery(
  trackId: '4cOdK2wGLETKBW3PvgPWqT',
  title: 'Lemon',
  artist: 'Kenshi Yonezu',
  durationMs: 255000,
);

void main() {
  late Directory dir;
  late LyricsDiskCache cache;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('flutify_amll_test');
    cache = LyricsDiskCache(dir);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('AmllTtmlLyricsSource URL & mirror validation', () {
    test('builds default AMLL mirror URL and validates mirrors', () {
      expect(
        AmllTtmlLyricsSource.buildTrackUri('abc123').toString(),
        'https://amll-ttml-db.stevexmh.net/spotify/abc123',
      );
      expect(
        AmllTtmlLyricsSource.buildTrackUri(
          'abc123',
          mirrorUrl:
              'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main/',
        ).toString(),
        'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main/spotify-lyrics/abc123.ttml',
      );
      expect(
        AmllTtmlLyricsSource.buildTrackUri(
          'abc123',
          mirrorUrl: 'https://mirror.example.com/custom/{trackId}.ttml',
        ).toString(),
        'https://mirror.example.com/custom/abc123.ttml',
      );

      expect(AmllTtmlLyricsSource.isValidMirrorUrl(''), isTrue);
      expect(
        AmllTtmlLyricsSource.isValidMirrorUrl('https://mirror.example.com/db'),
        isTrue,
      );
      expect(
        AmllTtmlLyricsSource.isValidMirrorUrl('file:///etc/passwd'),
        isFalse,
      );
      expect(
        AmllTtmlLyricsSource.isValidMirrorUrl('ftp://example.com'),
        isFalse,
      );
      expect(AmllTtmlLyricsSource.isValidMirrorUrl('not a url'), isFalse);

      // Invalid mirror falls back safely to default base URL.
      expect(
        AmllTtmlLyricsSource.buildTrackUri(
          'abc123',
          mirrorUrl: 'file:///etc/passwd',
        ).toString(),
        'https://amll-ttml-db.stevexmh.net/spotify/abc123',
      );
    });

    test('builds AMLL URLs from QQ / NetEase track IDs', () {
      const qq = PlatformTrackId.qq('000akynZ2Rbro5');
      const ncm = PlatformTrackId.netease('536622304');
      expect(
        AmllTtmlLyricsSource.buildPlatformUri(qq).toString(),
        'https://amll-ttml-db.stevexmh.net/qq/000akynZ2Rbro5',
      );
      expect(
        AmllTtmlLyricsSource.buildPlatformUri(ncm).toString(),
        'https://amll-ttml-db.stevexmh.net/ncm/536622304',
      );
      expect(
        AmllTtmlLyricsSource.buildPlatformUri(
          ncm,
          mirrorUrl: AmllTtmlLyricsSource.githubBaseUrl,
        ).toString(),
        'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main/ncm-lyrics/536622304.ttml',
      );
      expect(
        AmllTtmlLyricsSource.buildPlatformUri(
          qq,
          mirrorUrl: 'https://mirror.example.com/db/',
        ).toString(),
        'https://mirror.example.com/db/qq-lyrics/000akynZ2Rbro5.ttml',
      );
      // A custom {trackId} template only describes Spotify IDs.
      expect(
        AmllTtmlLyricsSource.buildPlatformUri(
          qq,
          mirrorUrl: 'https://mirror.example.com/custom/{trackId}.ttml',
        ),
        isNull,
      );
      expect(
        AmllTtmlLyricsSource.buildPlatformUri(const PlatformTrackId.qq('../x')),
        isNull,
      );
    });

    test(
      'rejects unsafe or empty track IDs without making HTTP requests',
      () async {
        var calls = 0;
        final source = AmllTtmlLyricsSource(
          MockClient((_) async {
            calls++;
            return http.Response(_sampleTtml, 200);
          }),
        );
        for (final bad in [
          '',
          '  ',
          '../secret',
          'a/b',
          r'a\b',
          'id with space',
        ]) {
          final res = await source.findLyrics(
            LyricsQuery(trackId: bad, title: 'Song'),
          );
          expect(res.lyrics, isNull);
          expect(res.networkError, isFalse);
        }
        expect(calls, 0);
      },
    );
  });

  group('AmllTtmlLyricsSource fetch, parsing & caching', () {
    test(
      'fetches TTML, parses rich fields, caches to disk, and supports forget',
      () async {
        final requested = <Uri>[];
        final source = AmllTtmlLyricsSource(
          MockClient((req) async {
            requested.add(req.url);
            return http.Response(
              _sampleTtml,
              200,
              headers: {'content-type': 'application/xml; charset=utf-8'},
            );
          }),
          cache: cache,
        );

        final first = await source.findLyrics(_query);
        expect(first.networkError, isFalse);
        final lyrics = first.lyrics!;
        expect(lyrics.provider, LyricsProvider.amllTtml);
        expect(lyrics.translationProvider, LyricsProvider.amllTtml);
        expect(lyrics.isSynced, isTrue);
        expect(lyrics.isSyllableSynced, isTrue);
        expect(lyrics.language, 'ja');
        expect(lyrics.songwriters, ['Kenshi Yonezu']);
        expect(lyrics.lines, hasLength(2));

        final l0 = lyrics.lines[0];
        expect(l0.startTimeMs, 1500);
        expect(l0.endTimeMs, 4200);
        expect(l0.words, '夢ならば');
        expect(l0.translation, '如果这一切都是梦境');
        expect(l0.pronunciation, 'yu me na ra ba');
        expect(l0.wordTimings, hasLength(2));
        expect(l0.backgroundText, 'ooh');
        expect(l0.backgroundWords.single.text, 'ooh');
        expect(l0.backgroundTranslation, '哦');
        expect(l0.agentId, 'v1');
        expect(l0.alignment, LyricAlignment.start);

        final l1 = lyrics.lines[1];
        expect(l1.words, 'Hello world');
        expect(l1.wordTimings.map((w) => w.text), ['Hello', ' ', 'world']);
        expect(l1.wordTimings[1].isWhitespace, isTrue);
        expect(l1.alignment, LyricAlignment.end);
        expect(requested, hasLength(1));
        expect(await cache.count(), 1);

        // Second lookup hits disk cache with zero HTTP calls.
        final second = await source.findLyrics(_query);
        expect(second.lyrics?.isSyllableSynced, isTrue);
        expect(requested, hasLength(1));

        // forget() removes disk entry so next lookup refetches.
        await source.forget(_query);
        expect(await cache.count(), 0);
        await source.findLyrics(_query);
        expect(requested, hasLength(2));
      },
    );

    test(
      'default mirror failure falls back to GitHub; custom mirrors do not',
      () async {
        final urls = <String>[];
        var mirror = '';
        final source = AmllTtmlLyricsSource(
          MockClient((req) async {
            urls.add(req.url.toString());
            return req.url.host == 'raw.githubusercontent.com'
                ? http.Response.bytes(utf8.encode(_sampleTtml), 200)
                : http.Response('Package size exceeded', 403);
          }),
          mirrorUrl: () => mirror,
        );

        final hit = await source.findLyrics(_query);
        expect(hit.lyrics?.isSyllableSynced, isTrue);
        expect(urls, [
          'https://amll-ttml-db.stevexmh.net/spotify/${_query.trackId}',
          'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main/spotify-lyrics/${_query.trackId}.ttml',
        ]);

        urls.clear();
        mirror = 'https://mirror.example.com/db';
        final miss = await source.findLyrics(
          const LyricsQuery(trackId: 'otherTrack', title: 'Other'),
        );
        expect(miss.networkError, isTrue);
        expect(urls, hasLength(1));
      },
    );

    test(
      'platform-ID lookups fall back to GitHub, cache under the Spotify track and negative-cache 404s',
      () async {
        final urls = <String>[];
        var mirrorDown = true;
        final source = AmllTtmlLyricsSource(
          MockClient((req) async {
            urls.add(req.url.toString());
            if (req.url.path.endsWith('/missing') ||
                req.url.path.endsWith('/missing.ttml')) {
              return http.Response('', 404);
            }
            if (req.url.host == 'amll-ttml-db.stevexmh.net' && mirrorDown) {
              return http.Response('', 503);
            }
            return http.Response.bytes(utf8.encode(_sampleTtml), 200);
          }),
          cache: cache,
        );

        final hit = await source.findByPlatformId(
          _query,
          const PlatformTrackId.qq('000akynZ2Rbro5'),
        );
        expect(hit.lyrics?.isSyllableSynced, isTrue);
        expect(urls, [
          'https://amll-ttml-db.stevexmh.net/qq/000akynZ2Rbro5',
          'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main/qq-lyrics/000akynZ2Rbro5.ttml',
        ]);

        // Stored under the Spotify track, so the next plain lookup is offline.
        urls.clear();
        final cached = await source.findLyrics(_query);
        expect(cached.lyrics?.isSyllableSynced, isTrue);
        expect(urls, isEmpty);

        mirrorDown = false;
        const other = LyricsQuery(trackId: 'otherTrack', title: 'Other');
        const missing = PlatformTrackId.netease('missing');
        expect((await source.findByPlatformId(other, missing)).lyrics, isNull);
        expect((await source.findByPlatformId(other, missing)).lyrics, isNull);
        expect(urls, ['https://amll-ttml-db.stevexmh.net/ncm/missing']);
      },
    );

    test(
      'negative-caches 404 misses per mirror base and allows mirror switch',
      () async {
        final urls = <String>[];
        var mirror = '';
        var status = 404;
        final source = AmllTtmlLyricsSource(
          MockClient((req) async {
            urls.add(req.url.toString());
            return status == 200
                ? http.Response.bytes(utf8.encode(_sampleTtml), 200)
                : http.Response('Not Found', status);
          }),
          mirrorUrl: () => mirror,
        );

        final miss1 = await source.findLyrics(_query);
        expect(miss1.lyrics, isNull);
        expect(miss1.networkError, isFalse);
        expect(urls, hasLength(1));

        // Repeat lookup hits session negative cache.
        final miss2 = await source.findLyrics(_query);
        expect(miss2.lyrics, isNull);
        expect(miss2.networkError, isFalse);
        expect(urls, hasLength(1));

        // Switching mirror URL re-queries against the new mirror.
        mirror = 'https://raw.githubusercontent.com/amll-dev/amll-ttml-db/main';
        status = 200;
        final hit = await source.findLyrics(_query);
        expect(hit.lyrics?.isSyllableSynced, isTrue);
        expect(urls, hasLength(2));
        expect(urls.last, startsWith('https://raw.githubusercontent.com/'));

        // clearNegativeCache allows default source to be queried again.
        mirror = '';
        source.clearNegativeCache();
        await source.findLyrics(_query);
        expect(urls, hasLength(3));
      },
    );

    test(
      'does not cache network errors, timeouts, 429 cooldowns, or >2 MiB payloads',
      () async {
        var now = DateTime.utc(2026, 11, 28);
        var mode = '500';
        var calls = 0;
        final source = AmllTtmlLyricsSource(
          MockClient.streaming((req, _) async {
            calls++;
            if (mode == '500') {
              return http.StreamedResponse(const Stream.empty(), 500);
            }
            if (mode == '429') {
              return http.StreamedResponse(
                const Stream.empty(),
                429,
                headers: {'retry-after': '30'},
              );
            }
            if (mode == 'oversized') {
              return http.StreamedResponse(
                Stream.value(
                  List<int>.filled(
                    AmllTtmlLyricsSource.maxResponseBytes + 1,
                    65,
                  ),
                ),
                200,
              );
            }
            if (mode == 'timeout') {
              await (req as http.AbortableRequest).abortTrigger;
              throw http.RequestAbortedException(req.url);
            }
            return http.StreamedResponse(
              Stream.value(utf8.encode(_sampleTtml)),
              200,
            );
          }),
          cache: cache,
          requestTimeout: const Duration(milliseconds: 20),
          now: () => now,
        );

        // 500 -> networkError, not cached
        expect((await source.findLyrics(_query)).networkError, isTrue);
        expect(await cache.count(), 0);

        // Oversized > 2 MiB -> networkError, not cached
        mode = 'oversized';
        expect((await source.findLyrics(_query)).networkError, isTrue);
        expect(await cache.count(), 0);

        // Timeout -> networkError, aborts request
        mode = 'timeout';
        expect((await source.findLyrics(_query)).networkError, isTrue);

        // 429 -> enters cooldown, suppresses subsequent call until cooldown expires
        mode = '429';
        expect((await source.findLyrics(_query)).networkError, isTrue);
        final callsBeforeCooldown = calls;
        expect((await source.findLyrics(_query)).networkError, isTrue);
        expect(calls, callsBeforeCooldown);

        // After cooldown expires and server recovers, fetch succeeds!
        now = now.add(const Duration(seconds: 31));
        mode = '200';
        final ok = await source.findLyrics(_query);
        expect(ok.networkError, isFalse);
        expect(ok.lyrics?.isSyllableSynced, isTrue);
        expect(await cache.count(), 1);
      },
    );

    test(
      'clearing cache during in-flight fetch blocks stale disk write',
      () async {
        final started = Completer<void>();
        final release = Completer<void>();
        final source = AmllTtmlLyricsSource(
          MockClient((_) async {
            started.complete();
            await release.future;
            return http.Response.bytes(utf8.encode(_sampleTtml), 200);
          }),
          cache: cache,
        );

        final pending = source.findLyrics(_query);
        await started.future;
        await cache.clear();
        release.complete();
        expect((await pending).lyrics?.isSyllableSynced, isTrue);
        expect(await cache.count(), 0);
      },
    );

    test('rejects DTD/XXE or corrupt XML cleanly without caching', () async {
      const xxe = '''
<!DOCTYPE foo [ <!ENTITY xxe SYSTEM "file:///etc/passwd"> ]>
<tt><body><div><p begin="1s" end="2s">&xxe;</p></div></body></tt>
''';
      final source = AmllTtmlLyricsSource(
        MockClient((_) async => http.Response(xxe, 200)),
        cache: cache,
      );
      final res = await source.findLyrics(_query);
      expect(res.lyrics, isNull);
      expect(res.networkError, isFalse);
      expect(await cache.count(), 0);
    });
  });
}
