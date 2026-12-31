import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../src/rust/api/protocol.dart' as rust;
import 'network_proxy.dart';
import 'rust_route.dart';

/// The HTTP client every request of the app starts from. Create one here
/// instead of `http.Client()`: dart:io only speaks HTTP/1.1
/// (`test/architecture/http_client_test.dart` checks it).
///
/// [freshConnection] never reuses an open connection, for checks that must
/// see the current network exit.
http.Client appHttpClient({bool freshConnection = false}) =>
    Http2Client(http.Client(), freshConnection: freshConnection);

/// Sends HTTPS requests through the Rust client, which negotiates HTTP/2 (one
/// multiplexed connection per host) and falls back to HTTP/1.1 where the
/// server or a proxy on the way doesn't offer it. Everything else (plain HTTP,
/// the loopback server, an invalid gateway configuration) goes to [inner].
///
/// The route (direct, proxy or gateway) is computed by [rustRouteFor] from the
/// system / PAC / manual settings and the gateway config; through the gateway,
/// requests go to the rewritten gateway address with gateway headers. If Rust
/// fails to connect / do TLS (before the request is sent), the request is sent
/// again via [inner], which has its own certificate handling; a host where
/// only [inner] works is left to it for a while.
class Http2Client extends http.BaseClient {
  final http.Client inner;
  final NetworkProxy _proxy;
  final bool freshConnection;

  /// Test injection: replaces the Rust call (uses [rust.httpSend] when null).
  @visibleForTesting
  final Future<rust.HttpResponseData> Function(
    String proxy,
    String method,
    String url,
    List<rust.HttpHeaderEntry> headers,
    Uint8List body,
  )?
  sendOverride;

  /// Test injection: treat the Rust core as available.
  @visibleForTesting
  final bool? enabledOverride;

  Http2Client(
    this.inner, {
    NetworkProxy? proxy,
    this.freshConnection = false,
    this.sendOverride,
    this.enabledOverride,
  }) : _proxy = proxy ?? NetworkProxy.instance;

  /// Longest wait for the response headers (for API hosts: for the whole
  /// response), and later for each further piece of the body.
  static const Duration timeout = Duration(seconds: 30);

  /// After this many connection failures in a row where [inner] then got
  /// through, Rust isn't tried for the host for [connectFailureCooldown].
  static const int maxConnectFailures = 3;
  static const Duration connectFailureCooldown = Duration(minutes: 10);
  static final Map<String, ({int count, DateTime? until})> _connectFailures =
      {};

  @visibleForTesting
  static void resetFailures() => _connectFailures.clear();

  /// Protocols already logged, one line per host and protocol.
  static final Set<String> _loggedProtocols = {};

  static void logProtocol(String host, String version) {
    if (version.isNotEmpty && _loggedProtocols.add('$host $version')) {
      debugPrint('[HTTP] $host → $version');
    }
  }

  /// Drops every pooled connection, after a network change or a suspension:
  /// the old ones are dead, and a request sent on them would only wait.
  static void resetConnections() {
    _connectFailures.clear();
    if (RustCore.ready) rust.httpResetConnections();
  }

  /// Spotify APIs with small JSON / protobuf answers: the whole response
  /// comes back in one call.
  static bool isApiHost(String host) {
    const exact = {
      'spclient.wg.spotify.com',
      'api-partner.spotify.com',
      'api.spotify.com',
      'clienttoken.spotify.com',
      'apresolve.spotify.com',
      'accounts.spotify.com',
      'open.spotify.com',
    };
    if (exact.contains(host)) return true;
    // Access points handed out by apresolve, e.g. gae2-spclient.spotify.com /
    // guc3-spclient.spotify.com
    return host.endsWith('-spclient.spotify.com');
  }

  bool get _enabled => enabledOverride ?? RustCore.ready;

  bool _closed = false;

  /// What [close] has to end: waits for a response, and open bodies.
  final Set<void Function(Object error)> _running = {};

  /// The route Rust should take (see [rustRouteFor]); null means hand off to
  /// [inner].
  Future<RustRoute?> _route(Uri url) async {
    if (!_enabled || url.scheme != 'https') return null;
    final until = _connectFailures[url.host]?.until;
    if (until != null && DateTime.now().isBefore(until)) return null;
    return rustRouteFor(url, proxy: _proxy);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    var route = await _route(request.url);
    // A closed inner client reports that itself
    if (route == null || _closed) return inner.send(request);

    final abort = request is http.Abortable ? request.abortTrigger : null;
    // The request body can only be read once: read it up front so a copy can
    // be resent via inner if Rust fails
    var hop = (
      method: request.method,
      url: request.url,
      headers: request.headers,
      body: await request.finalize().toBytes(),
    );
    for (var redirects = 0; ; redirects++) {
      if (route == null) return inner.send(_copy(request, hop));
      final http.StreamedResponse response;
      try {
        response = await _stoppable(
          _sendRust(request, route, hop, abort),
          abort,
          request.url,
        );
      } on _ConnectFailure catch (e) {
        debugPrint('[HTTP/2] 建连失败，改走 Dart：${hop.url.host} ${e.message}');
        final fallback = await inner.send(_copy(request, hop));
        // Offline, both fail: that says nothing about Rust
        _countConnectFailure(hop.url.host);
        return fallback;
      }
      _connectFailures.remove(hop.url.host);
      final next = _redirect(request, hop, response);
      if (next == null) return response;
      unawaited(response.stream.listen(null).cancel());
      if (redirects >= request.maxRedirects) {
        throw http.ClientException('Redirect limit exceeded', request.url);
      }
      // Never downgrade a redirected HTTPS request, including signed media
      // URLs (same as GatewayHttpClient).
      if (next.url.scheme != 'https') {
        throw http.ClientException('Insecure redirect', request.url);
      }
      hop = next;
      // Every hop is routed anew, so gateway credentials only ever go to the
      // gateway
      route = await _route(hop.url);
    }
  }

  static void _countConnectFailure(String host) {
    final count = (_connectFailures[host]?.count ?? 0) + 1;
    _connectFailures[host] = count >= maxConnectFailures
        ? (count: 0, until: DateTime.now().add(connectFailureCooldown))
        : (count: count, until: null);
  }

  /// Ends the wait when the caller aborts the request or closes this client.
  /// A response that still arrives afterwards is given up.
  Future<http.StreamedResponse> _stoppable(
    Future<http.StreamedResponse> pending,
    Future<void>? abort,
    Uri url,
  ) {
    final result = Completer<http.StreamedResponse>();
    void stop(Object error) {
      _running.remove(stop);
      if (!result.isCompleted) result.completeError(error);
    }

    _running.add(stop);
    unawaited(
      pending.then<void>((response) {
        _running.remove(stop);
        if (result.isCompleted) {
          unawaited(response.stream.listen(null).cancel());
        } else {
          result.complete(response);
        }
      }, onError: stop),
    );
    unawaited(abort?.then((_) => stop(http.RequestAbortedException(url))));
    return result.future;
  }

  Future<http.StreamedResponse> _sendRust(
    http.BaseRequest request,
    RustRoute route,
    _Hop hop,
    Future<void>? abort,
  ) async {
    final headers = [
      for (final e in route.mergeHeaders(hop.headers).entries)
        rust.HttpHeaderEntry(name: e.key, value: e.value),
    ];
    final url = route.url.toString();
    final timeoutMs = BigInt.from(timeout.inMilliseconds);
    try {
      final send = sendOverride;
      if (send != null || (isApiHost(hop.url.host) && !freshConnection)) {
        final response = await (send != null
            ? send(route.proxy, hop.method, url, headers, hop.body)
            : rust.httpSend(
                proxy: route.proxy,
                method: hop.method,
                url: url,
                headers: headers,
                body: hop.body,
                timeoutMs: timeoutMs,
              ));
        logProtocol(route.url.host, response.version);
        return _response(
          request,
          response.status,
          response.headers,
          Stream.value(response.body),
          response.body.length,
        );
      }
      final opened = await rust.httpOpen(
        proxy: route.proxy,
        method: hop.method,
        url: url,
        headers: headers,
        body: hop.body,
        timeoutMs: timeoutMs,
        freshConnection: freshConnection,
      );
      logProtocol(route.url.host, opened.version);
      late final _RustBody body;
      body = _RustBody(
        url: request.url,
        read: () => rust.httpRead(id: opened.id, timeoutMs: timeoutMs),
        close: () => rust.httpClose(id: opened.id),
        onDone: () => _running.remove(body.fail),
      );
      _running.add(body.fail);
      unawaited(
        abort?.then(
          (_) => body.fail(http.RequestAbortedException(request.url)),
        ),
      );
      return _response(
        request,
        opened.status,
        opened.headers,
        body.stream,
        null,
      );
    } catch (e) {
      final message = e.toString();
      if (message.contains('connect:')) throw _ConnectFailure(message);
      if (e is http.ClientException) rethrow;
      throw http.ClientException(message, request.url);
    }
  }

  static http.StreamedResponse _response(
    http.BaseRequest request,
    int status,
    List<rust.HttpHeaderEntry> entries,
    Stream<List<int>> stream,
    int? length,
  ) {
    final headers = <String, String>{};
    for (final h in entries) {
      final name = h.name.toLowerCase();
      // Same as package:http: headers with the same name are joined with commas
      headers.update(name, (v) => '$v,${h.value}', ifAbsent: () => h.value);
    }
    return http.StreamedResponse(
      stream,
      status,
      // Missing on compressed answers, which are already unpacked here
      contentLength: length ?? int.tryParse(headers['content-length'] ?? ''),
      request: request,
      headers: headers,
      isRedirect: status >= 300 && status < 400,
    );
  }

  /// The next request when [response] is a redirect the caller wants followed
  /// (the same rules as dart:io: GET / HEAD, and POST after a 303).
  static _Hop? _redirect(
    http.BaseRequest request,
    _Hop hop,
    http.StreamedResponse response,
  ) {
    const statuses = {301, 302, 303, 307, 308};
    final location = response.headers['location'];
    if (!request.followRedirects ||
        location == null ||
        !statuses.contains(response.statusCode)) {
      return null;
    }
    final method = hop.method == 'POST' && response.statusCode == 303
        ? 'GET'
        : hop.method;
    if (method != 'GET' && method != 'HEAD') return null;
    final url = hop.url.resolve(location);
    final sameOrigin =
        url.scheme == hop.url.scheme &&
        url.host == hop.url.host &&
        url.port == hop.url.port;
    const credentials = {
      'authorization',
      'cookie',
      'www-authenticate',
      'proxy-authorization',
    };
    return (
      method: method,
      url: url,
      headers: {
        for (final e in hop.headers.entries)
          if (sameOrigin || !credentials.contains(e.key.toLowerCase()))
            e.key: e.value,
      },
      body: method == hop.method ? hop.body : Uint8List(0),
    );
  }

  static http.Request _copy(http.BaseRequest original, _Hop hop) {
    final abort = original is http.Abortable ? original.abortTrigger : null;
    final copy = http.AbortableRequest(hop.method, hop.url, abortTrigger: abort)
      ..headers.addAll(hop.headers)
      ..followRedirects = original.followRedirects
      ..maxRedirects = original.maxRedirects
      ..persistentConnection = original.persistentConnection;
    if (hop.body.isNotEmpty) copy.bodyBytes = hop.body;
    return copy;
  }

  @override
  void close() {
    _closed = true;
    for (final stop in _running.toList()) {
      stop(http.ClientException('Client is closed'));
    }
    inner.close();
  }
}

/// One request on the way to its final answer (redirects make more than one).
typedef _Hop = ({
  String method,
  Uri url,
  Map<String, String> headers,
  Uint8List body,
});

/// The request was never sent, so it can safely be sent another way.
class _ConnectFailure implements Exception {
  final String message;
  const _ConnectFailure(this.message);
}

/// A response body pulled from Rust piece by piece: the next piece is only
/// asked for while the listener wants more, so a paused reader holds the
/// download back instead of filling the memory.
class _RustBody {
  _RustBody({
    required this.url,
    required this._read,
    required this._close,
    required this._onDone,
  }) {
    _controller = StreamController<List<int>>(
      onListen: _pump,
      onResume: _pump,
      onCancel: _finish,
    );
  }

  final Uri url;
  final Future<Uint8List?> Function() _read;
  final void Function() _close;
  final void Function() _onDone;
  late final StreamController<List<int>> _controller;
  bool _reading = false;
  bool _done = false;

  Stream<List<int>> get stream => _controller.stream;

  Future<void> _pump() async {
    if (_reading) return;
    _reading = true;
    try {
      while (!_done && !_controller.isPaused) {
        final piece = await _read();
        if (_done) return;
        if (piece == null) {
          _finish();
        } else {
          _controller.add(piece);
        }
      }
    } catch (e) {
      fail(http.ClientException(e.toString(), url));
    } finally {
      _reading = false;
    }
  }

  void fail(Object error) {
    if (_done) return;
    _controller.addError(error);
    _finish();
  }

  void _finish() {
    if (_done) return;
    _done = true;
    _close();
    _onDone();
    unawaited(_controller.close());
  }
}
