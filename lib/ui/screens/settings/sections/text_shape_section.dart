import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/appearance.dart';
import '../../../../providers/appearance_provider.dart';
import '../../../widgets/rounded_corner_icon.dart';
import '../widgets/settings_menu_field.dart';
import '../widgets/settings_section.dart';
import '../widgets/settings_slider_tile.dart';

/// Text and shape: font size (with sample text) + corner style.
///
/// While the font size slider is dragged only the sample text scales to the
/// draft size; it is applied globally on release.
class TextShapeSection extends StatefulWidget {
  const TextShapeSection({super.key});

  @override
  State<TextShapeSection> createState() => _TextShapeSectionState();
}

class _TextShapeSectionState extends State<TextShapeSection> {
  /// Font size steps: 0.85 to 1.30, 5% per step.
  static const int _fontDivisions = 9;

  double? _fontDraft;

  @override
  Widget build(BuildContext context) {
    final provider = context.read<AppearanceProvider>();
    final settings = context.select<AppearanceProvider, AppearanceSettings>(
      (p) => p.settings,
    );
    final l10n = context.l10n;
    final theme = Theme.of(context);

    // The global textScaler = system font size × the applied font size; the
    // sample text uses system font size × the draft font size instead
    Widget preview = Text(
      l10n.settingsFontPreview,
      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    );
    final draft = _fontDraft;
    if (draft != null) {
      final system =
          MediaQuery.textScalerOf(context).scale(1) / settings.fontScale;
      preview = MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(system * draft)),
        child: preview,
      );
    }

    return SettingsSection(
      title: l10n.settingsTextShapeSection,
      children: [
        SettingsSliderTile(
          title: l10n.settingsFontScale,
          labelOf: (v) => '${(v * 100).round()}%',
          value: settings.fontScale,
          min: AppearanceSettings.minFontScale,
          max: AppearanceSettings.maxFontScale,
          divisions: _fontDivisions,
          minIcon: Icons.text_decrease_rounded,
          maxIcon: Icons.text_increase_rounded,
          onPreview: (v) => setState(() => _fontDraft = v),
          onChanged: (v) => provider.update(settings.copyWith(fontScale: v)),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
          child: preview,
        ),
        SettingsTile(
          title: l10n.settingsCornerStyle,
          below: SettingsMenuField<CornerStyle>(
            buttonKey: const ValueKey('corner-style'),
            semanticLabel: l10n.settingsCornerStyle,
            iconWidget: const RoundedCornerIcon(),
            value: settings.cornerStyle,
            options: [
              SettingsMenuOption(
                value: CornerStyle.rounded,
                label: l10n.settingsCornerRounded,
              ),
              SettingsMenuOption(
                value: CornerStyle.standard,
                label: l10n.settingsCornerStandard,
              ),
              SettingsMenuOption(
                value: CornerStyle.square,
                label: l10n.settingsCornerSquare,
              ),
            ],
            onChanged: (style) =>
                provider.update(settings.copyWith(cornerStyle: style)),
          ),
        ),
      ],
    );
  }
}
