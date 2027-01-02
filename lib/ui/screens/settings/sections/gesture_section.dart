import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../shell/shell_breakpoints.dart';
import '../widgets/settings_section.dart';

/// Swipe gestures on playlist / album track rows (phone layout). Both are off
/// by default.
class GestureSection extends StatelessWidget {
  const GestureSection({super.key});

  /// The desktop layout has no row swipes.
  static bool available(BuildContext context) =>
      !TvMode.isActive &&
      !ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);

  @override
  Widget build(BuildContext context) {
    if (!available(context)) return const SizedBox.shrink();
    final l10n = context.l10n;
    final preferences = context.read<PreferencesProvider>();
    final (swipeToPlayNext, swipeToLibrary) = context
        .select<PreferencesProvider, (bool, bool)>(
          (p) => (p.prefs.swipeToPlayNext, p.prefs.swipeToLibrary),
        );

    return SettingsSection(
      title: l10n.settingsGestureSection,
      children: [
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
      ],
    );
  }
}
