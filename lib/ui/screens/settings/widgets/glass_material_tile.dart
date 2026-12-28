import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/appearance.dart';
import '../../../../providers/appearance_provider.dart';
import 'settings_menu_field.dart';
import 'settings_section.dart';
import 'settings_segmented.dart';

/// Shared by onboarding and the appearance settings.
class GlassMaterialTile extends StatelessWidget {
  const GlassMaterialTile({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final material = context.select<AppearanceProvider, GlassMaterial>(
      (p) => p.settings.glassMaterial,
    );
    final choices = GlassMaterial.available;
    String label(GlassMaterial m) => switch (m) {
      GlassMaterial.liquid => l10n.settingsGlassMaterialLiquid,
      GlassMaterial.hyper => l10n.settingsGlassMaterialHyper,
      GlassMaterial.native => l10n.settingsGlassMaterialNative,
      GlassMaterial.immersive => l10n.settingsGlassMaterialImmersive,
    };
    void select(GlassMaterial value) {
      final provider = context.read<AppearanceProvider>();
      provider.update(provider.settings.copyWith(glassMaterial: value));
    }

    return SettingsTile(
      title: l10n.settingsGlassMaterial,
      // Allow room for the three localized labels even on small phones.
      below: choices.length > 2
          ? SettingsMenuField<GlassMaterial>(
              semanticLabel: l10n.settingsGlassMaterial,
              value: material,
              options: [
                for (final m in choices)
                  SettingsMenuOption(value: m, label: label(m)),
              ],
              onChanged: select,
            )
          : SettingsSegmented<GlassMaterial>(
              values: choices,
              selected: material,
              labelOf: label,
              onChanged: select,
            ),
    );
  }
}
