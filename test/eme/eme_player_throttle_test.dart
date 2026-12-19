import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/eme/license_client.dart';
import 'package:flutter_test/flutter_test.dart';

/// When Spotify keeps rate-limiting license requests (429), the error says
/// so (the player then waits and reloads on its own), and after a few in a
/// row the page is rebuilt before the next play, like an app restart would.
void main() {
  late Directory tmp;
  late File m4a;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('eme_throttle_test');
    m4a = File('${tmp.path}/a.m4a')..writeAsBytesSync([0]);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<Uint8List> throttled(Uint8List _) async {
    throw LicenseHttpException(429, isCertificate: false);
  }

  /// Starts a new generation (no WebView needed) and posts one license
  /// request to the proxy; returns the status the page would see.
  Future<int> requestLicense(EmePlayer p) async {
    final served = await p.serveHlsForNative(
      m4a: m4a,
      m3u8: '#EXTM3U',
      licensePoster: throttled,
      certFetcher: () async => Uint8List(0),
    );
    final c = HttpClient();
    try {
      final req = await c.postUrl(Uri.parse(served.licenseUrl));
      req.add([1, 2, 3]);
      final res = await req.close();
      await res.drain<void>();
      return res.statusCode;
    } finally {
      c.close(force: true);
    }
  }

  test('限流的错误带 licenseThrottled；连续几次后下次播放前重建页面', () async {
    final p = EmePlayer();
    addTearDown(p.dispose);
    for (var i = 1; i <= EmePlayer.throttledRebuildAfter; i++) {
      expect(await requestLicense(p), 429);
      expect(p.lastError?.licenseThrottled, isTrue);
      expect(p.rebuildsAfterThrottle, i == EmePlayer.throttledRebuildAfter);
    }
  });

  test('中途放出过声音：连续次数重新算', () async {
    final p = EmePlayer();
    addTearDown(p.dispose);
    for (var i = 1; i < EmePlayer.throttledRebuildAfter; i++) {
      expect(await requestLicense(p), 429);
    }
    final playing = {'type': 'playing', 'gen': p.playGeneration};
    p.handleJsEvent([jsonEncode(playing)]);
    expect(await requestLicense(p), 429);
    expect(p.rebuildsAfterThrottle, isFalse);
  });
}
