import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/app_preferences.dart';
import '../../../../models/proxy_mode.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/network/network_proxy.dart';
import '../../../../services/network/proxy_probe.dart';
import '../../../../services/storage/preferences_store.dart';
import '../../../widgets/flutify_progress.dart';
import '../widgets/gateway_settings.dart';
import '../widgets/proxy_auth_fields.dart';
import '../widgets/proxy_server_fields.dart';
import '../widgets/settings_menu_field.dart';
import '../widgets/settings_section.dart';

/// Network: proxy mode (system proxy / none / manual) + address and
/// authentication for the manual proxy + connection test.
///
/// - Changes take effect immediately: main listens to the preferences and
///   reconfigures the global [NetworkProxy], so all new connections follow the
///   new policy; the proxy password isn't stored in the preferences (it lives
///   in [PreferencesStore]), so the auth fields reconfigure directly on submit;
/// - In "System proxy" mode the system proxy currently detected is shown,
///   re-read each time the settings page opens;
/// - Without an injected [NetworkProxy] (tests) only the mode and manual
///   address are shown; the system isn't probed and no test is offered.
class NetworkSection extends StatefulWidget {
  const NetworkSection({super.key});

  @override
  State<NetworkSection> createState() => _NetworkSectionState();
}

enum _ProbeState { idle, running, ok, failed }

class _NetworkSectionState extends State<NetworkSection> {
  NetworkProxy? _proxy;
  PreferencesStore? _storage;
  late final PreferencesProvider _prefs;
  _ProbeState _probe = _ProbeState.idle;
  String _probeDetail = '';

  /// Keeps a stale test result from overwriting a new test started after
  /// switching modes.
  int _probeToken = 0;

  @override
  void initState() {
    super.initState();
    _proxy = Provider.of<NetworkProxy?>(context, listen: false);
    _storage = Provider.of<PreferencesStore?>(context, listen: false);
    _prefs = context.read<PreferencesProvider>();
    if (context.read<PreferencesProvider>().prefs.proxyMode ==
        ProxyMode.system) {
      _refreshSystem();
    }
  }

  void _refreshSystem() {
    _proxy?.refreshSystem().then((_) {
      if (mounted) setState(() {});
    });
  }

  void _update(AppPreferences next) {
    final provider = context.read<PreferencesProvider>();
    provider.update(next);
    setState(() {
      _probe = _ProbeState.idle;
      _probeToken++;
    });
  }

  void _setMode(ProxyMode mode) {
    final provider = context.read<PreferencesProvider>();
    _update(provider.prefs.copyWith(proxyMode: mode));
    if (mode == ProxyMode.system) _refreshSystem();
  }

  /// Auth changes take effect immediately: the username goes through the
  /// preferences (main's listener reconfigures), and once the password is saved
  /// this reconfigures directly (the password isn't in the preferences JSON, so
  /// the listener's fingerprint can't see password changes).
  ///
  /// When leaving the settings page, [ProxyAuthFields] submits pending changes
  /// after this page has been unmounted, so this can't rely on context: it uses
  /// the Provider obtained in initState, and only calls setState while still
  /// mounted.
  void _applyAuth(String username, String password) {
    final storage = _storage;
    storage?.setProxyPassword(password);
    final provider = _prefs;
    if (provider.prefs.proxyUsername != username) {
      provider.update(provider.prefs.copyWith(proxyUsername: username));
    }
    final proxy = _proxy;
    if (proxy != null) unawaited(_reapply(proxy, provider.prefs));
    if (!mounted) return;
    setState(() {
      _probe = _ProbeState.idle;
      _probeToken++;
    });
  }

  /// Reconfigures the global proxy from the current preferences + the stored
  /// password.
  Future<void> _reapply(NetworkProxy proxy, AppPreferences prefs) =>
      proxy.configure(
        mode: prefs.proxyMode,
        proxyHost: prefs.proxyHost,
        proxyPort: prefs.proxyPort,
        gateway: prefs.gateway,
        proxyUsername: prefs.proxyUsername,
        proxyPassword: _storage?.proxyPassword ?? '',
      );

  Future<void> _runProbe() async {
    // First unfocus the manual address being edited so it gets submitted (the
    // focus callback fires on the next event loop turn), then test with the
    // latest configuration
    FocusManager.instance.primaryFocus?.unfocus();
    await Future<void>.delayed(Duration.zero);
    if (!mounted) return;
    final token = ++_probeToken;
    setState(() => _probe = _ProbeState.running);
    // Wait for just-submitted settings such as the manual address to take
    // effect (system mode re-reads the system proxy)
    final proxy = _proxy;
    if (proxy != null) {
      await _reapply(proxy, context.read<PreferencesProvider>().prefs);
    }
    try {
      final elapsed = await ProxyProbe.run();
      if (!mounted || token != _probeToken) return;
      setState(() {
        _probe = _ProbeState.ok;
        _probeDetail = '${elapsed.inMilliseconds}';
      });
    } catch (e) {
      if (!mounted || token != _probeToken) return;
      setState(() {
        _probe = _ProbeState.failed;
        _probeDetail = _describe(e);
      });
    }
  }

  /// A one-line summary of an error: strips the type prefix and truncates if
  /// too long.
  static String _describe(Object error) {
    if (error is TimeoutException) return 'timeout';
    var text = '$error'
        .split('\n')
        .first
        .replaceFirst(RegExp(r'^\w*Exception:\s*'), '');
    if (text.length > 90) text = '${text.substring(0, 90)}…';
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final provider = context.read<PreferencesProvider>();
    final (mode, host, port, username) = context
        .select<PreferencesProvider, (ProxyMode, String, int, String)>(
          (p) => (
            p.prefs.proxyMode,
            p.prefs.proxyHost,
            p.prefs.proxyPort,
            p.prefs.proxyUsername,
          ),
        );
    final proxy = _proxy;

    final String? subtitle = switch (mode) {
      ProxyMode.system =>
        proxy == null
            ? null
            : proxy.system.primary == null
            ? proxy.system.autoProxy
                  ? l10n.settingsProxySystemAuto
                  : l10n.settingsProxySystemEmpty
            : l10n.settingsProxySystemDetected('${proxy.system.primary}'),
      ProxyMode.none => l10n.settingsProxyNoneSubtitle,
      ProxyMode.manual => l10n.settingsProxyManualSubtitle,
    };

    return SettingsSection(
      title: l10n.settingsNetworkSection,
      footer: l10n.settingsProxyFootnote,
      children: [
        GatewaySettings(
          onChanged: () {
            setState(() {
              _probe = _ProbeState.idle;
              _probeToken++;
            });
          },
        ),
        SettingsTile(
          title: l10n.settingsProxy,
          subtitle: subtitle,
          below: SettingsMenuField<ProxyMode>(
            buttonKey: const ValueKey('proxy-mode'),
            semanticLabel: l10n.settingsProxy,
            icon: Icons.lan_rounded,
            value: mode,
            options: [
              SettingsMenuOption(
                value: ProxyMode.system,
                label: l10n.settingsProxySystem,
              ),
              SettingsMenuOption(
                value: ProxyMode.none,
                label: l10n.settingsProxyNone,
              ),
              SettingsMenuOption(
                value: ProxyMode.manual,
                label: l10n.settingsProxyManual,
              ),
            ],
            onChanged: _setMode,
          ),
        ),
        if (mode == ProxyMode.manual) ...[
          SettingsTile(
            title: l10n.settingsProxyServer,
            below: ProxyServerFields(
              host: host,
              port: port,
              onApply: (h, p) =>
                  _update(provider.prefs.copyWith(proxyHost: h, proxyPort: p)),
            ),
          ),
          // The auth fields are optional: leave both blank when the proxy needs
          // no username / password
          SettingsTile(
            title: l10n.settingsProxyAuth,
            below: ProxyAuthFields(
              username: username,
              password: _storage?.proxyPassword ?? '',
              onApply: _applyAuth,
            ),
          ),
        ],
        if (proxy != null)
          SettingsTile(
            title: l10n.settingsProxyTest,
            subtitle: switch (_probe) {
              _ProbeState.idle => null,
              _ProbeState.running => l10n.settingsProxyTesting,
              _ProbeState.ok => l10n.settingsProxyTestOk(
                int.parse(_probeDetail),
              ),
              _ProbeState.failed => l10n.settingsProxyTestFailed(_probeDetail),
            },
            trailing: switch (_probe) {
              _ProbeState.running => const SizedBox.square(
                dimension: 20,
                child: FlutifySpinner(size: 20),
              ),
              _ProbeState.ok => Icon(
                Icons.check_circle_rounded,
                color: colorScheme.primary,
              ),
              _ProbeState.failed => Icon(
                Icons.error_rounded,
                color: colorScheme.error,
              ),
              _ProbeState.idle => Icon(
                Icons.network_check_rounded,
                color: colorScheme.onSurfaceVariant,
              ),
            },
            onTap: _probe == _ProbeState.running ? null : _runProbe,
          ),
      ],
    );
  }
}
