import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../providers/playback_provider.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_modal.dart';
import '../../../widgets/flutify_dialog.dart';
import '../widgets/settings_section.dart';

/// Custom features: smart previous, swipe gestures on playlist / album track
/// rows, keep the screen on in lyrics. All off by default.
///
/// Smart previous only applies to local playback; when controlling another
/// device, "Previous" behaves as that device decides.
class CustomFeaturesSection extends StatelessWidget {
  const CustomFeaturesSection({super.key});

  /// Before turning keep-awake on, warn about battery drain and the risk of
  /// OLED burn-in; turning it off needs no confirmation.
  static Future<void> _setLyricsKeepAwake(
    BuildContext context,
    bool value,
  ) async {
    final preferences = context.read<PreferencesProvider>();
    if (value) {
      final l10n = context.l10n;
      final confirmed = await showAppDialog<bool>(
        context: context,
        builder: (dialogContext) => FlutifyDialog(
          title: l10n.settingsLyricsKeepAwakeWarningTitle,
          icon: const Icon(Icons.warning_amber_rounded),
          content: Material(
            type: MaterialType.transparency,
            child: Text(l10n.settingsLyricsKeepAwakeWarningMessage),
          ),
          actions: [
            AppButton.text(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(l10n.commonCancel),
            ),
            AppButton.filled(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: Text(l10n.settingsLyricsKeepAwakeEnable),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    preferences.update(preferences.prefs.copyWith(lyricsKeepScreenOn: value));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final playback = context.read<PlaybackProvider>();
    final preferences = context.read<PreferencesProvider>();
    final smartPrevious = context.select<PlaybackProvider, bool>(
      (p) => p.smartPrevious,
    );
    final (swipeToPlayNext, swipeToLibrary, lyricsKeepAwake, rhythm) = context
        .select<PreferencesProvider, (bool, bool, bool, bool)>(
          (p) => (
            p.prefs.swipeToPlayNext,
            p.prefs.swipeToLibrary,
            p.prefs.lyricsKeepScreenOn,
            p.prefs.lyricsRhythmBackground,
          ),
        );

    return SettingsSection(
      title: l10n.settingsCustomSection,
      children: [
        SettingsSwitchTile(
          title: l10n.settingsSmartPrevious,
          subtitle: l10n.settingsSmartPreviousSubtitle,
          value: smartPrevious,
          onChanged: playback.setSmartPrevious,
        ),
        SettingsSwitchTile(
          title: l10n.settingsSwipePlayNext,
          subtitle: l10n.settingsSwipePlayNextSubtitle,
          value: swipeToPlayNext,
          onChanged: (v) => preferences.update(
            preferences.prefs.copyWith(swipeToPlayNext: v),
          ),
        ),
        SettingsSwitchTile(
          title: l10n.settingsSwipeLibrary,
          subtitle: l10n.settingsSwipeLibrarySubtitle,
          value: swipeToLibrary,
          onChanged: (v) =>
              preferences.update(preferences.prefs.copyWith(swipeToLibrary: v)),
        ),
        SettingsSwitchTile(
          title: l10n.settingsLyricsKeepAwake,
          subtitle: l10n.settingsLyricsKeepAwakeSubtitle,
          value: lyricsKeepAwake,
          onChanged: (v) => _setLyricsKeepAwake(context, v),
        ),
        SettingsSwitchTile(
          title: l10n.settingsLyricsRhythm,
          subtitle: l10n.settingsLyricsRhythmSubtitle,
          value: rhythm,
          onChanged: (v) => preferences.update(
            preferences.prefs.copyWith(lyricsRhythmBackground: v),
          ),
        ),
      ],
    );
  }
}
