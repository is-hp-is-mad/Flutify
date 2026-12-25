import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/super_screen_settings.dart';
import '../../../providers/preferences_provider.dart';
import '../../../services/super_screen/super_screen_channel.dart';
import '../../../services/super_screen/super_screen_controls.dart';
import '../../screens/settings/widgets/lyrics_particles_tile.dart';
import '../../screens/settings/widgets/settings_section.dart';
import '../../screens/settings/widgets/settings_segmented.dart';
import '../../screens/settings/widgets/settings_slider_tile.dart';

/// Changes one thing in the super screen settings.
void updateSuperScreen(
  BuildContext context,
  SuperScreenSettings Function(SuperScreenSettings settings) change,
) {
  final provider = context.read<PreferencesProvider>();
  final prefs = provider.prefs;
  provider.update(prefs.copyWith(superScreen: change(prefs.superScreen)));
}

/// What to call [display] in the interface.
String displayName(AppLocalizations l10n, SuperScreenDisplay display) =>
    display.rear
    ? l10n.superScreenDisplayRear
    : display.name.isEmpty
    ? l10n.superScreenDisplayNumber(2)
    : display.name;

/// Everything about the look of the super screen. The same list is used in
/// the settings and next to the lyrics on the super screen itself.
class SuperScreenSettingsList extends StatelessWidget {
  const SuperScreenSettingsList({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final settings = context.select<PreferencesProvider, SuperScreenSettings>(
      (p) => p.prefs.superScreen,
    );
    void update(SuperScreenSettings Function(SuperScreenSettings s) change) =>
        updateSuperScreen(context, change);
    final hasRear =
        context.watch<SuperScreenControls?>()?.otherDisplays.any(
          (d) => d.rear,
        ) ??
        false;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: '',
          children: [
            SettingsSwitchTile(
              title: l10n.superScreenMinimal,
              subtitle: l10n.superScreenMinimalSubtitle,
              value: settings.minimal,
              onChanged: (v) => update((s) => s.copyWith(minimal: v)),
            ),
            if (!settings.minimal) ...[
              SettingsSwitchTile(
                title: l10n.superScreenShowPrevious,
                value: settings.showPrevious,
                onChanged: (v) => update((s) => s.copyWith(showPrevious: v)),
              ),
              SettingsSwitchTile(
                title: l10n.superScreenShowNext,
                value: settings.showNext,
                onChanged: (v) => update((s) => s.copyWith(showNext: v)),
              ),
              SettingsSwitchTile(
                title: l10n.superScreenShowTranslation,
                subtitle: l10n.superScreenShowTranslationSubtitle,
                value: settings.showTranslation,
                onChanged: (v) => update((s) => s.copyWith(showTranslation: v)),
              ),
              SettingsSwitchTile(
                title: l10n.superScreenShowCover,
                value: settings.showCover,
                onChanged: (v) => update((s) => s.copyWith(showCover: v)),
              ),
              SettingsSwitchTile(
                title: l10n.superScreenShowTitle,
                value: settings.showTitle,
                onChanged: (v) => update((s) => s.copyWith(showTitle: v)),
              ),
              SettingsSwitchTile(
                title: l10n.superScreenShowProgress,
                value: settings.showProgress,
                onChanged: (v) => update((s) => s.copyWith(showProgress: v)),
              ),
              SettingsSwitchTile(
                title: l10n.superScreenShowClock,
                value: settings.showClock,
                onChanged: (v) => update((s) => s.copyWith(showClock: v)),
              ),
            ],
          ],
        ),
        SettingsSection(
          title: '',
          children: [
            SettingsSliderTile(
              title: l10n.superScreenFontScale,
              value: settings.fontScale.toDouble(),
              min: SuperScreenSettings.minFontScale.toDouble(),
              max: SuperScreenSettings.maxFontScale.toDouble(),
              divisions: 16,
              minIcon: Icons.text_decrease_rounded,
              maxIcon: Icons.text_increase_rounded,
              labelOf: (v) => '${v.round()}%',
              onChanged: (v) => update((s) => s.copyWith(fontScale: v.round())),
            ),
            SettingsTile(
              title: l10n.superScreenWeight,
              below: SettingsSegmented<SuperScreenWeight>(
                values: SuperScreenWeight.values,
                labelOf: (v) => switch (v) {
                  SuperScreenWeight.regular => l10n.superScreenWeightRegular,
                  SuperScreenWeight.bold => l10n.superScreenWeightBold,
                },
                selected: settings.weight,
                onChanged: (v) => update((s) => s.copyWith(weight: v)),
              ),
            ),
            SettingsTile(
              title: l10n.superScreenAlign,
              below: SettingsSegmented<SuperScreenAlign>(
                values: SuperScreenAlign.values,
                labelOf: (v) => switch (v) {
                  SuperScreenAlign.left => l10n.superScreenAlignLeft,
                  SuperScreenAlign.center => l10n.superScreenAlignCenter,
                  SuperScreenAlign.right => l10n.superScreenAlignRight,
                },
                selected: settings.align,
                onChanged: (v) => update((s) => s.copyWith(align: v)),
              ),
            ),
            SettingsTile(
              title: l10n.superScreenTextColor,
              below: SettingsSegmented<SuperScreenTextColor>(
                values: SuperScreenTextColor.values,
                labelOf: (v) => switch (v) {
                  SuperScreenTextColor.white => l10n.superScreenTextColorWhite,
                  SuperScreenTextColor.cover => l10n.superScreenTextColorCover,
                  SuperScreenTextColor.accent =>
                    l10n.superScreenTextColorAccent,
                },
                selected: settings.textColor,
                onChanged: (v) => update((s) => s.copyWith(textColor: v)),
              ),
            ),
            SettingsTile(
              title: l10n.superScreenBackground,
              below: SettingsSegmented<SuperScreenBackground>(
                values: SuperScreenBackground.values,
                labelOf: (v) => switch (v) {
                  SuperScreenBackground.flow => l10n.superScreenBackgroundFlow,
                  SuperScreenBackground.color =>
                    l10n.superScreenBackgroundColor,
                  SuperScreenBackground.black =>
                    l10n.superScreenBackgroundBlack,
                },
                selected: settings.background,
                onChanged: (v) => update((s) => s.copyWith(background: v)),
              ),
            ),
            if (settings.background != SuperScreenBackground.black)
              SettingsSliderTile(
                title: l10n.superScreenDim,
                value: settings.dim.toDouble(),
                max: SuperScreenSettings.maxDim.toDouble(),
                divisions: 18,
                labelOf: (v) => '${v.round()}%',
                onChanged: (v) => update((s) => s.copyWith(dim: v.round())),
              ),
            SettingsSliderTile(
              title: l10n.superScreenMargin,
              value: settings.margin.toDouble(),
              max: SuperScreenSettings.maxMargin.toDouble(),
              divisions: SuperScreenSettings.maxMargin,
              labelOf: (v) => '${v.round()}%',
              onChanged: (v) => update((s) => s.copyWith(margin: v.round())),
            ),
            SettingsTile(
              title: l10n.superScreenAnimation,
              below: SettingsSegmented<SuperScreenAnimation>(
                values: SuperScreenAnimation.values,
                labelOf: (v) => switch (v) {
                  SuperScreenAnimation.slide => l10n.superScreenAnimationSlide,
                  SuperScreenAnimation.scale => l10n.superScreenAnimationScale,
                  SuperScreenAnimation.fade => l10n.superScreenAnimationFade,
                  SuperScreenAnimation.none => l10n.superScreenAnimationNone,
                },
                selected: settings.animation,
                onChanged: (v) => update((s) => s.copyWith(animation: v)),
              ),
            ),
            LyricsParticlesTile(
              selected: settings.particles,
              onChanged: (v) => update((s) => s.copyWith(particles: v)),
            ),
            SettingsSwitchTile(
              title: l10n.superScreenReveal,
              subtitle: l10n.superScreenRevealSubtitle,
              value: settings.revealWords,
              onChanged: (v) => update((s) => s.copyWith(revealWords: v)),
            ),
            SettingsSliderTile(
              title: l10n.superScreenLead,
              subtitle: l10n.superScreenLeadSubtitle,
              value: settings.leadMs.toDouble(),
              min: -SuperScreenSettings.maxLeadMs.toDouble(),
              max: SuperScreenSettings.maxLeadMs.toDouble(),
              divisions: 40,
              labelOf: (v) => '${(v / 1000).toStringAsFixed(1)}s',
              onChanged: (v) => update((s) => s.copyWith(leadMs: v.round())),
            ),
            if (hasRear)
              SettingsSliderTile(
                title: l10n.superScreenRearInset,
                subtitle: l10n.superScreenRearInsetSubtitle,
                value: settings.rearInset.toDouble(),
                max: SuperScreenSettings.maxRearInset.toDouble(),
                divisions: SuperScreenSettings.maxRearInset,
                labelOf: (v) => '${v.round()}%',
                onChanged: (v) =>
                    update((s) => s.copyWith(rearInset: v.round())),
              ),
            SettingsSwitchTile(
              title: l10n.superScreenShowGuide,
              value: settings.showGuide,
              onChanged: (v) => update((s) => s.copyWith(showGuide: v)),
            ),
            SettingsTile(
              title: l10n.superScreenReset,
              onTap: () =>
                  // Which displays and when to ask is not about the look.
                  update(
                    (s) => SuperScreenSettings(
                      askNewDisplay: s.askNewDisplay,
                      displays: s.displays,
                    ),
                  ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A switch for every other display: on means it shows the super screen now.
/// On a computer it stays on when the user leaves, because the display is used
/// again the next time; turning it off brings the lyrics back to the app's own
/// window.
class SuperScreenDisplayList extends StatefulWidget {
  const SuperScreenDisplayList({super.key});

  @override
  State<SuperScreenDisplayList> createState() => _SuperScreenDisplayListState();
}

class _SuperScreenDisplayListState extends State<SuperScreenDisplayList> {
  @override
  void initState() {
    super.initState();
    // Which display is the app's own changes when its window is moved.
    unawaited(context.read<SuperScreenControls?>()?.refreshDisplays());
  }

  @override
  Widget build(BuildContext context) {
    final controls = context.watch<SuperScreenControls?>();
    if (controls == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final displays = controls.otherDisplays;
    final settings = context.select<PreferencesProvider, SuperScreenSettings>(
      (p) => p.prefs.superScreen,
    );
    var number = 1;
    return SettingsSection(
      title: l10n.superScreenDisplays,
      footer: displays.any((d) => d.rear)
          ? l10n.superScreenRearNote
          : controls.separate
          ? l10n.superScreenDisplaysDesktop
          : l10n.superScreenDisplaysSubtitle,
      children: [
        if (displays.isEmpty)
          SettingsTile(title: l10n.superScreenNoDisplays)
        else
          for (final display in displays)
            SettingsSwitchTile(
              title: !display.rear && display.name.isEmpty
                  ? l10n.superScreenDisplayNumber(++number)
                  : displayName(l10n, display),
              subtitle: controls.isRefused(display.id)
                  ? l10n.superScreenDisplayRefused
                  : '${display.width} × ${display.height}',
              value:
                  controls.isShowing(display.id) ||
                  (controls.separate &&
                      settings.displays.contains(display.id) &&
                      !controls.isRefused(display.id)),
              onChanged: (v) => controls.setDisplay(display.id, on: v),
            ),
        if (controls.separate)
          SettingsSwitchTile(
            title: l10n.superScreenAskNewDisplay,
            subtitle: l10n.superScreenAskNewDisplaySubtitle,
            value: settings.askNewDisplay,
            onChanged: (v) =>
                updateSuperScreen(context, (s) => s.copyWith(askNewDisplay: v)),
          ),
      ],
    );
  }
}
