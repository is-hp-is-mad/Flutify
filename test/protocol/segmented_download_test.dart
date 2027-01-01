import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/services/eme/segmented_download.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;

/// Fake CDN: returns slices of [body] by Range; when [supportRange] is false
/// it always returns 200 with the whole body.
/// For start offsets in [failOnce], the first request sends only half the
/// data and then disconnects.
/// For those in [stallOnce] it sends half and then stays silent. While
/// [offline] is above zero, each request but the first fails and lowers it.
/// [status] answers every request but the first.
class _FakeCdn extends http.BaseClient {
  final Uint8List body;
  final bool supportRange;
  final Set<int> failOnce;
  final Set<int> stallOnce;
  int offline;
  final int? status;
  int requests = 0;

  _FakeCdn(
    this.body, {
    this.supportRange = true,
    Set<int>? failOnce,
    Set<int>? stallOnce,
    this.offline = 0,
    this.status,
  }) : failOnce = failOnce ?? {},
       stallOnce = stallOnce ?? {};

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requests++;
    if (requests > 1 && offline > 0) {
      offline--;
      throw const SocketException('Network is unreachable');
    }
    if (requests > 1 && status != null) {
      return http.StreamedResponse(const Stream.empty(), status!);
    }
    final range = request.headers['Range'];
    if (!supportRange || range == null) {
      return http.StreamedResponse(
        Stream.value(body),
        200,
        contentLength: body.length,
      );
    }
    final m = RegExp(r'bytes=(\d+)-(\d+)').firstMatch(range)!;
    final start = int.parse(m.group(1)!);
    final end = int.parse(m.group(2)!).clamp(0, body.length - 1);
    var slice = Uint8List.sublistView(body, start, end + 1);
    if (failOnce.remove(start)) {
      slice = Uint8List.sublistView(slice, 0, slice.length ~/ 2);
    }
    final silent = stallOnce.remove(start);
    if (silent) slice = Uint8List.sublistView(slice, 0, slice.length ~/ 2);
    // Split into small chunks to simulate network packetization
    final chunks = [
      for (var i = 0; i < slice.length; i += 1000)
        Uint8List.sublistView(slice, i, (i + 1000).clamp(0, slice.length)),
    ];
    return http.StreamedResponse(
      silent
          // Never closed: the connection just goes quiet
          ? _quietAfter(chunks)
          : Stream.fromIterable(chunks),
      206,
      headers: {'content-range': 'bytes $start-$end/${body.length}'},
    );
  }
}

Stream<List<int>> _quietAfter(List<List<int>> chunks) {
  final controller = StreamController<List<int>>();
  chunks.forEach(controller.add);
  return controller.stream;
}

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('segdl'));
  tearDown(() => tmp.deleteSync(recursive: true));

  Uint8List sample(int n) =>
      Uint8List.fromList(List.generate(n, (i) => (i * 31 + 7) & 0xff));

  Future<(Uint8List, List<int>)> download(
    _FakeCdn cdn, {
    int segment = 10000,
    Duration giveUp = const Duration(seconds: 10),
  }) async {
    final dest = File('${tmp.path}/out.m4a');
    final reports = <int>[];
    await SegmentedDownload(
      client: cdn,
      urls: const ['https://cdn-a/x', 'https://cdn-b/x'],
      dest: dest,
      segmentBytes: segment,
      stall: const Duration(milliseconds: 200),
      giveUp: giveUp,
      firstRetryDelay: const Duration(milliseconds: 5),
      onContiguous: (got, _) => reports.add(got),
    ).run();
    return (dest.readAsBytesSync(), reports);
  }

  test('多段并行下载后内容与原文件逐字节一致，连续字节单调不减', () async {
    final body = sample(95001);
    final cdn = _FakeCdn(body);
    final (out, reports) = await download(cdn);
    expect(out, body);
    expect(cdn.requests, 10);
    for (var i = 1; i < reports.length; i++) {
      expect(reports[i], greaterThanOrEqualTo(reports[i - 1]));
    }
    expect(reports.last, body.length);
  });

  test('服务器不支持 Range 时退化为单连接整份下载', () async {
    final body = sample(30000);
    final cdn = _FakeCdn(body, supportRange: false);
    final (out, reports) = await download(cdn);
    expect(out, body);
    expect(cdn.requests, 1);
    expect(reports.last, body.length);
  });

  test('某段中途断开时续传补齐', () async {
    final body = sample(50000);
    final cdn = _FakeCdn(body, failOnce: {20000});
    final (out, _) = await download(cdn);
    expect(out, body);
  });

  test('连接没断但不再来数据：换一条连接从断点接着下', () async {
    final body = sample(50000);
    final cdn = _FakeCdn(body, stallOnce: {0, 20000});
    final (out, _) = await download(cdn).timeout(const Duration(seconds: 5));
    expect(out, body);
  });

  test('网络断一小会儿不会让整首下载失败', () async {
    final body = sample(50000);
    // More failures in a row than maxAttemptsPerSegment allows
    final cdn = _FakeCdn(body, offline: 8);
    final (out, _) = await download(cdn);
    expect(out, body);
  });

  test('一直连不上，或者服务器明确拒绝，仍然会报错', () async {
    final body = sample(50000);
    await expectLater(
      download(
        _FakeCdn(body, offline: 1 << 30),
        giveUp: const Duration(milliseconds: 200),
      ),
      throwsA(isA<SocketException>()),
    );
    final refused = _FakeCdn(body, status: 403);
    await expectLater(download(refused), throwsA(isA<HttpException>()));
    expect(refused.requests, lessThan(20), reason: '被拒绝就不再等');
  });
}
