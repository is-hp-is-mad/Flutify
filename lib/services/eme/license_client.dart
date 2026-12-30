import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/rust_core.dart';
import '../../src/rust/api/backend.dart' as rust;
import '../auth/auth_constants.dart';
import '../network/http2_client.dart';
import '../rust_backend_bridge.dart';
import 'fairplay.dart';

/// The DRM system served (same set of endpoints and identity; the endpoint
/// and request shape change per system).
/// When not specified, defaults by platform: macOS → [fairplay], everything
/// else → [widevine].
enum EmeDrmSystem { widevine, fairplay }

/// Status only: callers can report a server rejection without logging payloads.
class LicenseHttpException extends StateError {
  LicenseHttpException(
    this.statusCode, {
    required this.isCertificate,
    this.retryAfter,
  }) : super(
         'DRM ${isCertificate ? 'certificate' : 'license'} HTTP $statusCode',
       );

  final int statusCode;
  final bool isCertificate;

  /// The server's `Retry-After` (may only be present on 429 / 503).
  final Duration? retryAfter;

  /// Spotify rate limiting (too many requests).
  bool get isThrottled => statusCode == 429;

  /// Spotify answered but would not hand out a license. The status alone
  /// doesn't say why: it may be the account, the network exit or the CDM.
  bool get isRefused => !isCertificate && statusCode == 403;

  String get code =>
      '${isCertificate ? 'certificate' : 'license'}_http_$statusCode';
}

/// The license request was not sent: its track is no longer the current one.
class LicenseNotWantedException implements Exception {
  const LicenseNotWantedException();

  @override
  String toString() => '已换歌，不再请求 license';
}

/// license / application-certificate proxy client (CDM request body →
/// Spotify).
///
/// There are two DRM systems (one client maintained for both, so the wiring
/// layer doesn't fork):
/// - [EmeDrmSystem.widevine]: the `widevine-license` endpoint (Windows /
///   Android);
/// - [EmeDrmSystem.fairplay]: the `fairplay-license` endpoint (macOS / iOS;
///   WKWebView has no Widevine, so only the system's built-in FairPlay CDM
///   can be used; endpoint semantics follow the Spotify Web Player's FPS
///   client, see fairplay.dart).
///
/// Why multiple endpoints: on mobile networks the TLS handshake to some
/// Spotify domains gets cut
/// (`HandshakeException: Connection terminated during handshake`), while
/// other spclient endpoints of the same service are reachable. `spclient.wg`,
/// used for protocol downloads, is the most stable in testing, and license
/// requests are also answered fine at
/// `spclient.wg.spotify.com/widevine-license/v1/audio/license`
/// (see `SpotifyApi/api-docs/06-播放与音视频/补充-音频流DRM与连接.md`).
///
/// Behavior:
/// - Each request tries the endpoints in [hosts] order; network errors
///   (handshake cut / timeout / connection reset) move on to the next
///   endpoint;
/// - A non-200 HTTP status is thrown right away without retrying on another
///   endpoint; a 403 may involve identity, permissions or CDM request / host
///   compatibility, and the status code alone can't tell which. The one
///   exception is a rate-limited license request (429), see [postLicense];
/// - An endpoint that succeeded is recorded in [lastGoodHost] and tried first
///   next time, so we don't hit a failing handshake every time.
class WidevineLicenseClient {
  WidevineLicenseClient({
    required this.webToken,
    required this.clientToken,
    http.Client? client,
    this.hosts = defaultHosts,
    this.timeout = const Duration(seconds: 12),
    this.drmSystem,
    this.throttleBackoff = const Duration(seconds: 5),
    this.maxThrottleHold = const Duration(seconds: 15),
    this.maxThrottleFailover = 2,
    this.certCacheTtl = const Duration(hours: 6),
  }) : _customClient = client != null,
       _client = client ?? appHttpClient();

  /// Web Player access_token (the identity credential for real Widevine keys,
  /// minted from sp_dc + TOTP).
  final Future<String> Function() webToken;

  /// client-token (needed for both license and certificate).
  final Future<String> Function() clientToken;

  /// spclient endpoints, tried in order. `spclient.wg` is the main entry and
  /// the most stable on mobile networks in testing.
  static const List<String> defaultHosts = [
    'spclient.wg.spotify.com',
    'gae2-spclient.spotify.com',
    'gew1-spclient.spotify.com',
    'gue1-spclient.spotify.com',
  ];

  final bool _customClient;
  final http.Client _client;
  final List<String> hosts;
  final Duration timeout;

  /// DRM system; when null, the platform default (macOS / iOS → fairplay,
  /// everything else → widevine; see [useFairPlay]).
  final EmeDrmSystem? drmSystem;

  /// The effective DRM system.
  EmeDrmSystem get effectiveDrmSystem =>
      drmSystem ??
      (useFairPlay ? EmeDrmSystem.fairplay : EmeDrmSystem.widevine);

  bool get _fairPlay => effectiveDrmSystem == EmeDrmSystem.fairplay;

  /// The most recent successful endpoint; tried first next time.
  String? lastGoodHost;

  /// Initial cooldown after being rate-limited (429); doubles with each
  /// consecutive rate limit, up to 60 seconds.
  final Duration throttleBackoff;

  /// When the remaining cooldown is at most this, license requests are held
  /// until the cooldown ends and then sent (playback just starts a little
  /// later); otherwise rate limiting is reported right away. The hls.js
  /// first-byte timeout must be larger than this (see keyLoadPolicy in
  /// eme_page_html.dart).
  final Duration maxThrottleHold;

  /// How many other endpoints a license request may try when the first one
  /// answers 429. Used only for the first rate limit of a streak: where the
  /// limit follows the connection or the network exit, another endpoint gets
  /// through; where it follows the account, more requests would only keep it
  /// going, so later attempts go to one endpoint each.
  final int maxThrottleFailover;

  /// How long a fetched application certificate is reused. It is the license
  /// service's own static certificate; asking for it before every track only
  /// doubles the requests sent to the service that rate-limits us.
  final Duration certCacheTtl;

  DateTime? _throttledUntil;
  int _throttleLevel = 0;

  /// When each endpoint last answered a license request with 429.
  final Map<String, DateTime> _throttledAt = {};

  Uint8List? _cachedCert;
  DateTime? _cachedCertAt;

  /// Whether we're currently in a rate-limit cooldown (the UI can show "try
  /// again later" based on it).
  bool get isThrottled =>
      _throttledUntil != null && DateTime.now().isBefore(_throttledUntil!);

  /// Starts a cooldown, or a longer one when the last one did not help.
  ///
  /// [before] is the cooldown in effect when the refused request was sent. If
  /// another request started a new one meanwhile, this refusal belongs to the
  /// same rate limit and doesn't make it longer.
  void _enterThrottle(LicenseHttpException e, DateTime? before) {
    if (_throttledUntil != before && isThrottled) return;
    final backoff = throttleBackoff * (1 << _throttleLevel.clamp(0, 4));
    var wait = e.retryAfter ?? backoff;
    if (wait > const Duration(seconds: 60)) wait = const Duration(seconds: 60);
    _throttledUntil = DateTime.now().add(wait);
    _throttleLevel++;
    debugPrint('[eme] license 被限流（HTTP 429），${wait.inSeconds}s 内不再请求');
  }

  /// During cooldown: wait it out if the remaining time is short, otherwise
  /// report rate limiting right away (without hitting Spotify, so retries
  /// don't prolong the rate limit).
  Future<void> _awaitThrottle() async {
    final until = _throttledUntil;
    if (until == null) return;
    final remaining = until.difference(DateTime.now());
    if (remaining <= Duration.zero) return;
    if (remaining > maxThrottleHold) {
      throw LicenseHttpException(
        429,
        isCertificate: false,
        retryAfter: remaining,
      );
    }
    await Future<void>.delayed(remaining);
  }

  static String get _ua => SpotifyAuthConstants.webUserAgent;

  List<String> get _hostsOrder => [
    ?lastGoodHost,
    for (final h in hosts)
      if (h != lastGoodHost) h,
  ];

  /// Endpoint order for a license request: the ones that have not rate-limited
  /// us first, then the rate-limited ones, the longest ago first (so
  /// consecutive attempts rotate through them).
  List<String> get _licenseHostsOrder {
    final order = _hostsOrder;
    final limited = order.where(_throttledAt.containsKey).toList();
    limited.sort((a, b) => _throttledAt[a]!.compareTo(_throttledAt[b]!));
    return [...order.where((h) => !_throttledAt.containsKey(h)), ...limited];
  }

  /// License proxy: POST `<service>/v1/audio/license`, returning the license
  /// response body.
  /// For the FairPlay request shape see [fairPlayLicenseUri]
  /// (`?assetId=hex`, with the SPC as is in the body).
  ///
  /// When Spotify returns 429, up to [maxThrottleFailover] other endpoints
  /// are tried first (only for the first rate limit of a streak). If they are
  /// rate-limited too, a cooldown starts (see [throttleBackoff]): no requests
  /// are sent during it; if it's short enough, the request is held until it
  /// ends and tried once more.
  ///
  /// [isWanted] is asked before each send. Skipping through tracks during a
  /// cooldown leaves one held request per track, and sending all of them the
  /// moment it ends would bring the rate limit straight back.
  Future<Uint8List> postLicense(
    Uint8List request, {
    bool Function()? isWanted,
  }) async {
    for (var attempt = 0; ; attempt++) {
      await _awaitThrottle();
      if (!(isWanted?.call() ?? true)) throw const LicenseNotWantedException();
      final before = _throttledUntil;
      try {
        final body = await _postLicenseOnce(
          request,
          throttleFailover: _throttleLevel == 0 ? maxThrottleFailover : 0,
        );
        _throttleLevel = 0;
        _throttledUntil = null;
        return body;
      } on LicenseHttpException catch (e) {
        if (!e.isThrottled) {
          // The certificate may be why the request was refused: fetch a fresh
          // one for the next attempt.
          _cachedCert = null;
          rethrow;
        }
        _enterThrottle(e, before);
        final remaining = _throttledUntil!.difference(DateTime.now());
        if (attempt > 0 || remaining > maxThrottleHold) rethrow;
      }
    }
  }

  Future<Uint8List> _postLicenseOnce(
    Uint8List request, {
    required int throttleFailover,
  }) async {
    try {
      final token = await webToken();
      final ct = await clientToken();
      if (!_customClient && RustCore.ready) {
        final proxy = await RustBackendBridge.proxyForUrl(
          'https://spclient.wg.spotify.com/widevine-license/v1/audio/license',
        );
        if (proxy != null) {
          final path = _fairPlay
              ? '/fairplay-license/v1/audio/license?assetId=hex'
              : '/widevine-license/v1/audio/license';
          try {
            final res = await rust.rustRelayDrmRequest(
              hosts: _hostsOrder,
              method: 'POST',
              pathAndQuery: path,
              bearerToken: token,
              clientToken: ct,
              requestBody: request,
              timeoutMs: BigInt.from(timeout.inMilliseconds),
              proxy: proxy,
            );
            if (res.status != 200) {
              throw LicenseHttpException(res.status, isCertificate: false);
            }
            lastGoodHost = res.host;
            return res.body;
          } on StateError {
            rethrow;
          } catch (_) {}
        }
      }
      Future<http.Response> send(String host) {
        final uri = _fairPlay
            ? fairPlayLicenseUri(host)
            : Uri.parse('https://$host/widevine-license/v1/audio/license');
        return _client.post(
          uri,
          headers: {
            'Authorization': 'Bearer $token',
            'client-token': ct,
            'User-Agent': _ua,
            'Referer': 'https://open.spotify.com/',
            'Content-Type': 'application/octet-stream',
          },
          body: request,
        );
      }

      return await _request(
        'audio/license',
        send,
        order: _licenseHostsOrder,
        throttleFailover: throttleFailover,
      );
    } catch (e) {
      // Rate limiting gets its own log lines (in [_request] and
      // [_enterThrottle]); one more here would only repeat them.
      if (!(e is LicenseHttpException && e.isThrottled)) {
        debugPrint('[eme] license 中转异常: $e');
      }
      rethrow;
    }
  }

  /// application-certificate proxy.
  /// Widevine only needs the client-token; FairPlay follows the Web Player
  /// (certificate requests during playback carry auth, sending both
  /// Authorization and client-token).
  ///
  /// The certificate is kept in memory for [certCacheTtl], like the Web
  /// Player, which fetches it once per page load rather than once per track.
  Future<Uint8List> fetchCert() async {
    final cached = _cachedCert;
    final cachedAt = _cachedCertAt;
    if (cached != null &&
        cachedAt != null &&
        DateTime.now().difference(cachedAt) < certCacheTtl) {
      return cached;
    }
    final cert = await _fetchCertUncached();
    if (cert.isNotEmpty) {
      _cachedCert = cert;
      _cachedCertAt = DateTime.now();
    }
    return cert;
  }

  Future<Uint8List> _fetchCertUncached() async {
    try {
      final ct = await clientToken();
      final token = _fairPlay ? await webToken() : null;
      if (!_customClient && RustCore.ready) {
        final proxy = await RustBackendBridge.proxyForUrl(
          'https://spclient.wg.spotify.com/widevine-license/v1/application-certificate',
        );
        if (proxy != null) {
          final path = _fairPlay
              ? '/fairplay-license/v1/application-certificate'
              : '/widevine-license/v1/application-certificate';
          try {
            final res = await rust.rustRelayDrmRequest(
              hosts: _hostsOrder,
              method: 'GET',
              pathAndQuery: path,
              bearerToken: token,
              clientToken: ct,
              requestBody: null,
              timeoutMs: BigInt.from(timeout.inMilliseconds),
              proxy: proxy,
            );
            if (res.status != 200) {
              throw LicenseHttpException(res.status, isCertificate: true);
            }
            lastGoodHost = res.host;
            return res.body;
          } on StateError {
            rethrow;
          } catch (_) {}
        }
      }
      return await _request('application-certificate', (host) {
        final uri = _fairPlay
            ? fairPlayCertUri(host)
            : Uri.parse(
                'https://$host/widevine-license/v1/application-certificate',
              );
        return _client.get(
          uri,
          headers: {
            if (token != null) 'Authorization': 'Bearer $token',
            'client-token': ct,
            'User-Agent': _ua,
            'Referer': 'https://open.spotify.com/',
          },
        );
      });
    } catch (e) {
      debugPrint('[eme] 证书中转异常: $e');
      rethrow;
    }
  }

  /// Sends the request through the endpoints in [order] (default
  /// [_hostsOrder]); network errors move on to the next endpoint, business
  /// errors are thrown right away. A rate-limited license request (429) may
  /// also move on, to at most [throttleFailover] more endpoints.
  Future<Uint8List> _request(
    String name,
    Future<http.Response> Function(String host) send, {
    List<String>? order,
    int throttleFailover = 0,
  }) async {
    final isCertificate = name == 'application-certificate';
    var failoverLeft = throttleFailover;
    Object? lastError;
    LicenseHttpException? throttled;
    for (final host in order ?? _hostsOrder) {
      try {
        final res = await send(host).timeout(timeout);
        debugPrint(
          '[eme] license $name @ $host → HTTP ${res.statusCode} ${res.bodyBytes.length}B',
        );
        if (res.statusCode != 200) {
          final retryAfter = int.tryParse(res.headers['retry-after'] ?? '');
          final error = LicenseHttpException(
            res.statusCode,
            isCertificate: isCertificate,
            retryAfter: retryAfter == null
                ? null
                : Duration(seconds: retryAfter),
          );
          if (error.isThrottled && !isCertificate) {
            _throttledAt[host] = DateTime.now();
            throttled = error;
            // What the answer says about the limit, to tell later which kind
            // it is (the log has no other trace of it).
            debugPrint(
              '[eme] license 限流应答 @ $host：${_throttleInfo(res.headers)}',
            );
            if (failoverLeft > 0) {
              failoverLeft--;
              continue;
            }
          }
          throw error;
        }
        lastGoodHost = host;
        _throttledAt.remove(host);
        if (throttled != null) debugPrint('[eme] license 换入口 $host 后恢复');
        return res.bodyBytes;
      } on StateError {
        rethrow; // Business error: switching endpoints won't help
      } catch (e) {
        lastError = e;
        debugPrint('[eme] license $name @ $host 连接失败，换入口：$e');
      }
    }
    // Every endpoint that answered was rate-limiting: report that, not the
    // connection errors of the ones that could not be reached.
    if (throttled != null) throw throttled;
    throw StateError('license $name 失败（所有入口均不可达）：$lastError');
  }

  /// The response headers that describe a rate limit, for the log.
  static String _throttleInfo(Map<String, String> headers) {
    final parts = <String>[];
    for (final name in const ['retry-after', 'server', 'via']) {
      final value = headers[name];
      if (value != null) parts.add('$name=$value');
    }
    return parts.isEmpty ? '无附加信息' : parts.join(' ');
  }
}
