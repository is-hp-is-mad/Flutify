import 'proxy_endpoint.dart';
import 'system_proxy.dart';

/// Parses the system proxy snapshot returned by the macOS native channel.
///
/// The native side (macos/Runner/SystemProxyChannel.swift, MethodChannel
/// `flutify/system_proxy`) flattens the result of
/// `CFNetworkCopySystemProxySettings` into a map of simple types only
/// (Bool / Int / String / String arrays):
///
/// - `httpEnabled` / `httpHost` / `httpPort`: web proxy (HTTP);
/// - `httpsEnabled` / `httpsHost` / `httpsPort`: secure web proxy (HTTPS);
/// - `socksEnabled` / `socksHost` / `socksPort`: SOCKS proxy;
/// - `pacEnabled` / `pacUrl`: automatic proxy configuration (PAC);
/// - `exceptions`: array of host / domain rules that bypass the proxy;
/// - `excludeSimpleHostnames`: bypass host names without a dot (mapped to the
///   same `<local>` as Windows);
/// - `ftpPassive`: FTP passive mode (unrelated to this class; passed through to
///   the layer above for debugging).
///
/// Follows the same trade-offs as Windows ([SystemProxySettings.fromWindows]):
/// - when HTTPS has no proxy of its own, fall back to the HTTP proxy (same as
///   [SystemProxySettings.fromEnvironment]);
/// - SOCKS uses [ProxyTunnel]'s own handshake;
/// - PAC isn't supported yet and is treated as direct (tools like Clash
///   usually fill in HTTP/HTTPS too, so in practice nothing is affected).
///
/// Pure Dart with no Flutter dependency: the CLI probe (tool/) can reuse it,
/// and unit tests feed it maps directly.
SystemProxySettings systemProxySettingsFromMacOS(Map<dynamic, dynamic> map) {
  bool flag(String key) {
    final v = map[key];
    if (v is bool) return v;
    // A native NSNumber may be bridged as Int
    if (v is num) return v != 0;
    return false;
  }

  String host(String key) {
    final v = map[key];
    return v is String ? v.trim() : '';
  }

  int port(String key) {
    final v = map[key];
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim()) ?? 0;
    return 0;
  }

  ProxyEndpoint? endpoint(String enabledKey, String hostKey, String portKey) {
    if (!flag(enabledKey)) return null;
    final h = host(hostKey);
    final p = port(portKey);
    if (h.isEmpty || p <= 0 || p > 65535) return null;
    return ProxyEndpoint(h, p);
  }

  final http = endpoint('httpEnabled', 'httpHost', 'httpPort');
  final https = endpoint('httpsEnabled', 'httpsHost', 'httpsPort') ?? http;
  final socksEndpoint = endpoint('socksEnabled', 'socksHost', 'socksPort');
  final socks = socksEndpoint == null
      ? null
      : ProxyEndpoint(
          socksEndpoint.host,
          socksEndpoint.port,
          type: ProxyType.socks5,
        );

  final bypass = <String>[];
  final exceptions = map['exceptions'];
  if (exceptions is List) {
    for (final item in exceptions) {
      if (item is String && item.trim().isNotEmpty) bypass.add(item);
    }
  }
  if (flag('excludeSimpleHostnames')) bypass.add('<local>');

  return SystemProxySettings(
    http: http,
    https: https,
    socks: socks,
    bypass: bypass,
  );
}
