import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../src/rust/api/protocol.dart' as rust;
import 'network_proxy.dart';
import 'rust_route.dart';

/// Spotify API requests go through the Rust HTTP/2 client (one multiplexed
/// connection); everything else still uses [inner].
///
/// Takes over Spotify API requests: direct, via proxy or via the gateway (the
/// route is computed by [rustRouteFor] from system / PAC / manual settings and
/// the gateway config; through the gateway, requests go to the rewritten
/// gateway address with gateway headers). If Rust fails to connect / do TLS
/// (before the request is sent), it retries via [inner], so the worst case is
/// the current behavior; after repeated failures for a host, Rust isn't tried
/// again for this run.
class Http2Client extends http.BaseClient {
  final http.Client inner;
  final NetworkProxy _proxy;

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
    this.sendOverride,
    this.enabledOverride,
  }) : _proxy = proxy ?? NetworkProxy.instance;

  static const Duration timeout = Duration(seconds: 30);

  /// After this many consecutive connection failures for a host, Rust is no
  /// longer used for it in this run.
  static const int maxConnectFailures = 3;
  static final Map<String, int> _connectFailures = {};

  @visibleForTesting
  static void resetFailures() => _connectFailures.clear();

  /// Hosts routed through Rust: Spotify APIs returning JSON / protobuf. Login
  /// (accounts / open) and the image CDN are excluded.
  static bool isApiHost(String host) {
    const exact = {
      'spclient.wg.spotify.com',
      'api-partner.spotify.com',
      'api.spotify.com',
      'clienttoken.spotify.com',
      'apresolve.spotify.com',
    };
    if (exact.contains(host)) return true;
    // Access points handed out by apresolve, e.g. gae2-spclient.spotify.com /
    // guc3-spclient.spotify.com
    return host.endsWith('-spclient.spotify.com');
  }

  bool get _enabled => enabledOverride ?? RustCore.ready;

  /// The route Rust should take (see [rustRouteFor]); null means hand off to
  /// [inner].
  Future<RustRoute?> _route(Uri url) async {
    if (!_enabled || url.scheme != 'https' || !isApiHost(url.host)) return null;
    if ((_connectFailures[url.host] ?? 0) >= maxConnectFailures) return null;
    return rustRouteFor(url, proxy: _proxy);
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final route = await _route(request.url);
    if (route == null) return inner.send(request);

    // The request body can only be read once: read it up front so a copy can
    // be resent via inner if Rust fails
    final body = await request.finalize().toBytes();
    final headers = [
      for (final e in route.mergeHeaders(request.headers).entries)
        rust.HttpHeaderEntry(name: e.key, value: e.value),
    ];
    final url = route.url.toString();
    final rust.HttpResponseData response;
    try {
      final send = sendOverride;
      response = await (send != null
          ? send(route.proxy, request.method, url, headers, body)
          : rust.httpSend(
              proxy: route.proxy,
              method: request.method,
              url: url,
              headers: headers,
              body: body,
              timeoutMs: BigInt.from(timeout.inMilliseconds),
            ));
    } catch (e) {
      final message = e.toString();
      if (message.contains('connect:')) {
        _connectFailures.update(
          request.url.host,
          (n) => n + 1,
          ifAbsent: () => 1,
        );
        debugPrint('[HTTP/2] 建连失败，改走 Dart：${request.url.host} $message');
        return inner.send(_copy(request, body));
      }
      throw http.ClientException(message, request.url);
    }
    _connectFailures.remove(request.url.host);
    // Rust doesn't follow redirects; when the caller wants them followed, hand
    // off to inner to handle as usual
    if (response.status >= 300 &&
        response.status < 400 &&
        request.followRedirects) {
      return inner.send(_copy(request, body));
    }

    final responseHeaders = <String, String>{};
    for (final h in response.headers) {
      final name = h.name.toLowerCase();
      // Same as package:http: headers with the same name are joined with commas
      responseHeaders.update(
        name,
        (v) => '$v,${h.value}',
        ifAbsent: () => h.value,
      );
    }
    return http.StreamedResponse(
      Stream.value(response.body),
      response.status,
      contentLength: response.body.length,
      request: request,
      headers: responseHeaders,
      isRedirect: response.status >= 300 && response.status < 400,
      reasonPhrase: null,
    );
  }

  static http.Request _copy(http.BaseRequest original, Uint8List body) {
    final copy = http.Request(original.method, original.url)
      ..headers.addAll(original.headers)
      ..followRedirects = original.followRedirects
      ..maxRedirects = original.maxRedirects
      ..persistentConnection = original.persistentConnection;
    if (body.isNotEmpty) copy.bodyBytes = body;
    return copy;
  }

  @override
  void close() => inner.close();
}
