import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/utils/local_device_name.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/app_preferences.dart';
import '../../../../providers/connect_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/connect/receiver/connect_receiver.dart';
import '../widgets/device_name_field.dart';
import '../widgets/settings_section.dart';
import '../widgets/settings_slider_tile.dart';

/// Spotify Connect: master switch + sync playback state on startup + remote
/// lyrics lead time.
///
/// Turning it off disconnects immediately (playback on other devices is no
/// longer shown and the playback bar returns to local mode); turning it back on
/// reconnects immediately. The lead time only affects lyric line changes, not
/// the progress bar: the remote position is extrapolated from server snapshots,
/// and network latency makes the lyrics lag slightly.
class ConnectSection extends StatelessWidget {
  const ConnectSection({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<PreferencesProvider>();
    final (enabled, leadMs, reportOnLaunch) = context
        .select<PreferencesProvider, (bool, int, bool)>(
          (p) => (
            p.prefs.connectEnabled,
            p.prefs.remoteLyricsLeadMs,
            p.prefs.connectReportOnLaunch,
          ),
        );
    const maxSeconds = AppPreferences.maxRemoteLyricsLeadMs / 1000;

    return SettingsSection(
      title: l10n.settingsConnectSection,
      children: [
        const ConnectEnabledTile(),
        if (enabled) const ConnectDeviceNameTile(),
        if (enabled)
          SettingsSwitchTile(
            title: l10n.settingsConnectReportOnLaunch,
            subtitle: l10n.settingsConnectReportOnLaunchSubtitle,
            value: reportOnLaunch,
            onChanged: (v) => provider.update(
              provider.prefs.copyWith(connectReportOnLaunch: v),
            ),
          ),
        if (enabled)
          SettingsSliderTile(
            title: l10n.settingsRemoteLyricsLead,
            subtitle: l10n.settingsRemoteLyricsLeadSubtitle,
            value: leadMs / 1000,
            min: -maxSeconds,
            max: maxSeconds,
            divisions: 40,
            labelOf: _formatSeconds,
            onChanged: (v) => provider.update(
              provider.prefs.copyWith(remoteLyricsLeadMs: (v * 1000).round()),
            ),
          ),
      ],
    );
  }

  /// "+0.3s", "-1.2s", "0s": signed, one decimal place.
  static String _formatSeconds(double seconds) {
    final rounded = (seconds * 10).round() / 10;
    if (rounded == 0) return '0s';
    return '${rounded > 0 ? '+' : ''}${rounded.toStringAsFixed(1)}s';
  }
}

/// The "Enable Spotify Connect" switch: once changed, Connect connects or
/// disconnects right away under the new setting. Shared by the settings page
/// and onboarding.
class ConnectEnabledTile extends StatelessWidget {
  const ConnectEnabledTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<PreferencesProvider>();
    final enabled = context.select<PreferencesProvider, bool>(
      (p) => p.prefs.connectEnabled,
    );
    return SettingsSwitchTile(
      title: l10n.settingsConnectEnabled,
      subtitle: l10n.settingsConnectEnabledSubtitle,
      value: enabled,
      onChanged: (v) {
        provider.update(provider.prefs.copyWith(connectEnabled: v));
        Provider.of<ConnectProvider?>(context, listen: false)?.sessionChanged();
      },
    );
  }
}

/// The name this device shows in other devices' device lists. Shared by the
/// settings page and onboarding.
class ConnectDeviceNameTile extends StatelessWidget {
  const ConnectDeviceNameTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<PreferencesProvider>();
    final deviceName = context.select<PreferencesProvider, String>(
      (p) => p.prefs.connectDeviceName,
    );
    return SettingsTile(
      title: l10n.settingsConnectDeviceName,
      subtitle: l10n.settingsConnectDeviceNameSubtitle,
      below: DeviceNameField(
        name: deviceName,
        hint: cachedLocalDeviceName.isNotEmpty
            ? cachedLocalDeviceName
            : ConnectReceiver.defaultDeviceName,
        onApply: (v) =>
            provider.update(provider.prefs.copyWith(connectDeviceName: v)),
        suggestion: localDeviceName,
        suggestionLabel: l10n.settingsConnectUseDeviceName,
      ),
    );
  }
}
