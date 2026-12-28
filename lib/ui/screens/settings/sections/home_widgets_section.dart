import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../services/widget/widget_bridge.dart';
import '../../../widgets/toast/app_toast.dart';
import '../widgets/settings_section.dart';

/// Home-screen widgets (Android): lists the 4 widgets; tapping "Add" places one
/// straight onto the home screen after the launcher's confirmation dialog.
///
/// On HyperOS the classic widgets are hidden in the "Android widgets" section
/// at the bottom of the widget list and are hard to find, so they can be added
/// directly here. The whole group is hidden without a widget bridge
/// (non-Android, tests).
class HomeWidgetsSection extends StatelessWidget {
  const HomeWidgetsSection({super.key});

  static bool available(BuildContext context) =>
      _bridge(context)?.canPin ?? false;

  static WidgetBridge? _bridge(BuildContext context) {
    try {
      return context.read<WidgetBridge?>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final bridge = _bridge(context);
    if (bridge == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;

    Widget tile(HomeWidgetStyle style, String title, String subtitle) =>
        SettingsTile(
          title: title,
          subtitle: subtitle,
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.add_to_home_screen_rounded, color: muted, size: 20),
              const SizedBox(width: 6),
              Text(l10n.homeWidgetAdd, style: TextStyle(color: muted)),
            ],
          ),
          onTap: () => _pin(context, bridge, style),
        );

    return SettingsSection(
      title: l10n.settingsHomeWidgetsSection,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Text(
            l10n.settingsHomeWidgetsSubtitle,
            style: TextStyle(color: muted, fontSize: 13),
          ),
        ),
        tile(
          HomeWidgetStyle.nowPlaying,
          l10n.homeWidgetNowPlaying,
          l10n.homeWidgetNowPlayingDesc,
        ),
        tile(
          HomeWidgetStyle.albumCard,
          l10n.homeWidgetAlbumCard,
          l10n.homeWidgetAlbumCardDesc,
        ),
        tile(
          HomeWidgetStyle.cover,
          l10n.homeWidgetCover,
          l10n.homeWidgetCoverDesc,
        ),
        tile(
          HomeWidgetStyle.upNext,
          l10n.homeWidgetUpNext,
          l10n.homeWidgetUpNextDesc,
        ),
      ],
    );
  }

  static Future<void> _pin(
    BuildContext context,
    WidgetBridge bridge,
    HomeWidgetStyle style,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final unsupported = context.l10n.homeWidgetPinUnsupported;
    // Once accepted, the launcher's dialog handles confirmation, so no message
    // here; only tell the user where to add it when the launcher doesn't
    // support it
    if (!await bridge.requestPin(style)) {
      AppToast.showOn(messenger, unsupported, tone: ToastTone.warning);
    }
  }
}
