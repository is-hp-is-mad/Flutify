import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/platform_features.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/platform_features/android_features.dart';
import '../../../../services/platform_features/platform_feature_services.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/toast/app_toast.dart';
import '../widgets/settings_section.dart';

/// What Flutify adds to the system outside its window. Lists only what this
/// platform has, and hides the whole group when that is nothing (tests
/// included).
class PlatformFeaturesSection extends StatelessWidget {
  const PlatformFeaturesSection({super.key});

  static bool available(BuildContext context) =>
      !TvMode.isActive && !(_services(context)?.isEmpty ?? true);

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
    if (services == null || services.isEmpty || TvMode.isActive) {
      return const SizedBox.shrink();
    }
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
            title: Platform.isAndroid || Platform.isIOS
                ? l10n.settingsIconShortcuts
                : Platform.isMacOS
                ? l10n.settingsDockMenu
                : l10n.settingsJumpList,
            subtitle: Platform.isAndroid || Platform.isIOS
                ? l10n.settingsIconShortcutsSubtitle
                : Platform.isMacOS
                ? l10n.settingsDockMenuSubtitle
                : l10n.settingsJumpListSubtitle,
            value: features.iconMenu,
            onChanged: (v) => update(features.copyWith(iconMenu: v)),
          ),
        if (Platform.isIOS)
          SettingsTile(
            title: l10n.settingsAppleWidgets,
            subtitle: l10n.settingsAppleWidgetsSubtitle,
          ),
        if (services.menuBarPlayer != null)
          SettingsSwitchTile(
            title: l10n.settingsMenuBarPlayer,
            subtitle: l10n.settingsMenuBarPlayerSubtitle,
            value: features.menuBarPlayer,
            onChanged: (v) => update(features.copyWith(menuBarPlayer: v)),
          ),
        if (services.android case final android?) ...[
          ValueListenableBuilder(
            valueListenable: android.sdk,
            builder: (context, sdk, _) => SettingsTile(
              title: l10n.settingsQuickTile,
              subtitle: sdk >= AndroidFeatures.addTileSdk
                  ? l10n.settingsQuickTileSubtitle
                  : l10n.settingsQuickTileManual,
              trailing: sdk >= AndroidFeatures.addTileSdk
                  ? AppButton.text(
                      onPressed: () => unawaited(_addTile(context, android)),
                      child: Text(l10n.settingsQuickTileAdd),
                    )
                  : null,
            ),
          ),
          ValueListenableBuilder(
            valueListenable: android.sdk,
            builder: (context, sdk, _) => sdk < AndroidFeatures.backPreviewSdk
                ? const SizedBox.shrink()
                : SettingsSwitchTile(
                    title: l10n.settingsBackPreview,
                    subtitle: l10n.settingsBackPreviewSubtitle,
                    value: features.backPreview,
                    onChanged: (v) => update(features.copyWith(backPreview: v)),
                  ),
          ),
        ],
      ],
    );
  }

  static Future<void> _addTile(
    BuildContext context,
    AndroidFeatures android,
  ) async {
    final result = await android.addTile();
    if (!context.mounted) return;
    switch (result) {
      // The system has just shown what happened
      case AddTileResult.added || AddTileResult.declined:
        break;
      case AddTileResult.present:
        AppToast.show(
          context,
          context.l10n.settingsQuickTilePresent,
          tone: ToastTone.success,
        );
      case AddTileResult.failed:
        AppToast.show(
          context,
          context.l10n.settingsQuickTileFailed,
          tone: ToastTone.warning,
        );
    }
  }
}
