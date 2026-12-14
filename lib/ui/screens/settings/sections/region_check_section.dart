import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/auth/login_region_check.dart';
import '../widgets/settings_section.dart';

/// Network region check: turn the whole check on or off, whether to recheck
/// when the network changes, and skip it temporarily for this session.
///
/// The check is shared by the login page and the start of playback (see
/// [LoginRegionCheck] / PlaybackRegionGate): if the exit point is in mainland
/// China, the login page isn't loaded and playback doesn't start.
class RegionCheckSection extends StatefulWidget {
  const RegionCheckSection({super.key});

  @override
  State<RegionCheckSection> createState() => _RegionCheckSectionState();
}

class _RegionCheckSectionState extends State<RegionCheckSection> {
  void _update(PreferencesProvider provider, {bool? enabled, bool? onNetwork}) {
    provider.update(
      provider.prefs.copyWith(
        regionCheckEnabled: enabled,
        regionCheckOnNetworkChange: onNetwork,
      ),
    );
    if (enabled != null) {
      context.read<PlaybackProvider?>()?.regionGate?.reset();
    }
    setState(() {});
  }

  /// "Skip for this session" lives only in memory: after a restart
  /// [LoginRegionCheck.skippedThisRun] naturally goes back to false.
  void _skipThisRun() {
    LoginRegionCheck.skipForThisRun();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.watch<PreferencesProvider>();
    final prefs = provider.prefs;
    final enabled = prefs.regionCheckEnabled;
    final skipped = LoginRegionCheck.skippedThisRun;
    return SettingsSection(
      title: l10n.regionCheckSectionTitle,
      footer: l10n.regionCheckSectionSubtitle,
      children: [
        SettingsSwitchTile(
          title: l10n.regionCheckEnabled,
          subtitle: l10n.regionCheckEnabledHint,
          value: enabled,
          onChanged: (value) => _update(provider, enabled: value),
        ),
        SettingsSwitchTile(
          title: l10n.regionCheckOnNetworkChange,
          subtitle: l10n.regionCheckOnNetworkChangeHint,
          value: prefs.regionCheckOnNetworkChange,
          onChanged: enabled
              ? (value) => _update(provider, onNetwork: value)
              : (_) {},
        ),
        SettingsTile(
          title: l10n.regionCheckSkipThisRun,
          subtitle: l10n.regionCheckSkipThisRunHint,
          trailing: skipped
              ? Icon(
                  Icons.check_circle_rounded,
                  color: Theme.of(context).colorScheme.primary,
                )
              : null,
          onTap: enabled && !skipped ? _skipThisRun : null,
        ),
      ],
    );
  }
}
