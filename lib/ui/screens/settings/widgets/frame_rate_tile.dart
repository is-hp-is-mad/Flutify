import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/material.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/appearance.dart';
import 'settings_section.dart';
import 'settings_segmented.dart';
import 'settings_slider_tile.dart';

/// Frame rate cap: quick presets + a slider adjustable frame by frame.
///
/// - The "Match display" preset = 0 (no cap); common presets switch with one
///   tap;
/// - "Custom" is highlighted when the current value matches no preset;
/// - The slider moves in 1fps steps, and a preset highlights automatically when
///   dragged to its value.
class FrameRateTile extends StatelessWidget {
  /// 0 = match display.
  final int value;
  final ValueChanged<int> onChanged;

  const FrameRateTile({
    super.key,
    required this.value,
    required this.onChanged,
  });

  static const List<int> presets = [165, 144, 120, 90, 60];

  /// Placeholder value for the "Custom" preset (never saved).
  static const int _custom = -1;

  /// The display refresh rate, clamped to the slider range; 60 when the
  /// platform can't report it.
  static int get displayHz {
    final displays = PlatformDispatcher.instance.displays;
    final hz = displays.isEmpty ? 0.0 : displays.first.refreshRate;
    return (hz > 1 ? hz.round() : 60).clamp(
      AppearanceSettings.minFrameRateLimit,
      AppearanceSettings.maxFrameRateLimit,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    if (TvMode.isActive) {
      return SettingsTile(
        title: l10n.settingsFrameRate,
        subtitle: l10n.settingsFrameRateSubtitle,
        below: SettingsSegmented<int>(
          values: [
            0,
            60,
            30,
            if (!const [0, 60, 30].contains(value)) value,
          ],
          selected: value,
          labelOf: (v) => v == 0
              ? l10n.settingsFrameRateFollow
              : l10n.settingsFrameRateValue(v),
          onChanged: onChanged,
        ),
      );
    }
    final selected = value == 0 || presets.contains(value) ? value : _custom;
    // When matching the display, the slider rests at the display refresh rate
    // to show the "actual current frame rate"
    final sliderValue = value == 0 ? displayHz : value;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: SettingsSegmented<int>(
            values: const [0, ...presets, _custom],
            selected: selected,
            labelOf: (v) => switch (v) {
              0 => l10n.settingsFrameRateFollow,
              _custom => l10n.settingsFrameRateCustom,
              _ => '$v',
            },
            // Tapping "Custom" doesn't change the value, it just hints to use
            // the slider; when matching the display it lands on the display
            // refresh rate
            onChanged: (v) => onChanged(v == _custom ? sliderValue : v),
          ),
        ),
        SettingsSliderTile(
          title: l10n.settingsFrameRate,
          subtitle: l10n.settingsFrameRateSubtitle,
          value: sliderValue.toDouble(),
          min: AppearanceSettings.minFrameRateLimit.toDouble(),
          max: AppearanceSettings.maxFrameRateLimit.toDouble(),
          divisions:
              AppearanceSettings.maxFrameRateLimit -
              AppearanceSettings.minFrameRateLimit,
          labelOf: (v) => l10n.settingsFrameRateValue(v.round()),
          onChanged: (v) => onChanged(v.round()),
        ),
      ],
    );
  }
}
