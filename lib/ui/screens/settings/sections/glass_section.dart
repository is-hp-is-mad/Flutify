import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/flutify_platform.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/appearance.dart';
import '../../../../providers/appearance_provider.dart';
import '../widgets/glass_material_tile.dart';
import '../widgets/glass_preview.dart';
import '../widgets/hyper_glass_preview.dart';
import '../widgets/settings_section.dart';
import '../widgets/settings_slider_tile.dart';

/// Preview the selected material. MD3E, and what HarmonyOS immersive light
/// leaves to it, exposes manual blur and tint.
class GlassSection extends StatefulWidget {
  const GlassSection({super.key});

  @override
  State<GlassSection> createState() => _GlassSectionState();
}

class _GlassSectionState extends State<GlassSection> {
  double? _blurDraft;
  double? _opacityDraft;

  static String _percent(double v) => '${(v * 100).round()}%';

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppearanceProvider>();
    final settings = context.select<AppearanceProvider, AppearanceSettings>(
      (p) => p.settings,
    );
    final l10n = context.l10n;

    return SettingsSection(
      title: l10n.settingsGlassSection,
      children: [
        const GlassMaterialTile(),
        if (settings.glassMaterial == GlassMaterial.native) ...[
          const Padding(padding: EdgeInsets.all(12), child: GlassPreview()),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              l10n.settingsNativeGlassNote,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ] else if (settings.glassMaterial == GlassMaterial.hyper) ...[
          const Padding(
            padding: EdgeInsets.all(12),
            child: HyperGlassPreview(),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Text(
              l10n.settingsHyperGlassNote,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ] else ...[
          Padding(
            padding: const EdgeInsets.all(12),
            child: GlassPreview(blur: _blurDraft, opacity: _opacityDraft),
          ),
          // What stays Flutter's in this theme looks like MD3E, so its sliders
          // stay as well.
          if (settings.glassMaterial == GlassMaterial.immersive)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                FlutifyPlatform.supportsImmersiveGlass
                    ? l10n.settingsImmersiveGlassNote
                    : l10n.settingsImmersiveGlassUnsupported,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          SettingsSliderTile(
            title: l10n.settingsGlassBlur,
            labelOf: _percent,
            value: settings.glassBlur,
            divisions: 20,
            minIcon: Icons.blur_off_rounded,
            maxIcon: Icons.blur_on_rounded,
            onPreview: (v) => setState(() => _blurDraft = v),
            onChanged: (v) => provider.update(settings.copyWith(glassBlur: v)),
          ),
          SettingsSliderTile(
            title: l10n.settingsGlassOpacity,
            labelOf: _percent,
            value: settings.glassOpacity,
            divisions: 20,
            minIcon: Icons.circle_outlined,
            maxIcon: Icons.circle_rounded,
            onPreview: (v) => setState(() => _opacityDraft = v),
            onChanged: (v) =>
                provider.update(settings.copyWith(glassOpacity: v)),
          ),
        ],
      ],
    );
  }
}
