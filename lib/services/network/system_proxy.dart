import 'dart:io';

import '../../core/platform/flutify_platform.dart';
import 'proxy_endpoint.dart';
import 'system_proxy_macos.dart';

/// Snapshot of the system proxy settings.
///
/// - Windows: the static part is read from "Settings → Network → Proxy →
///   Manual proxy setup" (registry `Internet Settings` ProxyEnable /
///   ProxyServer / ProxyOverride), which is what the "system proxy" switch in
///   Clash, v2rayN etc. writes; PAC / auto-detect is evaluated per URL via
///   native WinHTTP ([SystemProxyReader.windowsProxyResolver]), and SOCKS uses
///   ProxyTunnel's own handshake;
/// - macOS: GUI apps don't inherit shell environment variables, so the native
///   channel is preferred (CFNetworkCopySystemProxySettings, see
///   [SystemProxyReader.macOSSettingsReader]);
/// - Other platforms (and the fallback when the macOS channel is unavailable):
///   environment variables `https_proxy` / `http_proxy` / `no_proxy` (either
///   case).
class SystemProxySettings {
  /// Proxy for http:// requests.
  final ProxyEndpoint? http;

  /// Proxy for https:// requests and raw TCP tunnels.
  final ProxyEndpoint? https;

  /// SOCKS5 proxy (Windows registry `socks=…` / macOS SOCKS proxy): not
  /// supported by dart:io, so [ProxyTunnel] does its own handshake; http/https
  /// both fall back to it.
  final ProxyEndpoint? socks;

  /// The system has PAC / auto-detect enabled (Windows): static entries may be
  /// incomplete and need per-URL evaluation via native WinHTTP (see
  /// [SystemProxyReader.windowsProxyResolver]).
  final bool autoProxy;

  /// Host rules that bypass the proxy (`*.example.com`, `10.*`; `<local>`
  /// means intranet host names without a dot).
  final List<String> bypass;

  const SystemProxySettings({
    this.http,
    this.https,
    this.socks,
    this.autoProxy = false,
    this.bypass = const [],
  });

  static const SystemProxySettings none = SystemProxySettings();

  bool get isEmpty => http == null && https == null && socks == null;

  /// For display: prefers the https proxy.
  ProxyEndpoint? get primary => https ?? http ?? socks;

  /// Whether [host] matches a bypass rule.
  bool bypasses(String host) {
    final h = host.toLowerCase();
    for (final raw in bypass) {
      final rule = raw.trim().toLowerCase();
      if (rule.isEmpty) continue;
      if (rule == '<local>') {
        if (!h.contains('.')) return true;
        continue;
      }
      // CIDR ranges (macOS default 169.254/16, 192.168.0.0/16 written by Clash,
      // etc.)
      final cidr = _Ipv4Cidr.tryParse(rule);
      if (cidr != null) {
        if (cidr.contains(h)) return true;
        continue;
      }
      // Common environment variable form ".example.com": matches the domain
      // itself and its subdomains
      final pattern = rule.startsWith('.') ? '*$rule' : rule;
      final regex = RegExp(
        '^${RegExp.escape(pattern).replaceAll(r'\*', '.*')}\$',
      );
      if (regex.hasMatch(h) ||
          (rule.startsWith('.') && h == rule.substring(1))) {
        return true;
      }
    }
    return false;
  }

  /// Parses Windows ProxyServer: `host:port` (all protocols) or
  /// `http=h:p;https=h:p;socks=h:p`. SOCKS uses [ProxyTunnel]'s own handshake
  /// (dart:io's HttpClient only supports HTTP proxies).
  static SystemProxySettings fromWindows({
    required bool enabled,
    required String server,
    String override = '',
  }) {
    if (!enabled || server.trim().isEmpty) return none;
    ProxyEndpoint? http;
    ProxyEndpoint? https;
    ProxyEndpoint? socks;
    if (server.contains('=')) {
      for (final part in server.split(';')) {
        final i = part.indexOf('=');
        if (i < 0) continue;
        final scheme = part.substring(0, i).trim().toLowerCase();
        final endpoint = ProxyEndpoint.tryParse(part.substring(i + 1));
        if (scheme == 'http') http = endpoint;
        if (scheme == 'https') https = endpoint;
        if ((scheme == 'socks' || scheme == 'socks5') && endpoint != null) {
          socks = ProxyEndpoint(
            endpoint.host,
            endpoint.port,
            type: ProxyType.socks5,
          );
        }
      }
    } else {
      http = https = ProxyEndpoint.tryParse(server);
    }
    return SystemProxySettings(
      http: http,
      https: https ?? http,
      socks: socks,
      bypass: override.split(';'),
    );
  }

  static SystemProxySettings fromEnvironment(Map<String, String> env) {
    String? read(String name) => env[name] ?? env[name.toUpperCase()];
    final http = ProxyEndpoint.tryParse(read('http_proxy') ?? '');
    final https = ProxyEndpoint.tryParse(read('https_proxy') ?? '') ?? http;
    return SystemProxySettings(
      http: http,
      https: https,
      bypass: (read('no_proxy') ?? '').split(','),
    );
  }
}

/// Reads the current system proxy. Read failures (no permission, command
/// unavailable) are treated as "no system proxy set".
class SystemProxyReader {
  SystemProxyReader._();

  static const String _registryKey =
      r'HKCU\Software\Microsoft\Windows\CurrentVersion\Internet Settings';

  /// Source of system proxy snapshots via the macOS native channel
  /// (MethodChannel `flutify/system_proxy`).
  ///
  /// Keeps this file pure Dart (the CLI probe reuses it via network_proxy); the
  /// Flutter side injects it at startup (installMacOSSystemProxyReader in
  /// `system_proxy_channel.dart`). It's null in pure Dart environments, where
  /// macOS just uses the environment variable fallback in [read].
  static Future<Map<dynamic, dynamic>?> Function()? macOSSettingsReader;

  /// Windows automatic configuration (PAC / auto-detect) detection (injected by
  /// the native channel; see installWindowsSystemProxyReader in
  /// `system_proxy_channel.dart`).
  static Future<bool> Function()? windowsAutoProxyReader;

  /// Proxy string returned by Windows per-URL PAC / auto-detect evaluation
  /// (injected by the native channel); empty means direct. Only called when
  /// [windowsAutoProxyReader] is true.
  static Future<String> Function(String url)? windowsProxyResolver;

  /// Flutter side injects it at startup (installOhosSystemProxyReader in
  /// `system_proxy_channel.dart`). Returns `{host, port, exclusionList}` from
  /// `@ohos.net.connection` (`getDefaultHttpProxy`), or null when unavailable.
  static Future<Map<dynamic, dynamic>?> Function()? ohosSettingsReader;

  /// Parses the map returned by `SystemProxyPlugin.ets` (`host`, `port`,
  /// `exclusionList`).
  static SystemProxySettings fromOhos(Map<dynamic, dynamic> map) {
    final host = (map['host'] as String?)?.trim() ?? '';
    final rawPort = map['port'];
    final port = rawPort is int
        ? rawPort
        : (rawPort is num ? rawPort.toInt() : int.tryParse('$rawPort') ?? 0);
    if (host.isEmpty || port <= 0) return SystemProxySettings.none;
    final endpoint = ProxyEndpoint(host, port);
    final rawExclusions = map['exclusionList'];
    final bypass = <String>[
      if (rawExclusions is Iterable)
        for (final item in rawExclusions)
          if (item is String && item.trim().isNotEmpty) item.trim(),
    ];
    return SystemProxySettings(http: endpoint, https: endpoint, bypass: bypass);
  }

  static Future<SystemProxySettings> read() async {
    if (Platform.isWindows) {
      var settings = SystemProxySettings.none;
      try {
        final result = await Process.run('reg', [
          'query',
          _registryKey,
        ]).timeout(const Duration(seconds: 2));
        if (result.exitCode == 0) {
          settings = parseRegQuery(result.stdout as String);
        }
      } catch (_) {
        // If the registry can't be read, treat it as "no static proxy";
        // automatic configuration is still probed separately
      }
      final autoReader = windowsAutoProxyReader;
      if (autoReader != null) {
        try {
          if (await autoReader()) {
            return SystemProxySettings(
              http: settings.http,
              https: settings.https,
              socks: settings.socks,
              bypass: settings.bypass,
              autoProxy: true,
            );
          }
        } catch (_) {}
      }
      return settings;
    }
    if (Platform.isMacOS) {
      // Native channel not wired / timed out / failed: fall back to environment
      // variables (still works when launched from the command line during
      // development)
      final reader = macOSSettingsReader;
      if (reader != null) {
        try {
          final map = await reader().timeout(const Duration(seconds: 2));
          if (map != null) return systemProxySettingsFromMacOS(map);
        } catch (_) {
          // Fall through to environment variables
        }
      }
    }
    if (FlutifyPlatform.isOhos) {
      final reader = ohosSettingsReader;
      if (reader != null) {
        try {
          final map = await reader().timeout(const Duration(seconds: 2));
          if (map != null) return fromOhos(map);
        } catch (_) {
          // Fall through to environment variables
        }
      }
    }
    return SystemProxySettings.fromEnvironment(Platform.environment);
  }

  /// `reg query` output: each line is "    name    type    value".
  static SystemProxySettings parseRegQuery(String output) {
    final values = <String, String>{};
    for (final line in output.split(RegExp(r'\r?\n'))) {
      final m = RegExp(r'^\s+(\S+)\s+REG_\w+\s+(.*)$').firstMatch(line);
      if (m != null) values[m.group(1)!] = m.group(2)!.trim();
    }
    final enable = values['ProxyEnable'] ?? '0x0';
    return SystemProxySettings.fromWindows(
      enabled: int.tryParse(enable.replaceFirst('0x', ''), radix: 16) == 1,
      server: values['ProxyServer'] ?? '',
      override: values['ProxyOverride'] ?? '',
    );
  }
}

/// IPv4 range rule: `a.b.c.d/n`, plus the abbreviated `169.254/16` form from
/// the macOS exceptions list (missing octets are filled with 0).
class _Ipv4Cidr {
  final int network;
  final int mask;

  const _Ipv4Cidr(this.network, this.mask);

  static _Ipv4Cidr? tryParse(String rule) {
    final slash = rule.indexOf('/');
    if (slash < 0) return null;
    final bits = int.tryParse(rule.substring(slash + 1));
    final address = _parse(rule.substring(0, slash), allowShort: true);
    if (bits == null || bits < 0 || bits > 32 || address == null) return null;
    final mask = bits == 0 ? 0 : (0xFFFFFFFF << (32 - bits)) & 0xFFFFFFFF;
    return _Ipv4Cidr(address & mask, mask);
  }

  bool contains(String host) {
    final address = _parse(host, allowShort: false);
    return address != null && (address & mask) == network;
  }

  static int? _parse(String text, {required bool allowShort}) {
    final parts = text.split('.');
    if (parts.isEmpty ||
        parts.length > 4 ||
        (!allowShort && parts.length != 4)) {
      return null;
    }
    var value = 0;
    for (var i = 0; i < 4; i++) {
      final octet = i < parts.length ? int.tryParse(parts[i]) : 0;
      if (octet == null || octet < 0 || octet > 255) return null;
      value = (value << 8) | octet;
    }
    return value;
  }
}
