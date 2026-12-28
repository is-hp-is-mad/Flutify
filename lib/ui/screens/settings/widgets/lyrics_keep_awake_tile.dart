import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../widgets/flutify_dialog.dart';
import 'settings_section.dart';

/// "Keep the screen on in lyrics". Off by default.
class LyricsKeepAwakeTile extends StatelessWidget {
  const LyricsKeepAwakeTile({super.key});

  /// Before turning keep-awake on, warn about battery drain and the risk of
  /// OLED burn-in; turning it off needs no confirmation.
  static Future<void> _set(BuildContext context, bool value) async {
    final preferences = context.read<PreferencesProvider>();
    if (value) {
      final l10n = context.l10n;
      final confirmed = await showConfirmDialog(
        context,
        title: l10n.settingsLyricsKeepAwakeWarningTitle,
        message: l10n.settingsLyricsKeepAwakeWarningMessage,
        confirmLabel: l10n.settingsLyricsKeepAwakeEnable,
        icon: const Icon(Icons.warning_amber_rounded),
      );
      if (!confirmed) return;
    }
    preferences.update(preferences.prefs.copyWith(lyricsKeepScreenOn: value));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final value = context.select<PreferencesProvider, bool>(
      (p) => p.prefs.lyricsKeepScreenOn,
    );
    return SettingsSwitchTile(
      title: l10n.settingsLyricsKeepAwake,
      subtitle: l10n.settingsLyricsKeepAwakeSubtitle,
      value: value,
      onChanged: (v) => _set(context, v),
    );
  }
}
