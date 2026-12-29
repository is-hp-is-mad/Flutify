import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../auth/web_token_exception.dart';
import 'ios_hls_playlist.dart';
import 'license_client.dart';
import 'streaming_download.dart';

/// EME local loopback media and DRM proxy server:
/// - Hosts the `/eme` page, `/hls.js`, `/audio.m3u8` and
///   `/audio/current.m4a`, which supports Range and waiting on the stream;
/// - Proxies `/license`, `/cert` and the allowlisted `/provision`;
/// - Blocks DNS rebinding and cross-site relay requests by checking `Host`
///   and `Origin`.
class EmeLoopbackServer {
  static const Set<String> allowedProvisionHosts = {
    'www.googleapis.com',
    'www.googleapis.cn',
    'android.clients.google.com',
  };

  final http.Client _httpClient;
  final bool Function() _isDisposed;
  final int Function() _playGen;
  final String Function() _emePageHtml;
  final String? Function() _hlsJsSource;
  final String? Function() _localM3u8;
  final File? Function() _audioFile;
  final Future<Uint8List> Function(Uint8List request)? Function()
  _licensePoster;
  final Future<Uint8List> Function()? Function() _certFetcher;
  final bool Function() _fairPlayMode;
  final void Function(String name, Object error, bool webSignInSuggested)
  _onRelayError;

  final bool _iosPlayback;
  IosHlsPlaylist? _playlist;
  int? _requestedGeneration;

  bool failedBeforePlaylist(String message) =>
      _iosPlayback &&
      _requestedGeneration != _playGen() &&
      (message.startsWith('native-hls 4:') ||
          (message.startsWith('audio.play()') &&
              message.contains('NotSupportedError')));
  bool _useLocalhost = Platform.isIOS;
  ({String path, File file})? _artwork;

  String? get artworkPath => _artwork?.path;

  void setArtwork(int revision, String? filePath) {
    _artwork = filePath == null
        ? null
        : (path: '/artwork/$revision', file: File(filePath));
  }

  HttpServer? _server;
  Future<void>? _starting;

  EmeLoopbackServer({
    required this._httpClient,
    required this._isDisposed,
    required this._playGen,
    required this._emePageHtml,
    required this._hlsJsSource,
    required this._localM3u8,
    required this._audioFile,
    required this._licensePoster,
    required this._certFetcher,
    required this._fairPlayMode,
    required this._onRelayError,
    bool? iosPlayback,
  }) : _iosPlayback = iosPlayback ?? Platform.isIOS;

  int? get port => _server == null ? null : _port;
  int _port = 0;

  /// Lets tests take the socket away behind the service's back.
  @visibleForTesting
  HttpServer? get listener => _server;

  String get origin {
    final host = _useLocalhost ? 'localhost' : '127.0.0.1';
    return 'http://$host:$_port';
  }

  Future<void> ensureStarted() =>
      _starting ??= _start().catchError((Object error, StackTrace stack) {
        _starting = null;
        Error.throwWithStackTrace(error, stack);
      });

  /// Whether the listener still answers. iOS can take its socket away while
  /// the app is suspended, without reporting an error to Dart.
  Future<bool> responds() async {
    if (_server == null) return false;
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2)
      ..findProxy = (_) => 'DIRECT';
    try {
      final uri = Uri.parse('http://127.0.0.1:$_port/ping');
      final request = await client.getUrl(uri);
      final response = await request.close().timeout(
        const Duration(seconds: 2),
      );
      await response.drain<void>();
      return response.statusCode == HttpStatus.noContent;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Recreate a failed listener and try the other loopback spelling.
  /// The bind address and Host/Origin restrictions stay the same.
  Future<void> rebind() async {
    await close();
    _useLocalhost = !_useLocalhost;
    await ensureStarted();
  }

  /// Replace a listener that stopped answering, on the same port, so the
  /// loaded page and the playlist it is reading stay valid. If the port is
  /// taken the origin changes and the page has to be loaded again.
  Future<void> revive() async {
    final port = this.port;
    if (port == null || await responds()) return;
    final playlist = _playlist;
    final requestedGeneration = _requestedGeneration;
    await close();
    await (_starting = _start(port));
    if (this.port == port) {
      _playlist = playlist;
      _requestedGeneration = requestedGeneration;
    }
  }

  Future<void> close() async {
    _starting = null;
    _requestedGeneration = null;
    _playlist = null;
    final s = _server;
    _server = null;
    await s?.close(force: true);
  }

  Future<void> _start([int port = 0]) async {
    if (_isDisposed()) return;
    HttpServer server;
    try {
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    } on SocketException {
      if (port == 0) rethrow;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    }
    if (_isDisposed()) {
      await server.close(force: true);
      return;
    }
    _server = server;
    _port = server.port;
    server.listen((request) async {
      if (!isOwnRequest(request.headers, server.port)) {
        request.response.statusCode = HttpStatus.forbidden;
        await request.response.close();
        return;
      }
      final path = request.uri.path;
      try {
        if (path == '/eme') {
          request.response.headers.contentType = ContentType.html;
          request.response.write(_emePageHtml());
          await request.response.close();
        } else if (_iosPlayback && path == '/ping') {
          request.response.statusCode = HttpStatus.noContent;
          await request.response.close();
        } else if (_iosPlayback && path == _artwork?.path) {
          await _serveArtwork(request, _artwork!.file);
        } else if (path == '/hls.js') {
          request.response.headers.contentType = ContentType(
            'application',
            'javascript',
          );
          request.response.write(_hlsJsSource() ?? '');
          await request.response.close();
        } else if (path == '/audio.m3u8') {
          request.response.headers.contentType = ContentType(
            'application',
            'vnd.apple.mpegurl',
          );
          final text = _localM3u8() ?? '#EXTM3U';
          if (_iosPlayback) {
            final gen = _playGen();
            final requested = request.uri.queryParameters['gen'];
            if (requested != null && requested != '$gen') {
              request.response.statusCode = HttpStatus.gone;
              await request.response.close();
              return;
            }
            request.response.headers.set(
              HttpHeaders.cacheControlHeader,
              'no-store',
            );
            _requestedGeneration = gen;
            _playlist = IosHlsPlaylist.fromLocal(text, origin, gen);
            debugPrint('[ios-hls] fragments=${_playlist?.slices.length ?? 0}');
          }
          request.response.write(_playlist?.text ?? text);
          await request.response.close();
        } else if (path == '/audio/current.m4a') {
          await _serveAudio(request);
        } else if (_iosPlayback && path.startsWith('/audio/')) {
          final playlist = _playlist;
          final slice = playlist?.slices[path];
          if (slice == null || playlist?.generation != _playGen()) {
            request.response.statusCode = HttpStatus.gone;
            await request.response.close();
          } else {
            await _serveAudio(request, slice: slice);
          }
        } else if (path == '/license' && request.method == 'POST') {
          await _relayLicense(request);
        } else if (path == '/cert') {
          await _relayCert(request);
        } else if (path == '/provision' && request.method == 'POST') {
          await _relayProvision(request);
        } else {
          request.response.statusCode = 404;
          await request.response.close();
        }
      } catch (_) {
        try {
          request.response.statusCode = 500;
          await request.response.close();
        } catch (_) {}
      }
    });
  }

  static bool isOwnRequest(HttpHeaders headers, int port) {
    final host = headers.value(HttpHeaders.hostHeader)?.toLowerCase();
    if (host == null) return false;
    final hostOk =
        host == '127.0.0.1' ||
        host == 'localhost' ||
        host == '127.0.0.1:$port' ||
        host == 'localhost:$port';
    if (!hostOk) return false;
    final origin = headers.value('origin')?.toLowerCase();
    return origin == null ||
        origin == 'http://127.0.0.1:$port' ||
        origin == 'http://localhost:$port';
  }

  static bool isAllowedProvisionTarget(String raw) {
    final uri = Uri.tryParse(raw);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.isEmpty) {
      return false;
    }
    if (uri.userInfo.isNotEmpty || (uri.hasPort && uri.port != 443)) {
      return false;
    }
    return allowedProvisionHosts.contains(uri.host.toLowerCase());
  }

  static Future<Uint8List> consolidatedBody(HttpRequest request) async {
    final builder = BytesBuilder();
    await for (final chunk in request) {
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  // The request never supplies a file name. Only the current cache entry
  // is reachable, with the same loopback Host/Origin checks as the player.
  Future<void> _serveArtwork(HttpRequest request, File file) async {
    final response = request.response;
    final size = await file.length();
    if (size < 12 || size > 8 * 1024 * 1024) {
      response.statusCode = HttpStatus.unsupportedMediaType;
      await response.close();
      return;
    }
    final bytes = await file.readAsBytes();
    final type = switch (bytes) {
      [0xff, 0xd8, 0xff, ...] => 'jpeg',
      [0x89, 0x50, 0x4e, 0x47, ...] => 'png',
      [0x52, 0x49, 0x46, 0x46, _, _, _, _, 0x57, 0x45, 0x42, 0x50, ...] =>
        'webp',
      _ => null,
    };
    if (type == null || !identical(file, _artwork?.file)) {
      response.statusCode = HttpStatus.notFound;
    } else {
      response.headers.contentType = ContentType('image', type);
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
      response.contentLength = bytes.length;
      if (request.method != 'HEAD') response.add(bytes);
    }
    await response.close();
  }

  Future<void> _serveAudio(HttpRequest request, {HlsSlice? slice}) async {
    final file = _audioFile();
    if (file == null) {
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }
    final rangeHeader = request.headers.value(HttpHeaders.rangeHeader);
    final response = request.response;
    response.headers.contentType = ContentType('audio', 'mp4');
    response.headers.set(HttpHeaders.acceptRangesHeader, 'bytes');
    if (_iosPlayback) {
      response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    }
    final offset = slice?.start ?? 0;
    final generation = _playGen();

    final dl = StreamingDownloads.of(file.path);

    int start = 0;
    int? endExclusive;
    if (rangeHeader != null) {
      final m = RegExp(r'bytes=(\d+)-(\d*)').firstMatch(rangeHeader);
      if (m == null) {
        response.statusCode = 416;
        await response.close();
        return;
      }
      start = int.parse(m.group(1)!);
      endExclusive = m.group(2)!.isEmpty ? null : int.parse(m.group(2)!) + 1;
    }

    if (dl != null && dl.error != null) {
      response.statusCode = 503;
      await response.close();
      return;
    }

    if (dl != null &&
        !dl.done &&
        dl.expectedTotal > 0 &&
        endExclusive != null &&
        !_iosPlayback &&
        !_fairPlayMode()) {
      await _serveWhileDownloading(request, file, dl, start, endExclusive);
      return;
    }

    if (dl != null && !dl.done) {
      final need =
          endExclusive ?? (dl.expectedTotal > 0 ? dl.expectedTotal : start + 1);
      try {
        final length = slice?.length;
        await dl.waitFor(
          length == null
              ? need
              : offset + (endExclusive ?? length).clamp(0, length),
        );
      } catch (e) {
        response.statusCode = 503;
        await response.close();
        return;
      }
      if (dl.error != null) {
        response.statusCode = 503;
        await response.close();
        return;
      }
    }

    if (slice != null && generation != _playGen()) {
      response.statusCode = HttpStatus.gone;
      await response.close();
      return;
    }
    final available = (dl != null && !dl.done)
        ? dl.available
        : file.lengthSync();
    final total = slice?.length ?? available;
    final end = (endExclusive ?? total).clamp(0, total);
    if (offset + end > available) {
      response.statusCode = HttpStatus.serviceUnavailable;
      await response.close();
      return;
    }
    final len = end - start;
    if (len <= 0) {
      response.statusCode = 416;
      await response.close();
      return;
    }
    if (rangeHeader != null) {
      response.statusCode = 206;
      response.headers.set(
        HttpHeaders.contentRangeHeader,
        'bytes $start-${end - 1}/$total',
      );
    }
    response.headers.set(HttpHeaders.contentLengthHeader, len);
    if (request.method == 'HEAD') {
      await response.close();
      return;
    }
    await file.openRead(offset + start, offset + end).pipe(response);
    if (_iosPlayback && (offset == 0 || request.uri.path.endsWith('/1.m4s'))) {
      debugPrint('[ios-hls] served status=${response.statusCode} bytes=$len');
    }
  }

  /// Passes a range on while it is still being downloaded, so the player gets
  /// the first samples as early as they exist, and is never left without an
  /// answer until its own timeout.
  Future<void> _serveWhileDownloading(
    HttpRequest request,
    File file,
    StreamingDownload dl,
    int start,
    int endExclusive,
  ) async {
    final response = request.response;
    final total = dl.expectedTotal;
    final end = endExclusive.clamp(0, total);
    if (start >= end) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      await response.close();
      return;
    }
    try {
      // A download that failed already still gets a proper status
      await dl.waitFor(start + 1);
    } catch (_) {
      response.statusCode = HttpStatus.serviceUnavailable;
      await response.close();
      return;
    }
    response.statusCode = HttpStatus.partialContent;
    response.contentLength = end - start;
    // Otherwise up to 8 KB of what is here would wait for the next piece
    response.bufferOutput = false;
    response.headers.set(
      HttpHeaders.contentRangeHeader,
      'bytes $start-${end - 1}/$total',
    );
    if (request.method == 'HEAD') {
      await response.close();
      return;
    }
    var at = start;
    try {
      while (at < end) {
        await dl.waitFor(at + 1);
        final upTo = math.min(end, dl.available);
        if (upTo <= at) throw StateError('下载提前结束');
        await response.addStream(file.openRead(at, upTo));
        await response.flush();
        at = upTo;
      }
      await response.close();
    } catch (_) {
      // Too late for a status. Closing short of the announced length ends the
      // connection, so the player sees a broken answer and asks again instead
      // of waiting for the rest.
      try {
        await response.close();
      } catch (_) {}
    }
  }

  Future<void> _relayLicense(HttpRequest request) async {
    final gen = _playGen();
    final body = await consolidatedBody(request);
    final poster = _licensePoster();
    if (poster == null) {
      await _failRelay(
        request,
        'license',
        StateError('licensePoster 未注入'),
        gen,
      );
      return;
    }
    try {
      if (gen != _playGen()) throw const LicenseNotWantedException();
      final resp = await poster(body);
      debugPrint('[eme] license 中转：请求 ${body.length}B → 响应 ${resp.length}B');
      request.response.headers.contentType = ContentType(
        'application',
        'octet-stream',
      );
      request.response.add(resp);
      await request.response.close();
    } catch (e) {
      await _failRelay(request, 'license', e, gen);
    }
  }

  Future<void> _relayCert(HttpRequest request) async {
    final gen = _playGen();
    final fetcher = _certFetcher();
    if (fetcher == null) {
      await _failRelay(request, '证书', StateError('certFetcher 未注入'), gen);
      return;
    }
    try {
      final cert = await fetcher();
      request.response.headers.contentType = ContentType(
        'application',
        'octet-stream',
      );
      request.response.add(cert);
      await request.response.close();
    } catch (e) {
      await _failRelay(request, '证书', e, gen);
    }
  }

  Future<void> _relayProvision(HttpRequest request) async {
    final gen = _playGen();
    final target = request.uri.queryParameters['target'];
    if (target == null || !isAllowedProvisionTarget(target)) {
      debugPrint('[eme] provision 中转：拒绝非法 target=$target');
      request.response.statusCode = 400;
      await request.response.close();
      return;
    }
    final body = await consolidatedBody(request);
    try {
      final resp = await _httpClient
          .post(
            Uri.parse(target),
            headers: {'Content-Type': 'application/octet-stream'},
            body: body,
          )
          .timeout(const Duration(seconds: 15));
      var line =
          '[eme] provision 中转：请求 ${body.length}B → HTTP ${resp.statusCode} ${resp.bodyBytes.length}B';
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        line =
            '$line | ${utf8.decode(resp.bodyBytes.take(200).toList(), allowMalformed: true)}';
      }
      debugPrint(line);
      request.response.statusCode = resp.statusCode;
      request.response.headers.contentType = ContentType(
        'application',
        'octet-stream',
      );
      request.response.add(resp.bodyBytes);
      await request.response.close();
    } catch (e) {
      await _failRelay(request, 'provision', e, gen);
    }
  }

  Future<void> _failRelay(
    HttpRequest request,
    String name,
    Object error,
    int gen,
  ) async {
    if (gen != _playGen()) {
      debugPrint('[eme] $name 中转失败（上一首残留，忽略）: $error');
    } else {
      debugPrint('[eme] $name 中转失败: $error');
      _onRelayError(
        name,
        error,
        _usesWebToken(name) && _isWebAuthFailure(error),
      );
    }
    try {
      // Pass rate limiting through as 429 (so hls.js and the logs can tell it's
      // rate limiting, not a generic 500)
      request.response.statusCode =
          error is LicenseHttpException && error.isThrottled ? 429 : 500;
      request.response.headers.contentType = ContentType(
        'text',
        'plain',
        charset: 'utf-8',
      );
      request.response.write('$error');
      await request.response.close();
    } catch (_) {}
  }

  bool _usesWebToken(String relay) =>
      relay == 'license' || (relay == '证书' && _fairPlayMode());

  static bool _isWebAuthFailure(Object error) => switch (error) {
    WebSignInRequiredException() => true,
    WebTokenHttpException(:final statusCode) => statusCode == 401,
    LicenseHttpException(:final statusCode) => statusCode == 401,
    _ => false,
  };
}
