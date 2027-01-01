import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../core/platform/tv_mode.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/preferences_provider.dart';
import '../app_button.dart';
import '../app_modal.dart';
import '../flutify_dialog.dart';
import '../keyboard_shortcuts.dart';
import 'super_screen_gestures.dart';
import 'super_screen_settings_list.dart';

/// The note before the super screen opens: how to leave, pause and skip.
class SuperScreenGuide extends StatefulWidget {
  const SuperScreenGuide({super.key});

  /// Shows the note unless the user turned it off; returns whether to open
  /// the super screen.
  static Future<bool> confirm(BuildContext context) async {
    if (!context.read<PreferencesProvider>().prefs.superScreen.showGuide) {
      return true;
    }
    return await showAppDialog<bool>(
          context: context,
          builder: (_) => const SuperScreenGuide(),
        ) ??
        false;
  }

  @override
  State<SuperScreenGuide> createState() => _SuperScreenGuideState();
}

class _SuperScreenGuideState extends State<SuperScreenGuide> {
  bool _skip = false;

  void _enter() {
    if (_skip) updateSuperScreen(context, (s) => s.copyWith(showGuide: false));
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final shortcuts = AppShortcuts.of(context);
    final rows = [
      (Icons.logout_rounded, SuperScreenHelp.exit(l10n)),
      (Icons.pause_rounded, SuperScreenHelp.pause(l10n, shortcuts)),
      (Icons.swipe_rounded, SuperScreenHelp.skip(l10n, shortcuts)),
      if (TvMode.isActive)
        (Icons.tune_rounded, l10n.superScreenHelpAdjustRemote)
      else
        (Icons.info_outline_rounded, l10n.superScreenHelpAgain),
    ];
    return FlutifyDialog(
      title: l10n.superScreenTitle,
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (icon, text) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      Icon(icon, size: 22, color: theme.colorScheme.primary),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(text, style: theme.textTheme.bodyMedium),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 4),
              Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: () => setState(() => _skip = !_skip),
                  borderRadius: BorderRadius.circular(12),
                  child: Row(
                    children: [
                      AppCheckbox(
                        value: _skip,
                        onChanged: (v) => setState(() => _skip = v ?? false),
                      ),
                      Expanded(
                        child: Text(
                          l10n.superScreenGuideSkip,
                          style: theme.textTheme.bodyMedium,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        AppButton.text(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.commonCancel),
        ),
        AppButton.filled(
          autofocus: true,
          onPressed: _enter,
          child: Text(l10n.superScreenEnter),
        ),
      ],
    );
  }
}
