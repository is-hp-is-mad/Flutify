import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/equalizer.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../services/audio/equalizer_engine.dart';
import '../../../widgets/app_button.dart';
import '../widgets/settings_menu_field.dart';
import '../widgets/settings_section.dart';
import '../widgets/settings_slider_tile.dart';

/// Equalizer of this device: presets and ten bands. Off by default, and left
/// out where the player can't have one ([EqualizerEngine.supported]).
class EqualizerSection extends StatelessWidget {
  const EqualizerSection({super.key});

  static bool get available => EqualizerEngine.supported;

  @override
  Widget build(BuildContext context) {
    if (!available) return const SizedBox.shrink();
    final l10n = context.l10n;
    final preferences = context.read<PreferencesProvider>();
    final equalizer = context.select<PreferencesProvider, Equalizer>(
      (p) => p.prefs.equalizer,
    );
    void update(Equalizer value) =>
        preferences.update(preferences.prefs.copyWith(equalizer: value));

    return SettingsSection(
      title: l10n.settingsEqualizer,
      children: [
        SettingsSwitchTile(
          title: l10n.settingsEqualizer,
          subtitle: l10n.settingsEqualizerSubtitle,
          value: equalizer.enabled,
          onChanged: (v) => update(equalizer.copyWith(enabled: v)),
        ),
        if (equalizer.enabled) ...[
          SettingsTile(
            title: l10n.settingsEqualizerPreset,
            below: SettingsMenuField<EqualizerPreset>(
              semanticLabel: l10n.settingsEqualizerPreset,
              icon: Icons.graphic_eq_rounded,
              value: equalizer.preset,
              options: [
                for (final preset in EqualizerPreset.values)
                  SettingsMenuOption(
                    value: preset,
                    label: _nameOf(l10n, preset),
                  ),
              ],
              onChanged: (v) => update(equalizer.copyWith(preset: v)),
            ),
          ),
          if (TvMode.isActive)
            for (final (band, frequency) in Equalizer.frequencies.indexed)
              SettingsSliderTile(
                title: l10n.equalizerBand(frequency),
                labelOf: _gainLabel,
                value: equalizer.gains[band],
                min: -Equalizer.maxGain,
                max: Equalizer.maxGain,
                divisions: _steps,
                onChanged: (v) => update(equalizer.withBand(band, v)),
              )
          else ...[
            _Bands(
              gains: equalizer.gains,
              onChanged: (band, gain) => update(equalizer.withBand(band, gain)),
            ),
            if (equalizer.gains.any((g) => g != 0))
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: AppButton.text(
                    onPressed: () => update(
                      equalizer.copyWith(
                        preset: EqualizerPreset.custom,
                        custom: Equalizer.defaults.custom,
                      ),
                    ),
                    child: Text(l10n.settingsEqualizerReset),
                  ),
                ),
              ),
          ],
        ],
      ],
    );
  }

  /// Half a dB each.
  static const int _steps = 48;

  static String _gainLabel(double gain) {
    final rounded = (gain * 2).round() / 2;
    final text = rounded == rounded.roundToDouble()
        ? rounded.toStringAsFixed(0)
        : rounded.toStringAsFixed(1);
    return '${rounded > 0 ? '+' : ''}$text dB';
  }

  static String _nameOf(AppLocalizations l10n, EqualizerPreset preset) =>
      switch (preset) {
        EqualizerPreset.flat => l10n.equalizerFlat,
        EqualizerPreset.bassBoost => l10n.equalizerBassBoost,
        EqualizerPreset.bassReducer => l10n.equalizerBassReducer,
        EqualizerPreset.trebleBoost => l10n.equalizerTrebleBoost,
        EqualizerPreset.trebleReducer => l10n.equalizerTrebleReducer,
        EqualizerPreset.vocal => l10n.equalizerVocal,
        EqualizerPreset.pop => l10n.equalizerPop,
        EqualizerPreset.rock => l10n.equalizerRock,
        EqualizerPreset.hipHop => l10n.equalizerHipHop,
        EqualizerPreset.electronic => l10n.equalizerElectronic,
        EqualizerPreset.jazz => l10n.equalizerJazz,
        EqualizerPreset.classical => l10n.equalizerClassical,
        EqualizerPreset.acoustic => l10n.equalizerAcoustic,
        EqualizerPreset.custom => l10n.equalizerCustom,
      };
}

/// The bands next to each other, each a slider that stands up.
class _Bands extends StatelessWidget {
  final List<double> gains;
  final void Function(int band, double gain) onChanged;

  const _Bands({required this.gains, required this.onChanged});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 12, 8, 8),
    child: Row(
      children: [
        for (final (band, gain) in gains.indexed)
          Expanded(
            child: _Band(
              frequency: Equalizer.frequencies[band],
              gain: gain,
              onChanged: (v) => onChanged(band, v),
            ),
          ),
      ],
    ),
  );
}

class _Band extends StatefulWidget {
  final int frequency;
  final double gain;
  final ValueChanged<double> onChanged;

  const _Band({
    required this.frequency,
    required this.gain,
    required this.onChanged,
  });

  @override
  State<_Band> createState() => _BandState();
}

class _BandState extends State<_Band> {
  /// While it is dragged; the setting changes on release.
  double? _draft;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final value = _draft ?? widget.gain;
    final small = theme.textTheme.labelSmall?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final frequency = widget.frequency;
    // Ten of them share the width of a phone, at any text size
    Widget label(String text) => ExcludeSemantics(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, style: small, maxLines: 1),
      ),
    );
    final gain = EqualizerSection._gainLabel(value);
    return Column(
      children: [
        label(gain.replaceAll(' dB', '')),
        SizedBox(
          height: 168,
          child: RotatedBox(
            quarterTurns: 3,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                tickMarkShape: SliderTickMarkShape.noTickMark,
                showValueIndicator: ShowValueIndicator.never,
              ),
              child: Slider(
                value: value,
                min: -Equalizer.maxGain,
                max: Equalizer.maxGain,
                divisions: EqualizerSection._steps,
                semanticFormatterCallback: (v) =>
                    '${context.l10n.equalizerBand(frequency)}, '
                    '${EqualizerSection._gainLabel(v)}',
                onChanged: (v) => setState(() => _draft = v),
                onChangeEnd: (v) {
                  setState(() => _draft = null);
                  widget.onChanged(v);
                },
              ),
            ),
          ),
        ),
        label(frequency < 1000 ? '$frequency' : '${frequency ~/ 1000}k'),
      ],
    );
  }
}
