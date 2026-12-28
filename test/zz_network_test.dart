import 'dart:async';
import 'dart:io';

import 'package:flutify_app/core/rust_core.dart';
import 'package:flutify_app/services/network/http2_client.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart' show ExternalLibrary;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

void main() {
  test('real network', () async {
    HttpOverrides.global = null;
    await RustCore.initialize(exitOnFailure: false, externalLibrary: ExternalLibrary.open(Platform.environment['ZZ_LIB']!));
    expect(RustCore.ready, isTrue);
    final c = appHttpClient();
    final trace = (await c.get(Uri.parse('https://www.cloudflare.com/cdn-cgi/trace'))).body;
    print('ZZNET trace ${trace.split('\n').where((l) => l.startsWith('http=')).join()}');
    expect(trace, contains('http=http/2'));
    final fresh = appHttpClient(freshConnection: true);
    print('ZZNET fresh ${(await fresh.get(Uri.parse('https://www.cloudflare.com/cdn-cgi/trace'))).body.contains('http=http/2')}');
    // redirect + big file + pause
    final r = await c.send(http.Request('GET', Uri.parse('https://github.com/is-hp-is-mad/Flutify/releases/download/v0.19.552-selftest/SHA256SUMS.txt')));
    print('ZZNET github ${r.statusCode} ${r.contentLength}');
    await r.stream.listen(null).cancel();
    final big = await c.send(http.Request('GET', Uri.parse('https://speed.cloudflare.com/__down?bytes=20000000')));
    var n = 0; var paused = false;
    final done = Completer<void>();
    late StreamSubscription<List<int>> sub;
    sub = big.stream.listen((b) {
      n += b.length;
      if (!paused && n > 1000000) {
        paused = true; sub.pause(); final at = n;
        Future.delayed(const Duration(seconds: 2), () { print('ZZNET paused at $at, after 2 s $n'); expect(n - at, lessThan(1)); sub.resume(); });
      }
    }, onDone: done.complete, onError: done.completeError);
    await done.future;
    print('ZZNET big ${big.statusCode} $n');
    Http2Client.resetConnections();
    for (final u in [
      'https://i.scdn.co/image/ab67616d0000b273e8b066f70c206551210d902b', 'https://p.scdn.co/', 'https://audio-fa.scdn.co/', 'https://audio-ak.spotifycdn.com/', 'https://audio4-gm-fb.spotifycdn.com/', 'https://canvaz.scdn.co/', 'https://spclient.wg.spotify.com/', 'https://gae2-spclient.spotify.com/', 'https://api.spotify.com/', 'https://api-partner.spotify.com/', 'https://clienttoken.spotify.com/', 'https://apresolve.spotify.com/', 'https://accounts.spotify.com/', 'https://open.spotify.com/', 'https://lrclib.net/', 'https://u.y.qq.com/', 'https://music.163.com/', 'https://interface3.music.163.com/', 'https://api.github.com/', 'https://github.com/', 'https://objects.githubusercontent.com/', 'https://release-assets.githubusercontent.com/', 'https://raw.githubusercontent.com/', 'https://amll-ttml-db.stevexmh.net/', 'https://www.googleapis.com/', 'https://music.apple.com/', 'https://amp-api.music.apple.com/', 'https://is1-ssl.mzstatic.com/', 'https://mvod.itunes.apple.com/', 'https://1.1.1.1/cdn-cgi/trace', 'https://cloudflare.com/',
    ]) {
      try { final x = await c.send(http.Request('GET', Uri.parse(u))..followRedirects = false).timeout(const Duration(seconds: 12)); await x.stream.listen(null).cancel(); } catch (e) { print('ZZNET $u $e'); }
    }
  }, timeout: const Timeout(Duration(minutes: 4)));
}
