import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../core/platform/tv_performance.dart';
import '../../../../core/platform/flutify_platform.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/appearance.dart';
import '../../../../providers/appearance_provider.dart';
import '../widgets/frame_rate_tile.dart';
import '../widgets/settings_menu_field.dart';
import '../widgets/settings_section.dart';

/// The low performance mode of a TV, in place of power saving.
class TvLowPerformanceTile extends StatelessWidget {
  const TvLowPerformanceTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.watch<AppearanceProvider>();
    return SettingsTile(
      title: l10n.tvLowPerformance,
      subtitle: l10n.tvLowPerformanceSubtitle,
      below: SettingsMenuField<TvLowPerformance>(
        semanticLabel: l10n.tvLowPerformance,
        value: provider.settings.tvLowPerformance,
        options: [
          SettingsMenuOption(
            value: TvLowPerformance.auto,
            label: TvPerformance.weak.value
                ? l10n.tvLowPerformanceAutoOn
                : l10n.tvLowPerformanceAutoOff,
          ),
          SettingsMenuOption(
            value: TvLowPerformance.on,
            label: l10n.tvLowPerformanceOn,
          ),
          SettingsMenuOption(
            value: TvLowPerformance.off,
            label: l10n.settingsOff,
          ),
        ],
        onChanged: (v) =>
            provider.update(provider.settings.copyWith(tvLowPerformance: v)),
      ),
    );
  }
}

/// Motion and performance: reduce motion, battery saver, frame rate cap +
/// restore the default appearance.
class MotionSection extends StatelessWidget {
  const MotionSection({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppearanceProvider>();
    final settings = context.select<AppearanceProvider, AppearanceSettings>(
      (p) => p.settings,
    );
    final l10n = context.l10n;
    final colorScheme = Theme.of(context).colorScheme;
    final isDefault = settings == AppearanceSettings.defaults;

    return SettingsSection(
      title: l10n.settingsMotionSection,
      children: [
        if (FlutifyPlatform.isIOS)
          SettingsSwitchTile(
            title: l10n.settingsCollapseMiniPlayer,
            subtitle: l10n.settingsCollapseMiniPlayerSubtitle,
            value: settings.collapseMiniPlayer,
            onChanged: (v) =>
                provider.update(settings.copyWith(collapseMiniPlayer: v)),
          ),
        SettingsSwitchTile(
          title: l10n.settingsReduceMotion,
          subtitle: l10n.settingsReduceMotionSubtitle,
          value: settings.reduceMotion,
          onChanged: (v) => provider.update(settings.copyWith(reduceMotion: v)),
        ),
        SettingsSwitchTile(
          title: l10n.settingsIncreaseContrast,
          subtitle: l10n.settingsIncreaseContrastSubtitle,
          value: settings.increaseContrast,
          onChanged: (v) =>
              provider.update(settings.copyWith(increaseContrast: v)),
        ),
        if (TvMode.isActive)
          const TvLowPerformanceTile()
        else
          SettingsSwitchTile(
            title: l10n.settingsPowerSaving,
            subtitle: l10n.settingsPowerSavingSubtitle,
            value: settings.powerSaving,
            onChanged: (v) =>
                provider.update(settings.copyWith(powerSaving: v)),
          ),
        FrameRateTile(
          value: settings.frameRateLimit,
          onChanged: (v) =>
              provider.update(settings.copyWith(frameRateLimit: v)),
        ),
        // Greyed out and not tappable when the appearance is already the
        // default
        Opacity(
          opacity: isDefault ? 0.45 : 1,
          child: SettingsTile(
            title: l10n.settingsResetAppearance,
            trailing: Icon(
              Icons.restart_alt_rounded,
              color: colorScheme.onSurfaceVariant,
            ),
            onTap: isDefault ? null : provider.reset,
          ),
        ),
      ],
    );
  }
}
