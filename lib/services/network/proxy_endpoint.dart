/// Proxy protocol: HTTP proxy (usable directly by dart:io) or SOCKS5 (handshake
/// done by [ProxyTunnel]).
enum ProxyType { http, socks5 }

/// HTTP / SOCKS5 proxy address (host + port + protocol).
///
/// Stays pure Dart (no Flutter): the CLI probe goes online via
/// network_proxy → this file.
class ProxyEndpoint {
  final String host;
  final int port;
  final ProxyType type;

  const ProxyEndpoint(this.host, this.port, {this.type = ProxyType.http});

  /// Leniently parses "host:port", "http://host:port/", "socks5://host:port",
  /// "[::1]:port"; returns null when invalid. With a scheme, the scheme decides
  /// the protocol (HTTP by default). Doesn't use [Uri], which drops 80 for http
  /// and 443 for https as default ports.
  static ProxyEndpoint? tryParse(String raw) {
    var s = raw.trim();
    var type = ProxyType.http;
    final scheme = s.indexOf('://');
    if (scheme >= 0) {
      final name = s.substring(0, scheme).trim().toLowerCase();
      if (name == 'socks' || name == 'socks5') type = ProxyType.socks5;
      s = s.substring(scheme + 3);
    }
    final slash = s.indexOf('/');
    if (slash >= 0) s = s.substring(0, slash);
    final m = RegExp(
      r'^(?:\[([^\]]+)\]|([^:\s\[\]]+)):(\d{1,5})$',
    ).firstMatch(s);
    if (m == null) return null;
    final port = int.parse(m.group(3)!);
    if (port <= 0 || port > 65535) return null;
    return ProxyEndpoint(m.group(1) ?? m.group(2)!, port, type: type);
  }

  /// The form HttpClient.findProxy expects (IPv6 needs brackets).
  @override
  String toString() => host.contains(':') ? '[$host]:$port' : '$host:$port';

  @override
  bool operator ==(Object other) =>
      other is ProxyEndpoint &&
      other.host == host &&
      other.port == port &&
      other.type == type;

  @override
  int get hashCode => Object.hash(host, port, type);
}
