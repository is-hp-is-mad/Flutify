import 'package:flutter/material.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../shell/shell_breakpoints.dart';
import '../widgets/settings_section.dart';
import '../widgets/shortcuts_dialog.dart';

/// Entry to the keyboard shortcuts dialog. Only the desktop layout has
/// shortcuts, so the whole group is hidden in the phone layout.
class ShortcutsSection extends StatelessWidget {
  const ShortcutsSection({super.key});

  static bool available(BuildContext context) =>
      !TvMode.isActive &&
      ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);

  @override
  Widget build(BuildContext context) {
    if (!available(context)) return const SizedBox.shrink();
    return SettingsSection(
      // The row already says what it is; no group title
      title: '',
      children: [
        SettingsTile(
          title: context.l10n.settingsShortcuts,
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          onTap: () => ShortcutsDialog.show(context),
        ),
      ],
    );
  }
}
