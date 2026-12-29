import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/eme/streaming_download.dart';
import 'package:flutter_test/flutter_test.dart';

/// The local server passes a segment on while it is still being downloaded:
/// the player starts with the first samples instead of waiting for all of it.
void main() {
  late Directory tmp;
  late EmePlayer player;
  late File audio;
  late StreamingDownload download;
  late Uri media;
  final client = HttpClient();

  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('eme_streaming_loopback_test');
    audio = File('${tmp.path}/a.m4a')..writeAsBytesSync(const []);
    player = EmePlayer();
    final urls = await player.serveHlsForNative(
      m4a: audio,
      m3u8: '#EXTM3U',
      licensePoster: (_) async => Uint8List(0),
      certFetcher: () async => Uint8List(0),
    );
    media = Uri.parse(urls.hlsUrl).replace(path: '/audio/current.m4a');
    download = StreamingDownloads.begin(audio.path);
  });

  tearDown(() async {
    StreamingDownloads.end(audio.path);
    await player.dispose();
    tmp.deleteSync(recursive: true);
  });
  tearDownAll(() => client.close(force: true));

  void arrive(int bytes) {
    final from = download.available;
    audio.writeAsBytesSync([
      for (var i = from; i < from + bytes; i++) i % 251,
    ], mode: FileMode.append);
    download
      ..expectedTotal = 1000
      ..report(from + bytes);
  }

  Future<HttpClientResponse> get(String range) async {
    final request = await client.getUrl(media);
    request.headers.set(HttpHeaders.rangeHeader, range);
    return request.close().timeout(const Duration(seconds: 5));
  }

  test('分段没下完就先把已有的送出去，后面的到了接着送', () async {
    arrive(100);
    final response = await get('bytes=10-499');
    expect(response.statusCode, HttpStatus.partialContent);
    expect(response.contentLength, 490);
    expect(
      response.headers.value(HttpHeaders.contentRangeHeader),
      'bytes 10-499/1000',
    );
    final got = <int>[];
    final first = Completer<void>();
    final ended = Completer<void>();
    response.listen((chunk) {
      got.addAll(chunk);
      if (!first.isCompleted) first.complete();
    }, onDone: ended.complete);
    await first.future.timeout(const Duration(seconds: 5));
    expect(got, hasLength(90), reason: '后面的还没下载，先送出已有的');

    arrive(900);
    download.finish();
    await ended.future.timeout(const Duration(seconds: 5));
    expect(got, [for (var i = 10; i < 500; i++) i % 251]);
  });

  test('下载中途失败：断开连接让播放器重试，不让它干等', () async {
    arrive(100);
    final response = await get('bytes=0-499');
    final failed = expectLater(
      response.drain<void>(),
      throwsA(isA<HttpException>()),
    );
    await Future<void>.delayed(const Duration(milliseconds: 50));
    download.finish(const HttpException('connection lost'));
    await failed.timeout(const Duration(seconds: 5));
    // Asked again, it says so right away
    expect(
      (await get('bytes=0-499')).statusCode,
      HttpStatus.serviceUnavailable,
    );
  });
}
