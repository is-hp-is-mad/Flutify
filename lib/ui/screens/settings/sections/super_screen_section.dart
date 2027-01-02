import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../l10n/l10n.dart';
import '../../../../services/super_screen/super_screen_controls.dart';
import '../../../widgets/app_button.dart';
import '../../../widgets/app_modal.dart';
import '../../../widgets/flutify_dialog.dart';
import '../../../widgets/super_screen/super_screen_settings_list.dart';
import '../../player/super_screen_page.dart';
import '../widgets/settings_section.dart';

/// Super screen lyrics: open it, adjust its look, and choose other displays.
///
/// Hidden where the super screen isn't available (iOS, tests).
class SuperScreenSection extends StatelessWidget {
  const SuperScreenSection({super.key});

  static bool available(BuildContext context) {
    try {
      return context.read<SuperScreenControls?>() != null;
    } on ProviderNotFoundException {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!available(context)) return const SizedBox.shrink();
    final l10n = context.l10n;
    final chevron = Icon(
      Icons.chevron_right_rounded,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSection(
          title: l10n.superScreenTitle,
          footer: l10n.superScreenIntro,
          children: [
            SettingsTile(
              title: SuperScreenPage.isElsewhere(context)
                  ? l10n.superScreenStop
                  : l10n.superScreenOpen,
              trailing: chevron,
              onTap: () => SuperScreenPage.open(context),
            ),
            SettingsTile(
              title: l10n.superScreenAdjust,
              trailing: chevron,
              onTap: () => _adjust(context),
            ),
          ],
        ),
        if (!TvMode.isActive) const SuperScreenDisplayList(),
      ],
    );
  }

  static Future<void> _adjust(BuildContext context) => showAppDialog<void>(
    context: context,
    builder: (context) => FlutifyDialog(
      title: context.l10n.superScreenTitle,
      content: const SizedBox(
        width: 460,
        child: SingleChildScrollView(child: SuperScreenSettingsList()),
      ),
      actions: [
        AppButton.filled(
          onPressed: () => Navigator.pop(context),
          child: Text(context.l10n.commonClose),
        ),
      ],
    ),
  );
}
