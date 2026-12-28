import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/services/eme/eme_loopback_server.dart';
import 'package:flutify_app/services/eme/streaming_download.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  late EmeLoopbackServer server;
  late HttpClient client;

  late int generation;
  File? file;
  String? playlist;

  setUp(() async {
    generation = 7;
    file = null;
    playlist = null;
    final upstream = http.Client();
    addTearDown(upstream.close);
    client = HttpClient()..findProxy = (_) => 'DIRECT';
    addTearDown(() => client.close(force: true));
    server = EmeLoopbackServer(
      httpClient: upstream,
      isDisposed: () => false,
      playGen: () => generation,
      iosPlayback: true,
      emePageHtml: () => '<html>ready</html>',
      hlsJsSource: () => null,
      localM3u8: () =>
          playlist ?? '#EXTM3U\n${server.origin}/audio/current.m4a',
      audioFile: () => file,
      licensePoster: () => null,
      certFetcher: () => null,
      fairPlayMode: () => false,
      onRelayError: (_, _, _) => fail('Unexpected relay error'),
    );
    addTearDown(server.close);
    await server.ensureStarted();
  });

  Future<(int, String)> get(String path, {String? origin, String? host}) async {
    final request = await client.getUrl(Uri.parse('${server.origin}$path'));
    if (origin != null) request.headers.set('Origin', origin);
    if (host != null) request.headers.set('Host', host);
    final response = await request.close();
    return (response.statusCode, await utf8.decoder.bind(response).join());
  }

  test('both loopback URLs serve the page and current playlist', () async {
    final first = Uri.parse(server.origin);
    expect(await get('/eme'), (HttpStatus.ok, '<html>ready</html>'));
    await server.rebind();
    final second = Uri.parse(server.origin);
    expect({first.host, second.host}, {'localhost', '127.0.0.1'});
    expect(await get('/eme'), (HttpStatus.ok, '<html>ready</html>'));
    expect(await get('/audio.m3u8', origin: server.origin), (
      HttpStatus.ok,
      '#EXTM3U\n${server.origin}/audio/current.m4a',
    ));
    await server.ensureStarted();
    expect(server.origin, second.toString());
  });

  test('rebinding does not admit foreign hosts or origins', () async {
    await server.rebind();
    final wrongHost = await get('/eme', host: 'other.invalid');
    final wrongOrigin = await get('/eme', origin: 'https://other.invalid');
    final wrongPort = await get('/eme', origin: 'http://localhost:1');
    expect(wrongHost.$1, HttpStatus.forbidden);
    expect(wrongOrigin.$1, HttpStatus.forbidden);
    expect(wrongPort.$1, HttpStatus.forbidden);
  });

  test('a live listener is left alone', () async {
    final before = server.port;
    expect(await server.responds(), isTrue);
    await server.revive();
    expect(server.port, before);
  });

  test('a dead listener comes back on the same port', () async {
    final before = server.origin;
    await server.listener!.close(force: true);
    expect(await server.responds(), isFalse);
    await server.revive();
    expect(server.origin, before);
    expect(await get('/eme'), (HttpStatus.ok, '<html>ready</html>'));
  });

  test('same-port revival preserves the current playlist request', () async {
    const error = 'native-hls 4:unsupported';
    await get('/audio.m3u8?gen=7');
    await server.listener!.close(force: true);
    await server.revive();
    expect(server.failedBeforePlaylist(error), isFalse);
    generation++;
    expect(server.failedBeforePlaylist(error), isTrue);
  });

  test('only failures before the current playlist trigger a restart', () async {
    const error = 'native-hls 4:unsupported';
    expect(server.failedBeforePlaylist('network'), isFalse);
    expect(server.failedBeforePlaylist(error), isTrue);
    await get('/audio.m3u8?gen=7');
    expect(server.failedBeforePlaylist(error), isFalse);
    generation++;
    await get('/audio.m3u8?gen=7');
    expect(server.failedBeforePlaylist(error), isTrue);
    const rejected = 'audio.play() 失败: NotSupportedError';
    expect(server.failedBeforePlaylist(rejected), isTrue);
    await server.rebind();
    await get('/audio.m3u8?gen=8');
    expect(server.failedBeforePlaylist(rejected), isFalse);
  });

  test('closing clears the completed startup future', () async {
    await server.close();
    expect(server.port, isNull);
    await Future.wait([server.ensureStarted(), server.ensureStarted()]);
    expect(await get('/eme'), (HttpStatus.ok, '<html>ready</html>'));
  });
  group('iOS fragment serving', () {
    setUp(() async {
      final dir = await Directory.systemTemp.createTemp('flutify-hls');
      addTearDown(() => dir.delete(recursive: true));
      file = File('${dir.path}/audio.m4a')..writeAsStringSync('initABCDEF');
      final audio = '${server.origin}/audio/current.m4a';
      playlist =
          '''#EXTM3U
#EXT-X-MAP:URI="$audio",BYTERANGE="4@0"
#EXTINF:2,
#EXT-X-BYTERANGE:3@4
$audio
#EXTINF:2,
#EXT-X-BYTERANGE:3
$audio
#EXT-X-ENDLIST''';
    });

    test('distinct URLs return exact bytes and become stale on skip', () async {
      final (_, text) = await get('/audio.m3u8?gen=7');
      expect(text, isNot(contains('BYTERANGE')));
      expect(text, contains('${server.origin}/audio/7/1.m4s'));
      expect(await get('/audio/7/init-0.mp4'), (200, 'init'));
      expect(await get('/audio/7/1.m4s'), (200, 'ABC'));
      expect(await get('/audio/7/2.m4s'), (200, 'DEF'));
      generation++;
      expect((await get('/audio/7/2.m4s')).$1, HttpStatus.gone);
      expect((await get('/audio.m3u8?gen=7')).$1, HttpStatus.gone);
    });

    test('range requests stay inside the selected fragment', () async {
      await get('/audio.m3u8');
      final url = Uri.parse('${server.origin}/audio/7/1.m4s');
      final request = await client.getUrl(url);
      request.headers.set('Range', 'bytes=1-42');
      final response = await request.close();
      expect(response.statusCode, 206);
      expect(response.headers.value('content-range'), 'bytes 1-2/3');
      expect(response.headers.value('accept-ranges'), 'bytes');
      expect(await utf8.decoder.bind(response).join(), 'BC');
      final head = await (await client.headUrl(url)).close();
      expect(head.contentLength, 3);
      expect(await head.isEmpty, isTrue);
    });

    test('start playback without waiting for the entire file', () async {
      final dl = StreamingDownloads.begin(file!.path);
      addTearDown(() => StreamingDownloads.end(file!.path));
      dl.expectedTotal = 10;
      dl.report(7);
      await get('/audio.m3u8');
      expect(await get('/audio/7/1.m4s').timeout(const Duration(seconds: 2)), (
        200,
        'ABC',
      ));
      dl.report(10);
      expect(await get('/audio/7/2.m4s'), (200, 'DEF'));
    });

    test('unknown layouts are left intact', () async {
      playlist = playlist!.replaceFirst('3@4', 'unknown');
      expect(await get('/audio.m3u8'), (200, playlist!));
    });
  });

  test('only the current iOS cover is served on the local origin', () async {
    final dir = await Directory.systemTemp.createTemp('flutify-covers');
    addTearDown(() => dir.delete(recursive: true));
    final bytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    );
    final cover = File('${dir.path}/cached-file')..writeAsBytesSync(bytes);
    server.setArtwork(2, cover.path);
    final path = server.artworkPath!;
    expect(path, '/artwork/2');
    expect((await get(path, origin: 'https://other.invalid')).$1, 403);
    final request = await client.getUrl(Uri.parse('${server.origin}$path'));
    final response = await request.close();
    expect(response.statusCode, 200);
    expect(response.headers.contentType?.mimeType, 'image/png');
    expect(response.headers.value('cache-control'), 'no-store');
    expect(await response.expand((chunk) => chunk).toList(), bytes);
    server.setArtwork(3, cover.path);
    expect((await get(path)).$1, 404);
    server.setArtwork(4, null);
    expect((await get('/artwork/3')).$1, 404);
  });
}
