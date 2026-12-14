import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

import '../../models/proxy_mode.dart';
import '../../models/spotify_gateway.dart';
import '../auth/auth_constants.dart';
import 'gateway_http_client.dart';
import 'proxy_endpoint.dart';
import 'proxy_tunnel.dart';
import 'system_proxy.dart';

/// Global network proxy policy (Settings → Network): all HTTP / WebSocket
/// requests and access point TCP connections are routed by it.
///
/// - [ProxyMode.system]: follow the system proxy ([SystemProxyReader]); the
///   result is cached for [systemTtl] and re-read in the background once
///   stale, so toggling the system proxy in tools like Clash takes effect
///   within tens of seconds without a restart;
/// - [ProxyMode.none]: always connect directly;
/// - [ProxyMode.manual]: always use the manually entered HTTP proxy (direct if
///   the address is invalid).
///
/// Loopback addresses (localhost / 127.x / ::1) always connect directly: the
/// player reads decrypted audio through a local port. NetEase Cloud Music
/// ([alwaysDirectDomains]) also always connects directly; see that constant
/// for why.
class NetworkProxy {
  NetworkProxy({
    Future<SystemProxySettings> Function()? systemReader,
    this._countryReader,
    this.autoProxyResolver,
  }) : _systemReader = systemReader ?? SystemProxyReader.read;

  /// The app's single instance (configured from preferences in main, updated
  /// when settings change).
  static final NetworkProxy instance = NetworkProxy();

  static const Duration systemTtl = Duration(seconds: 30);

  /// Domains (and their subdomains) that always connect directly regardless of
  /// proxy mode: NetEase Cloud Music (lyric translations).
  ///
  /// Users in mainland China usually keep an overseas proxy on for Spotify
  /// (a system proxy like Clash, or the manual proxy here), and NetEase
  /// requests leaving through that overseas exit get rejected by rate limiting
  /// (business codes -460 / -462 etc.). NetEase is directly reachable in China
  /// anyway, so the user's own network works without spoofing the source IP.
  /// Only music.163.com counts; other 163.com services follow the proxy
  /// settings as usual.
  static const Set<String> alwaysDirectDomains = {'music.163.com'};

  /// Whether [host] matches [alwaysDirectDomains] (the domain itself or a
  /// subdomain).
  static bool isAlwaysDirect(String host) {
    final h = host.toLowerCase();
    return alwaysDirectDomains.any((d) => h == d || h.endsWith('.$d'));
  }

  final Future<SystemProxySettings> Function() _systemReader;
  final Future<String> Function()? _countryReader;

  /// Per-URL evaluation of Windows automatic configuration (PAC / auto-detect);
  /// injectable for tests. Falls back to
  /// [SystemProxyReader.windowsProxyResolver] (injected by the native channel)
  /// when null.
  final Future<String> Function(String url)? autoProxyResolver;

  /// Automatic configuration results cached per host: PAC evaluation goes
  /// through the native channel, so it shouldn't run before every request.
  final Map<String, ({ProxyEndpoint? endpoint, DateTime at, Duration ttl})>
  _autoRoutes = {};

  /// How long successful automatic configuration results are cached; PAC
  /// evaluation failures / direct results use the shorter
  /// [autoProxyFailureTtl], so a briefly unreachable PAC server doesn't force
  /// direct connections for the whole period.
  static const Duration autoProxyTtl = Duration(minutes: 5);
  static const Duration autoProxyFailureTtl = Duration(seconds: 30);
  final _gatewayChanges = StreamController<void>.broadcast(sync: true);
  Stream<void> get gatewayChanges => _gatewayChanges.stream;
  String? gatewayCountry;
  bool gatewayChecking = false;
  bool gatewayLookupFailed = false;
  SpotifyGateway _gatewaySettings = const SpotifyGateway();
  int _generation = 0;
  Future<void>? _countryCheck;
  bool _configured = false;

  ProxyMode _mode = ProxyMode.system;
  ProxyEndpoint? _manual;
  SpotifyGateway gateway = const SpotifyGateway();
  String _manualUsername = '';
  String _manualPassword = '';
  SystemProxySettings _system = SystemProxySettings.none;
  DateTime? _systemReadAt;
  Future<void>? _refreshing;

  ProxyMode get mode => _mode;
  ProxyEndpoint? get manual => _manual;

  /// Auth username / password for the manual proxy (used only when the
  /// [ProxyMode.manual] proxy requires auth; empty means no auth). Set by
  /// [configure]; the password itself isn't persisted in this class and comes
  /// from StorageService.
  String get manualUsername => _manualUsername;
  String get manualPassword => _manualPassword;

  /// Whether the manual proxy has credentials (either username or password is
  /// enough: some proxies use only a username as a token).
  bool get manualHasCredentials =>
      _manualUsername.isNotEmpty || _manualPassword.isNotEmpty;

  /// The most recently read system proxy (for display in settings).
  SystemProxySettings get system => _system;

  /// Updates the policy from preferences; switching to "follow system" re-reads
  /// the system proxy immediately.
  ///
  /// Arguments come from AppPreferences + StorageService (this class doesn't
  /// depend on models / storage directly and stays pure Dart so the CLI probe
  /// can reuse it); [proxyUsername] / [proxyPassword] are the manual proxy's
  /// Basic auth credentials and may be empty.
  Future<void> configure({
    required ProxyMode mode,
    String proxyHost = '',
    int proxyPort = 0,
    SpotifyGateway gateway = const SpotifyGateway(),
    String proxyUsername = '',
    String proxyPassword = '',
  }) {
    final changed =
        _gatewaySettings != gateway ||
        _mode != mode ||
        _manual?.toString() !=
            (proxyPort > 0 ? '$proxyHost:$proxyPort' : null) ||
        _manualUsername != proxyUsername ||
        _manualPassword != proxyPassword;
    if (changed) {
      _generation++;
      _countryCheck = null;
      gatewayChecking = false;
      gatewayLookupFailed = false;
      _autoRoutes.clear();
    }
    // The stored manual choice is not overwritten by an automatic decision.
    final enabled = gateway.automatic && _configured
        ? this.gateway.enabled
        : gateway.enabled;
    _configured = true;
    _gatewaySettings = gateway;
    this.gateway = gateway.copyWith(enabled: enabled);
    _mode = mode;
    _manual = proxyPort > 0
        ? ProxyEndpoint.tryParse('$proxyHost:$proxyPort')
        : null;
    _manualUsername = proxyUsername;
    _manualPassword = proxyPassword;
    _gatewayChanges.add(null);
    return () async {
      if (_mode == ProxyMode.system) await refreshSystem();
      if (changed) await refreshGatewayCountry();
    }();
  }

  /// Recheck on startup, network change, resume and a periodic timer.
  /// Failed/obsolete lookups never change the last effective route.
  Future<void> refreshGatewayCountry({bool networkChanged = false}) {
    if (!_gatewaySettings.automatic || !_gatewaySettings.isValid) {
      return Future.value();
    }
    if (networkChanged) {
      _generation++;
      _countryCheck = null;
    }
    final generation = _generation;
    // Defer execution so even an immediately throwing reader clears the future.
    return _countryCheck ??= Future<void>(() => _checkCountry(generation));
  }

  Future<void> _checkCountry(int generation) async {
    if (generation != _generation) return;
    gatewayChecking = true;
    _gatewayChanges.add(null);
    try {
      if (_mode == ProxyMode.system) await refreshSystem();
      final country = await (_countryReader?.call() ?? _readCountry()).timeout(
        const Duration(seconds: 8),
      );
      if (!RegExp(r'^[A-Z]{2}$').hasMatch(country) || country == 'XX') {
        throw const FormatException('Invalid country');
      }
      if (generation != _generation) return;
      final enabled = _gatewaySettings.enabledForCountry(country);
      gatewayCountry = country;
      gatewayLookupFailed = false;
      gateway = _gatewaySettings.copyWith(enabled: enabled);
    } catch (e) {
      debugPrint('[Proxy] 地区检测失败: $e');
      if (generation == _generation) gatewayLookupFailed = true;
    } finally {
      if (generation == _generation) {
        gatewayChecking = false;
        _countryCheck = null;
        _gatewayChanges.add(null);
      }
    }
  }

  static String countryFromTrace(String trace) {
    final matches = RegExp(
      r'^loc=([A-Z]{2})\r?$',
      multiLine: true,
    ).allMatches(trace).toList();
    if (matches.length != 1 || matches.single.group(1) == 'XX') {
      throw const FormatException('Missing or invalid trace country');
    }
    return matches.single.group(1)!;
  }

  Future<String> _readCountry() async {
    // Bypass the Spotify gateway while honoring the selected forward proxy.
    final client = HttpClient()
      ..findProxy = findProxy
      ..userAgent = SpotifyAuthConstants.webUserAgent;
    client.connectionTimeout = const Duration(seconds: 8);
    try {
      return await (() async {
        final request = await client.getUrl(
          Uri.parse('https://cloudflare.com/cdn-cgi/trace'),
        );
        request.followRedirects = false;
        final response = await request.close();
        if (response.statusCode != HttpStatus.ok) {
          throw const HttpException('Country lookup failed');
        }
        final bytes = <int>[];
        await for (final chunk in response) {
          bytes.addAll(chunk);
          if (bytes.length > 16384) {
            throw const FormatException('Trace too large');
          }
        }
        return countryFromTrace(utf8.decode(bytes));
      })().timeout(const Duration(seconds: 8));
    } finally {
      client.close(force: true);
    }
  }

  /// Re-reads the system proxy (concurrent calls are merged into one).
  Future<void> refreshSystem() => _refreshing ??= () async {
    try {
      _system = await _systemReader();
      _systemReadAt = DateTime.now();
    } finally {
      _refreshing = null;
    }
  }();

  /// Quickly probes the current egress country code (no connection pool
  /// caching, so it reflects the new egress right after a proxy toggle).
  Future<String?> probeCurrentCountry() async {
    if (_mode == ProxyMode.system) await refreshSystem();
    final client = HttpClient()
      ..findProxy = findProxy
      ..userAgent = SpotifyAuthConstants.webUserAgent
      ..idleTimeout = Duration.zero
      ..connectionTimeout = const Duration(seconds: 3);
    const urls = [
      'https://www.cloudflare.com/cdn-cgi/trace',
      'https://cloudflare.com/cdn-cgi/trace',
      'https://1.1.1.1/cdn-cgi/trace',
    ];
    try {
      for (final url in urls) {
        try {
          final req = await client
              .getUrl(Uri.parse(url))
              .timeout(const Duration(seconds: 3));
          req.followRedirects = false;
          final res = await req.close().timeout(const Duration(seconds: 3));
          if (res.statusCode == HttpStatus.ok) {
            final bytes = <int>[];
            await for (final chunk in res) {
              bytes.addAll(chunk);
              if (bytes.length > 4096) break;
            }
            final body = utf8.decode(bytes);
            final match = RegExp(
              r'^loc=([A-Za-z]{2})\s*$',
              multiLine: true,
            ).firstMatch(body);
            final code = match?.group(1)?.toUpperCase();
            if (code != null && code != 'XX') return code;
          }
        } catch (_) {}
      }
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// The proxy [uri] should go through (static config); null means direct.
  /// Automatic configuration (PAC / auto-detect) can't be evaluated
  /// synchronously; see [endpointForAsync].
  ProxyEndpoint? endpointFor(Uri uri) {
    final host = uri.host;
    if (_isLoopback(host) || isAlwaysDirect(host)) return null;
    switch (_mode) {
      case ProxyMode.none:
        return null;
      case ProxyMode.manual:
        return _manual;
      case ProxyMode.system:
        final readAt = _systemReadAt;
        if (readAt == null || DateTime.now().difference(readAt) > systemTtl) {
          unawaited(refreshSystem());
        }
        if (_system.bypasses(host)) return null;
        return (uri.scheme == 'http' || uri.scheme == 'ws'
                ? _system.http
                : _system.https) ??
            _system.socks;
    }
  }

  Future<String> Function(String url)? get _autoResolver =>
      autoProxyResolver ?? SystemProxyReader.windowsProxyResolver;

  /// Whether [ProxyHttpOverrides] must build its own tunnel (dart:io can't
  /// handle it): automatic configuration (PAC / auto-detect) and SOCKS5
  /// proxies. Decided synchronously before connecting (no native resolution).
  bool usesSelfTunnel(Uri uri) {
    final host = uri.host;
    if (_isLoopback(host) || isAlwaysDirect(host)) return false;
    if (_mode == ProxyMode.system && _system.autoProxy) {
      if (_autoResolver != null) return !_system.bypasses(host);
    }
    return endpointFor(uri)?.type == ProxyType.socks5;
  }

  /// Resolves the proxy per URI: when [uri] hits automatic configuration, PAC /
  /// auto-detect is evaluated via native WinHTTP (results cached per host);
  /// otherwise same as [endpointFor].
  Future<ProxyEndpoint?> endpointForAsync(Uri uri) async {
    final host = uri.host;
    if (_isLoopback(host) || isAlwaysDirect(host)) return null;
    if (_mode != ProxyMode.system || !_system.autoProxy) {
      return endpointFor(uri);
    }
    if (_system.bypasses(host)) return null;
    final resolver = _autoResolver;
    if (resolver == null) return endpointFor(uri);
    final now = DateTime.now();
    final cached = _autoRoutes[host];
    if (cached != null && now.difference(cached.at) < cached.ttl) {
      return cached.endpoint;
    }
    ProxyEndpoint? endpoint;
    Duration ttl = autoProxyTtl;
    try {
      endpoint = parseAutoProxyResult(await resolver(uri.toString()));
      if (endpoint == null) ttl = autoProxyFailureTtl;
    } catch (_) {
      // PAC evaluation failed: fall back to the static config (usually direct),
      // with a short cache so it retries soon
      endpoint = endpointFor(uri);
      ttl = autoProxyFailureTtl;
    }
    _autoRoutes[host] = (endpoint: endpoint, at: now, ttl: ttl);
    return endpoint;
  }

  /// WinHTTP / PAC proxy string: `host:port` or `http://host:port`, possibly
  /// with a `PROXY` / `SOCKS5` prefix, or a space / semicolon separated list;
  /// `DIRECT` entries are skipped, and all-direct returns null.
  static ProxyEndpoint? parseAutoProxyResult(String raw) {
    var type = ProxyType.http;
    for (final token in raw.split(RegExp(r'[;\s]+'))) {
      final t = token.trim();
      if (t.isEmpty) continue;
      final upper = t.toUpperCase();
      if (upper == 'DIRECT') continue;
      if (upper == 'PROXY' || upper == 'HTTP' || upper == 'HTTPS') {
        type = ProxyType.http;
        continue;
      }
      if (upper == 'SOCKS' || upper == 'SOCKS5' || upper == 'SOCKS4') {
        type = ProxyType.socks5;
        continue;
      }
      final parsed = ProxyEndpoint.tryParse(t);
      if (parsed != null) {
        return ProxyEndpoint(parsed.host, parsed.port, type: type);
      }
    }
    return null;
  }

  /// For HTTPS / WSS through a manual proxy that needs auth, the
  /// connectionFactory installed by [ProxyHttpOverrides] builds its own
  /// CONNECT tunnel, and dart:io just sees a direct connection ([findProxy]
  /// returns DIRECT).
  ///
  /// Credentials can't be handed to dart:io: whether via
  /// `PROXY user:pass@…` or addProxyCredentials, it also adds
  /// Proxy-Authorization to requests **inside** the tunnel sent to the target
  /// server, which leaks the proxy password to third parties like Spotify and
  /// NetEase. With our own tunnel, credentials only appear on the CONNECT sent
  /// to the proxy.
  bool tunnelsSecure(Uri uri) =>
      _mode == ProxyMode.manual &&
      manualHasCredentials &&
      (uri.isScheme('https') || uri.isScheme('wss')) &&
      endpointFor(uri)?.type == ProxyType.http;

  /// Used by [HttpClient.findProxy]; must match the connectionFactory of
  /// [ProxyHttpOverrides]: HTTPS needing auth, SOCKS and automatic
  /// configuration (PAC) return DIRECT here, and [ProxyHttpOverrides] actually
  /// resolves them asynchronously and builds its own tunnel (see
  /// [usesSelfTunnel] / [tunnelsSecure]).
  String findProxy(Uri uri) {
    if (usesSelfTunnel(uri)) return 'DIRECT';
    final endpoint = endpointFor(uri);
    if (endpoint == null ||
        endpoint.type != ProxyType.http ||
        tunnelsSecure(uri)) {
      return 'DIRECT';
    }
    // Plain HTTP through an authenticating proxy: credentials are embedded in
    // the proxy string (`PROXY user:pass@host:port`), and dart:io sends
    // Proxy-Authorization with the request. Plain requests are sent to the
    // proxy anyway, which consumes this hop-by-hop header, so it never reaches
    // the target; it also saves a 407 challenge round trip per request.
    // authenticateProxy + addProxyCredentials aren't used: dart:io's Basic
    // proxy credentials never get the used flag set, so with a wrong password
    // 407 → automatic retry loops forever (measured 28,000 requests in 5 s);
    // with embedded credentials a wrong password makes the proxy return 407,
    // and the error goes straight to the caller, clear and traceable.
    if (_mode == ProxyMode.manual &&
        manualHasCredentials &&
        _embeddableInProxyString(_manualUsername, _manualPassword)) {
      return 'PROXY $_manualUsername:$_manualPassword@$endpoint';
    }
    return 'PROXY $endpoint';
  }

  /// Whether a username can be used for Basic auth: per RFC 7617 it can't
  /// contain `:` (the separator between username and password).
  static bool isValidUsername(String user) => !user.contains(':');

  /// Whether credentials can be embedded losslessly in the findProxy proxy
  /// string (only affects plain HTTP; HTTPS uses our own tunnel, where any
  /// character works).
  ///
  /// Per dart:io's parsing: the string is split on `;`, everything before the
  /// last `@` is the identity, split into username and password at the first
  /// `:`, each trimmed, and neither may be empty. If that fails, plain HTTP
  /// degrades to no credentials; HTTPS / WSS still carry the raw credentials
  /// over our own CONNECT tunnel.
  static bool _embeddableInProxyString(String user, String pass) {
    bool clean(String s) =>
        s.isNotEmpty &&
        s.trim() == s &&
        !s.contains(';') &&
        !s.contains(RegExp(r'[\x00-\x1f\x7f]'));
    return clean(user) && clean(pass) && isValidUsername(user);
  }

  static bool _isLoopback(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h == '::1' || h == '[::1]') return true;
    return InternetAddress.tryParse(h)?.isLoopback ?? false;
  }
}

/// Makes every [HttpClient] in the process (package:http, WebSocket) route via
/// [NetworkProxy].
class ProxyHttpOverrides extends HttpOverrides {
  final NetworkProxy proxy;

  ProxyHttpOverrides(this.proxy);

  /// Upper limit for our own tunnel (CONNECT plus TLS handshake) when the
  /// client has no connectionTimeout set.
  static const Duration tunnelTimeout = Duration(seconds: 30);

  /// Call before creating any network client.
  static void install(NetworkProxy proxy) =>
      HttpOverrides.global = ProxyHttpOverrides(proxy);

  /// Logging hook for certificate verification failures (doesn't change the
  /// verdict; only helps find what's intercepting). Pure Dart files can't
  /// import Flutter's debugPrint, so main injects it.
  static void Function(String message)? certificateRejectionLogger;

  /// Follow-up after a certificate is rejected (on Windows, asks the system to
  /// fetch missing root certificates); doesn't change this handshake's
  /// outcome. Injected by main.
  static void Function(X509Certificate certificate)?
  certificateRejectionHandler;

  /// Logs the rejected peer certificate; always returns false (the certificate
  /// is still rejected).
  static bool _logRejectedCertificate(
    X509Certificate certificate,
    String host,
    int port,
  ) {
    final log = certificateRejectionLogger;
    if (log != null) {
      final sha1 = certificate.sha1
          .map((b) => b.toRadixString(16).padLeft(2, '0'))
          .join();
      log(
        '[TLS] 证书验证失败 $host:$port：subject="${certificate.subject}" '
        'issuer="${certificate.issuer}" sha1=$sha1',
      );
    }
    certificateRejectionHandler?.call(certificate);
    return false;
  }

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    // Default the UA to the current platform's browser UA so dart:io doesn't
    // leak "Dart/3.x (dart:io)".
    client.userAgent = SpotifyAuthConstants.webUserAgent;
    // Log only, don't change the verdict: the certificate is still rejected,
    // and the log shows which CA is intercepting.
    // Connections with our own TLS (direct / own tunnel) pass the same callback
    // separately below and don't go through here.
    client.badCertificateCallback = _logRejectedCertificate;
    return GatewayHttpClient(
      client
        ..findProxy = proxy.findProxy
        ..connectionFactory = (uri, proxyHost, proxyPort) =>
            _connect(client, context, uri, proxyHost, proxyPort),
      () => proxy.gateway,
    );
  }

  /// Once a connectionFactory is installed, dart:io no longer connects by
  /// itself, so the other cases connect the way it would have:
  /// - via proxy (dart:io sends CONNECT / plain proxy requests itself): only
  ///   connect to the proxy;
  /// - direct: plain TCP, with TLS for HTTPS done here (using the client's
  ///   SecurityContext, like dart:io's default path);
  /// - [NetworkProxy.tunnelsSecure] / SOCKS / automatic configuration (PAC):
  ///   build our own tunnel via [ProxyTunnel] first, then do TLS over it.
  Future<ConnectionTask<Socket>> _connect(
    HttpClient client,
    SecurityContext? context,
    Uri uri,
    String? proxyHost,
    int? proxyPort,
  ) async {
    // findProxy reports DIRECT for SOCKS / PAC; this async resolution is the
    // actual routing
    if (proxy.usesSelfTunnel(uri)) {
      final endpoint = await proxy.endpointForAsync(uri);
      if (endpoint == null) return _directConnect(uri, context);
      return _tunnelConnect(endpoint, uri, context, client);
    }
    if (proxyHost != null && proxyPort != null) {
      return Socket.startConnect(proxyHost, proxyPort);
    }
    if (proxy.tunnelsSecure(uri)) {
      return _tunnelConnect(proxy.endpointFor(uri), uri, context, client);
    }
    return _directConnect(uri, context);
  }

  Future<ConnectionTask<Socket>> _directConnect(
    Uri uri,
    SecurityContext? context,
  ) {
    final secure = uri.isScheme('https') || uri.isScheme('wss');
    final host = uri.host;
    final port = uri.hasPort ? uri.port : (secure ? 443 : 80);
    if (!secure) return Socket.startConnect(host, port);
    return SecureSocket.startConnect(
      host,
      port,
      context: context,
      onBadCertificate: (cert) => _logRejectedCertificate(cert, host, port),
    );
  }

  Future<ConnectionTask<Socket>> _tunnelConnect(
    ProxyEndpoint? endpoint,
    Uri uri,
    SecurityContext? context,
    HttpClient client,
  ) async {
    final secure = uri.isScheme('https') || uri.isScheme('wss');
    if (!secure) {
      // Our own tunnel can only forward transparently; plain HTTP needs
      // absolute-form addresses, which dart:io can't do through a SOCKS/PAC
      // proxy
      throw const SocketException(
        'Plain HTTP through a SOCKS / PAC proxy is not supported',
      );
    }
    final host = uri.host;
    final port = uri.hasPort ? uri.port : 443;
    TunnelSocket? tunnelSocket;
    Socket? bridgeClient;
    var cancelled = false;
    final socket = () async {
      final tunnel = await ProxyTunnel.connect(
        host,
        port,
        timeout: client.connectionTimeout ?? tunnelTimeout,
        proxy: proxy,
        endpoint: endpoint,
        useGateway: false,
      );
      tunnelSocket = tunnel.socket;
      if (cancelled) {
        tunnel.socket.destroy();
        throw const SocketException('Connection cancelled');
      }
      // ProxyTunnel already called listen() on the underlying Socket for the
      // handshake, so it can't go straight to SecureSocket.secure; relay it
      // through a local loopback peer so SecureSocket gets a raw Socket that
      // hasn't been listened to.
      final bridge = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final acceptedFuture = bridge.first.whenComplete(bridge.close);
      final clientSocket = await Socket.connect(
        InternetAddress.loopbackIPv4,
        bridge.port,
      );
      bridgeClient = clientSocket;
      final accepted = await acceptedFuture;
      if (cancelled) {
        clientSocket.destroy();
        accepted.destroy();
        tunnel.socket.destroy();
        throw const SocketException('Connection cancelled');
      }
      tunnel.input.listen(
        accepted.add,
        onError: (_) => accepted.destroy(),
        onDone: () => unawaited(accepted.close().catchError((_) {})),
        cancelOnError: true,
      );
      accepted.listen(
        tunnel.socket.add,
        onError: (_) => tunnel.socket.destroy(),
        onDone: () => unawaited(
          (tunnel.socket.tcpSocket?.close() ??
                  Future<void>.sync(tunnel.socket.destroy))
              .catchError((_) {}),
        ),
        cancelOnError: true,
      );
      return SecureSocket.secure(
        clientSocket,
        host: host,
        context: context,
        onBadCertificate: (cert) => _logRejectedCertificate(cert, host, port),
      );
    }();
    return ConnectionTask.fromSocket(socket, () {
      cancelled = true;
      bridgeClient?.destroy();
      tunnelSocket?.destroy();
    });
  }
}
