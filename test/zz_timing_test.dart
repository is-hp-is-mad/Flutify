import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/services/auth/playplay_desktop_auth_service.dart';
import 'package:flutify_app/services/auth/proto_codec.dart';
import 'package:flutify_app/services/eme/fairplay.dart';
import 'package:flutify_app/services/protocol/eme_track_audio_source.dart';
import 'package:flutify_app/services/protocol/playplay_track_audio_source.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _Auth extends Fake implements PlayPlayDesktopAuthService {}

const a = '0000000000000000000001', b = '0000000000000000000002';
String fid(String id) => (id == a ? '1' : '2') * 40;
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('timing', () async {
    debugUseFairPlayOverride = false;
    final root = await Directory.systemTemp.createTemp('zz');
    Future<void> ms(int n) => Future.delayed(Duration(milliseconds: n));
    http.StreamedResponse ok(List<int> x) =>
        http.StreamedResponse(Stream.value(x), 200, contentLength: x.length);
    final eme = EmeTrackAudioSource(
      cacheDirectory: root.path,
      accessToken: () async => 't',
      client: MockClient.streaming((r, _) async {
        final p = r.url.path;
        final id = p.contains(b) || p.contains(fid(b)) ? b : a;
        if (p.contains('track-playback')) {
          await ms(765);
          return ok(utf8.encode(jsonEncode({'media': {'spotify:track:$id': {'item': {'metadata': {'duration': 1}, 'manifest': {'file_ids_mp4': [{'file_id': fid(id), 'format': 10, 'bitrate': 128000}]}}}}})));
        }
        if (p.contains('sneaktables')) { await ms(398); return ok(utf8.encode('#EXTM3U\n')); }
        if (p.contains('storage-resolve')) { await ms(398); return ok((ProtoWriter()..string(2, 'https://cdn.test/${fid(id)}')).toBytes()); }
        await ms(580);
        Stream<List<int>> body() async* {
          const total = 3623873; var sent = 0; final w = Stopwatch()..start();
          while (sent < total) {
            final n = (total - sent).clamp(0, 16384);
            sent += n;
            final due = sent * 1000 ~/ 430000 - w.elapsedMilliseconds;
            if (due > 0) await ms(due);
            yield Uint8List(n);
          }
        }
        return http.StreamedResponse(body(), 200, contentLength: 3623873);
      }),
    );
    final s = PlayPlayTrackAudioSource(desktopAuth: _Auth(), fallback: eme, cacheDirectory: root.path, useDesktopApi: () => false);
    Future<void> time(String name, Future<Object?> Function() f) async {
      final w = Stopwatch()..start(); await f(); print('ZZTIMING $name ${w.elapsedMilliseconds} ms');
    }
    late dynamic audio;
    await time('new song', () async => audio = await s.open(a));
    await audio.downloadComplete;
    await s.prefetch(b);
    await ms(500);
    await time('prefetched next song', () => s.open(b));
    await time('cached song again', () => s.open(a));
    s.fallback.dispose();
    debugUseFairPlayOverride = null;
  }, timeout: const Timeout(Duration(minutes: 3)));
}
