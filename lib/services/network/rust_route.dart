import '../../core/rust_core.dart';
import '../../models/proxy_mode.dart';
import '../../src/rust/api/net_config.dart' as rust;
import 'network_proxy.dart';
import 'proxy_endpoint.dart';

/// The route a request should take in the Rust network stack (HTTP/2, audio
/// downloads, WebSocket).
class RustRoute {
  /// Proxy address: `''` for direct, otherwise
  /// `http://[user:pass@]host:port` / `socks5h://host:port`.
  final String proxy;

  /// The address actually connected to: the original address without the
  /// gateway; with the gateway, the address rewritten by
  /// [SpotifyGateway.route].
  final Uri url;

  /// Extra request headers to add (the gateway credentials when using the
  /// gateway).
  final Map<String, String> headers;

  const RustRoute({
    required this.proxy,
    required this.url,
    this.headers = const {},
  });

  bool get viaGateway => headers.isNotEmpty;

  /// Merges [headers] with this route's extra headers (this route wins on the
  /// same name, compared case-insensitively).
  Map<String, String> mergeHeaders(Map<String, String> headers) {
    if (this.headers.isEmpty) return headers;
    final overridden = {for (final k in this.headers.keys) k.toLowerCase()};
    return {
      for (final e in headers.entries)
        if (!overridden.contains(e.key.toLowerCase())) e.key: e.value,
      ...this.headers,
    };
  }
}

/// The route for handing [url] to Rust; null means hand it to the Dart network
/// layer (invalid gateway config, etc.).
///
/// Routing (system proxy, PAC evaluation, manual proxy, bypass list) is still
/// done by [NetworkProxy]; Rust only connects according to the result.
/// The gateway matches the Dart side ([GatewayHttpClient]): the address is
/// rewritten by [SpotifyGateway.route], gateway headers are added, and the
/// proxy is chosen for the **gateway host**. Rust doesn't follow redirects
/// automatically, so gateway credentials aren't carried to other servers;
/// requests that need redirects followed are handed back to Dart by the
/// caller (which resolves relative to the original address and re-routes
/// through the gateway).
Future<RustRoute?> rustRouteFor(Uri url, {NetworkProxy? proxy}) async {
  final p = proxy ?? NetworkProxy.instance;
  final Uri target;
  try {
    target = p.gateway.route(url);
  } on FormatException {
    return null;
  }
  final viaGateway = target != url;
  final endpoint = await p.endpointForAsync(target);
  return RustRoute(
    proxy: endpoint == null ? '' : _proxyUrl(p, endpoint),
    url: target,
    headers: viaGateway ? p.gateway.headers : const {},
  );
}

String _proxyUrl(NetworkProxy p, ProxyEndpoint endpoint) {
  final scheme = endpoint.type == ProxyType.socks5 ? 'socks5h' : 'http';
  final host = endpoint.host.contains(':')
      ? '[${endpoint.host}]'
      : endpoint.host;
  // Only the manual proxy carries credentials (system proxy / PAC don't
  // provide a username and password)
  var auth = '';
  if (p.mode == ProxyMode.manual && p.manualHasCredentials) {
    auth =
        '${Uri.encodeComponent(p.manualUsername)}:${Uri.encodeComponent(p.manualPassword)}@';
  }
  return '$scheme://$auth$host:${endpoint.port}';
}

/// The Rust global network config for the current network settings (proxy for
/// Spotify hosts + self-hosted gateway).
///
/// Connections that Rust routes itself (the long-lived AP connection, session
/// token renewal) connect by it: with the gateway enabled, the AP goes through
/// the `wss://网关/__tunnel/{host}:{port}` tunnel, and the gateway host is
/// reached via [RustNetConfig.gatewayProxy].
/// Throws [StateError] when the gateway is enabled but misconfigured (same as
/// [SpotifyGateway.route] on the Dart side; never silently goes direct).
Future<rust.RustNetConfig> rustNetConfigFor({NetworkProxy? proxy}) async {
  final p = proxy ?? NetworkProxy.instance;
  final spotify = await p.endpointForAsync(
    Uri.parse('https://apresolve.spotify.com/'),
  );
  final gateway = p.gateway;
  var gatewayBase = '';
  var gatewayProxy = '';
  if (gateway.enabled) {
    final base = gateway.base;
    if (base == null || !gateway.isValid) {
      throw StateError('自建网关配置无效');
    }
    gatewayBase = base.toString();
    final endpoint = await p.endpointForAsync(base);
    gatewayProxy = endpoint == null ? '' : _proxyUrl(p, endpoint);
  }
  return rust.RustNetConfig(
    proxy: spotify == null ? '' : _proxyUrl(p, spotify),
    gatewayBase: gatewayBase,
    gatewayUsername: gateway.enabled ? gateway.username : '',
    gatewayPassword: gateway.enabled ? gateway.password : '',
    gatewayProxy: gatewayProxy,
  );
}

/// Pushes the current network settings to Rust (does nothing when the Rust
/// core isn't loaded). The proxy may change with system settings / PAC, so
/// call this before each long-lived connection Rust routes itself.
Future<void> pushRustNetConfig({NetworkProxy? proxy}) async {
  if (!RustCore.ready) return;
  rust.rustNetConfigure(config: await rustNetConfigFor(proxy: proxy));
}

String? _pushedFingerprint;
DateTime _pushedAt = DateTime.fromMillisecondsSinceEpoch(0);

/// Pushes to Rust again when network settings changed (including turning off
/// the gateway) or more than 1 minute has passed since the last push (system
/// proxy / PAC may have changed).
///
/// Rust's unified egress (`http_client::send`) rewrites requests by the pushed
/// gateway config; if nothing is pushed after the gateway is turned off, Rust
/// keeps sending requests to the gateway, so every request handed to Rust goes
/// through here first.
Future<void> pushRustNetConfigIfChanged({NetworkProxy? proxy}) async {
  if (!RustCore.ready) return;
  final p = proxy ?? NetworkProxy.instance;
  final g = p.gateway;
  final fingerprint = [
    p.mode.name,
    p.manual?.host,
    p.manual?.port,
    p.manualUsername,
    p.manualPassword.hashCode,
    g.enabled,
    g.baseUrl,
    g.username,
    g.password.hashCode,
  ].join('|');
  final now = DateTime.now();
  if (fingerprint == _pushedFingerprint &&
      now.difference(_pushedAt) < const Duration(minutes: 1)) {
    return;
  }
  await pushRustNetConfig(proxy: p);
  _pushedFingerprint = fingerprint;
  _pushedAt = now;
}
