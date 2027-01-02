import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../core/platform/tv_mode.dart';
import '../../../../core/platform/flutify_platform.dart';
import '../../../../l10n/l10n.dart';
import '../../../../services/widget/widget_bridge.dart';
import '../../../widgets/toast/app_toast.dart';
import '../widgets/settings_section.dart';

/// Home-screen widgets (Android) or cards (HarmonyOS): lists the 4 of them;
/// tapping "Add" places one straight onto the home screen after the launcher's
/// confirmation dialog, or opens the system's page for that card.
///
/// On HyperOS the classic widgets are hidden in the "Android widgets" section
/// at the bottom of the widget list and are hard to find, so they can be added
/// directly here. The whole group is hidden without a widget bridge (other
/// platforms, tests).
class HomeWidgetsSection extends StatelessWidget {
  const HomeWidgetsSection({super.key});

  static bool available(BuildContext context) =>
      !TvMode.isActive && (_bridge(context)?.canPin ?? false);

  /// The name of the group: HarmonyOS calls its widgets cards.
  static String title(AppLocalizations l10n) => FlutifyPlatform.isOhos
      ? l10n.settingsHomeCardsSection
      : l10n.settingsHomeWidgetsSection;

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
    if (bridge == null || TvMode.isActive) return const SizedBox.shrink();
    final l10n = context.l10n;
    // Other sizes than on Android, and another way to find them
    final cards = FlutifyPlatform.isOhos;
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
      title: title(l10n),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          child: Text(
            cards
                ? l10n.settingsHomeCardsSubtitle
                : l10n.settingsHomeWidgetsSubtitle,
            style: TextStyle(color: muted, fontSize: 13),
          ),
        ),
        tile(
          HomeWidgetStyle.nowPlaying,
          l10n.homeWidgetNowPlaying,
          cards ? l10n.homeCardNowPlayingDesc : l10n.homeWidgetNowPlayingDesc,
        ),
        tile(
          HomeWidgetStyle.albumCard,
          l10n.homeWidgetAlbumCard,
          cards ? l10n.homeCardAlbumCardDesc : l10n.homeWidgetAlbumCardDesc,
        ),
        tile(
          HomeWidgetStyle.cover,
          l10n.homeWidgetCover,
          l10n.homeWidgetCoverDesc,
        ),
        tile(
          HomeWidgetStyle.upNext,
          l10n.homeWidgetUpNext,
          cards ? l10n.homeCardUpNextDesc : l10n.homeWidgetUpNextDesc,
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
