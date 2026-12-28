import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../src/rust/api/network.dart' as rust_net;
import '../../src/rust/api/protocol.dart' as rust;
import '../network/http2_client.dart';
import '../network/rust_route.dart';

/// Multi-connection segmented download: splits the file into [segmentBytes]
/// segments, fetches them with up to [connections] parallel HTTP Range
/// requests, and writes each at its offset in the same file.
///
/// Rules:
/// - The first segment is requested on its own (`Range: bytes=0-…`), which
///   also yields the total length from `Content-Range`; when the server
///   doesn't support Range (replies 200), falls back to a sequential
///   single-connection download;
/// - Segments are handed to idle connections in offset order, so the
///   "contiguous bytes available from the start" grow as fast as possible
///   (HLS fetches segments in order);
/// - [onContiguous] reports how many bytes from 0 are contiguously on disk,
///   with the same meaning as a sequential single-connection download;
/// - When a segment fails, it's retried on the next CDN address; if it still
///   fails after [maxAttemptsPerSegment] attempts in total, the whole
///   download fails.
///
/// When not going through a gateway, Rust (flutify_core
/// `downloads::download_to_file`) does the same download and file writing
/// (direct or through a proxy), sharing one connection across segments when
/// the CDN supports HTTP/2; when Rust fails to connect (not a single byte
/// received), it falls back to the Dart implementation below.
class SegmentedDownload {
  final http.Client client;
  final List<String> urls;
  final File dest;
  final Map<String, String> headers;
  final int segmentBytes;
  final int connections;
  final int maxAttemptsPerSegment;

  /// Contiguous available bytes changed (may be called on every chunk
  /// written).
  final void Function(int contiguousBytes, int totalBytes) onContiguous;

  SegmentedDownload({
    required this.client,
    required this.urls,
    required this.dest,
    required this.onContiguous,
    this.headers = const {},
    this.segmentBytes = 512 * 1024,
    this.connections = 4,
    this.maxAttemptsPerSegment = 3,
  }) : assert(urls.isNotEmpty);

  late RandomAccessFile _raf;

  /// Serializes file writes: RandomAccessFile doesn't allow concurrent
  /// operations.
  Future<void> _writeChain = Future.value();

  /// Bytes written sequentially in each segment (growing contiguously from
  /// the segment start).
  late List<int> _segmentGot;
  late List<int> _segmentLen;
  int _total = 0;
  int _urlCursor = 0;

  /// Downloads the whole file; returns the total byte count when done.
  Future<int> run() async {
    if (RustCore.ready) {
      final route = await _sharedRoute();
      if (route != null) {
        final total = await _runRust(route);
        if (total != null) return total;
      }
    }
    return _runDart();
  }

  /// Returns the route when all CDN addresses use the same one (same proxy,
  /// all direct or all through the gateway), with the addresses being the
  /// actual rewritten ones; null when some address can't be handed to Rust or
  /// the routes differ.
  Future<({String proxy, List<String> urls, Map<String, String> headers})?>
  _sharedRoute() async {
    RustRoute? first;
    final targets = <String>[];
    for (final url in urls) {
      final route = await rustRouteFor(Uri.parse(url));
      if (route == null) return null;
      if (first != null &&
          (route.proxy != first.proxy ||
              route.viaGateway != first.viaGateway)) {
        return null;
      }
      first ??= route;
      targets.add(route.url.toString());
    }
    if (first == null) return null;
    return (
      proxy: first.proxy,
      urls: targets,
      headers: first.mergeHeaders(headers),
    );
  }

  /// Rust download; returns null when connecting fails (no data written yet),
  /// leaving the retry to the Dart implementation.
  Future<int?> _runRust(
    ({String proxy, List<String> urls, Map<String, String> headers}) route,
  ) async {
    var wrote = false;
    await for (final e in rust_net.audioDownloadToFile(
      proxy: route.proxy,
      urls: route.urls,
      headers: [
        for (final h in route.headers.entries)
          rust.HttpHeaderEntry(name: h.key, value: h.value),
      ],
      path: dest.path,
      segmentBytes: segmentBytes,
      connections: connections,
      maxAttemptsPerSegment: maxAttemptsPerSegment,
    )) {
      switch (e.kind) {
        case 0: // Metadata
          _total = e.total;
          Http2Client.logProtocol(Uri.parse(route.urls.first).host, e.message);
        case 2: // Contiguous available bytes
          wrote = true;
          _total = e.total;
          onContiguous(e.bytes, e.total);
        case 3: // Done
          return _total = e.total;
        case 4: // Failed
          if (!wrote && e.message.startsWith('connect:')) {
            debugPrint('[download] Rust 建连失败，改用 Dart：${e.message}');
            return null;
          }
          throw HttpException(e.message.replaceFirst(RegExp('^[a-z]+:'), ''));
      }
    }
    throw const HttpException('下载意外中断');
  }

  Future<int> _runDart() async {
    await dest.parent.create(recursive: true);
    _raf = await dest.open(mode: FileMode.write);
    try {
      final first = await _openRange(0, segmentBytes - 1);
      if (first.statusCode == 200) {
        // No Range support: the whole file is written sequentially from this
        // one response
        _total = first.contentLength ?? 0;
        _segmentLen = [_total];
        _segmentGot = [0];
        await _consume(first, 0);
        return _total = _segmentGot[0];
      }
      _total = _totalFromContentRange(first.headers['content-range']) ?? 0;
      if (_total <= 0) throw const HttpException('CDN 未返回 Content-Range 总长');

      final count = (_total + segmentBytes - 1) ~/ segmentBytes;
      _segmentLen = [
        for (var i = 0; i < count; i++)
          math.min(segmentBytes, _total - i * segmentBytes),
      ];
      _segmentGot = List.filled(count, 0);

      var next = 1;
      Future<void> worker() async {
        while (next < count) {
          final i = next++;
          await _fetchSegment(i);
        }
      }

      // The first segment runs alongside the other connections
      await Future.wait([
        _consume(first, 0).catchError((Object _) => _fetchSegment(0)),
        for (var c = 0; c < math.max(1, connections - 1); c++) worker(),
      ]);
      await _writeChain;
      return _total;
    } finally {
      await _writeChain.catchError((Object _) {});
      await _raf.close();
    }
  }

  /// Fetches segment [i]; on failure resumes from the position already
  /// received and rotates the CDN.
  Future<void> _fetchSegment(int i) async {
    Object? lastError;
    for (var attempt = 0; attempt < maxAttemptsPerSegment; attempt++) {
      final start = i * segmentBytes + _segmentGot[i];
      final end = i * segmentBytes + _segmentLen[i] - 1;
      if (start > end) return;
      try {
        final res = await _openRange(start, end);
        if (res.statusCode != 206) {
          await res.stream.drain<void>();
          throw HttpException('分段请求 HTTP ${res.statusCode}');
        }
        await _consume(res, i);
        if (_segmentGot[i] >= _segmentLen[i]) return;
        lastError = const HttpException('分段响应提前结束');
      } catch (e) {
        lastError = e;
      }
    }
    throw lastError ?? StateError('分段 $i 下载失败');
  }

  /// Writes the response body sequentially at segment [i]'s current position.
  Future<void> _consume(http.StreamedResponse res, int i) async {
    await for (final chunk in res.stream) {
      final offset = i * segmentBytes + _segmentGot[i];
      _segmentGot[i] += chunk.length;
      _writeChain = _writeChain.then((_) async {
        await _raf.setPosition(offset);
        await _raf.writeFrom(chunk);
      });
      await _writeChain;
      onContiguous(_contiguous(), _total);
    }
  }

  /// Bytes written contiguously from 0: the complete segments before it plus
  /// what's written of the first unfinished segment.
  int _contiguous() {
    var sum = 0;
    for (var i = 0; i < _segmentGot.length; i++) {
      sum += _segmentGot[i];
      if (_segmentGot[i] < _segmentLen[i]) break;
    }
    return sum;
  }

  Future<http.StreamedResponse> _openRange(int start, int end) {
    final url = urls[_urlCursor++ % urls.length];
    final req = http.Request('GET', Uri.parse(url))
      ..headers.addAll(headers)
      ..headers['Range'] = 'bytes=$start-$end';
    return client.send(req);
  }

  static int? _totalFromContentRange(String? range) {
    final slash = range?.lastIndexOf('/') ?? -1;
    if (range == null || slash < 0) return null;
    return int.tryParse(range.substring(slash + 1).trim());
  }
}
