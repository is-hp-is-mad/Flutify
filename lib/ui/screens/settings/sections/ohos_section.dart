import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/ohos_feature_settings.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/ohos/ohos_features.dart';
import '../../../../services/ohos/ohos_features_channel.dart';
import '../widgets/settings_section.dart';

/// Features only HarmonyOS has, one switch each.
///
/// A feature this system or device can't do has no switch, and the group is
/// gone on other platforms.
class OhosSection extends StatelessWidget {
  const OhosSection({super.key});

  static bool available(BuildContext context) =>
      context.select<OhosFeatures?, bool>((f) => f?.hasAny ?? false);

  @override
  Widget build(BuildContext context) {
    if (!available(context)) return const SizedBox.shrink();
    final l10n = context.l10n;
    final features = context.watch<OhosFeatures>();
    final preferences = context.read<PreferencesProvider>();
    final settings = context.select<PreferencesProvider, OhosFeatureSettings>(
      (p) => p.prefs.ohosFeatures,
    );
    void update(OhosFeatureSettings next) =>
        preferences.update(preferences.prefs.copyWith(ohosFeatures: next));

    return SettingsSection(
      title: l10n.settingsOhosSection,
      footer: l10n.settingsOhosFooter,
      children: [
        if (features.supports(OhosFeature.holdingHand))
          SettingsSwitchTile(
            title: l10n.ohosHoldingHand,
            subtitle: l10n.ohosHoldingHandSubtitle,
            value: settings.holdingHand,
            onChanged: (v) => update(settings.copyWith(holdingHand: v)),
          ),
        if (features.supports(OhosFeature.desktopLyrics))
          SettingsSwitchTile(
            title: l10n.ohosDesktopLyrics,
            subtitle: l10n.ohosDesktopLyricsSubtitle,
            value: settings.desktopLyrics,
            onChanged: (v) => update(settings.copyWith(desktopLyrics: v)),
          ),
        if (features.supports(OhosFeature.controlCenterLyrics))
          SettingsSwitchTile(
            title: l10n.ohosControlCenterLyrics,
            subtitle: l10n.ohosControlCenterLyricsSubtitle,
            value: settings.controlCenterLyrics,
            onChanged: (v) => update(settings.copyWith(controlCenterLyrics: v)),
          ),
        if (features.supports(OhosFeature.standMode))
          SettingsSwitchTile(
            title: l10n.ohosStandLyrics,
            subtitle: l10n.ohosStandLyricsSubtitle,
            value: settings.standLyrics,
            onChanged: (v) => update(settings.copyWith(standLyrics: v)),
          ),
        if (features.supports(OhosFeature.continuation))
          SettingsSwitchTile(
            title: l10n.ohosContinuation,
            subtitle: l10n.ohosContinuationSubtitle,
            value: settings.continuation,
            onChanged: (v) => update(settings.copyWith(continuation: v)),
          ),
      ],
    );
  }
}
