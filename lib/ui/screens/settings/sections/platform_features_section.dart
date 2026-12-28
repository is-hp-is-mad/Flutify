import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/platform_features.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/platform_features/platform_feature_services.dart';
import '../widgets/settings_section.dart';

/// What Flutify adds to the system outside its window. Lists only what this
/// platform has, and hides the whole group when that is nothing (tests
/// included).
class PlatformFeaturesSection extends StatelessWidget {
  const PlatformFeaturesSection({super.key});

  static bool available(BuildContext context) =>
      !(_services(context)?.isEmpty ?? true);

  static PlatformFeatureServices? _services(BuildContext context) {
    try {
      return context.read<PlatformFeatureServices?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final services = _services(context);
    if (services == null || services.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final features = context.select<PreferencesProvider, PlatformFeatures>(
      (p) => p.prefs.platformFeatures,
    );
    void update(PlatformFeatures next) {
      final provider = context.read<PreferencesProvider>();
      provider.update(provider.prefs.copyWith(platformFeatures: next));
    }

    return SettingsSection(
      title: l10n.settingsPlatformSection,
      children: [
        if (services.mpris != null)
          SettingsSwitchTile(
            title: l10n.settingsMediaControls,
            subtitle: l10n.settingsMediaControlsSubtitle,
            value: features.mediaControls,
            onChanged: (v) => update(features.copyWith(mediaControls: v)),
          ),
        if (services.iconMenu != null)
          SettingsSwitchTile(
            title: Platform.isMacOS
                ? l10n.settingsDockMenu
                : l10n.settingsJumpList,
            subtitle: Platform.isMacOS
                ? l10n.settingsDockMenuSubtitle
                : l10n.settingsJumpListSubtitle,
            value: features.iconMenu,
            onChanged: (v) => update(features.copyWith(iconMenu: v)),
          ),
        if (services.menuBarPlayer != null)
          SettingsSwitchTile(
            title: l10n.settingsMenuBarPlayer,
            subtitle: l10n.settingsMenuBarPlayerSubtitle,
            value: features.menuBarPlayer,
            onChanged: (v) => update(features.copyWith(menuBarPlayer: v)),
          ),
      ],
    );
  }
}
