import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../shell/shell_layout_controller.dart';

/// A separate nested Navigator for each bottom tab.
///
/// Detail pages are pushed here instead of onto the root Navigator, so the
/// mini player / desktop player bar stays visible while browsing any page
/// (Spotify behavior); each tab's browsing stack is also independent.
class TabNavigator extends StatelessWidget {
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget root;

  /// Only the current tab responds to the system back button.
  final bool active;

  /// On desktop, ContentHistory is attached for the top bar's back /
  /// forward.
  final List<NavigatorObserver> observers;

  const TabNavigator({
    super.key,
    required this.navigatorKey,
    required this.root,
    required this.active,
    this.observers = const [],
  });

  @override
  Widget build(BuildContext context) {
    return NavigatorPopHandler<Object?>(
      enabled: active,
      onPopWithResult: (_) {
        // The panel floating over the page goes first
        final layout = context.read<ShellLayoutController?>();
        if (layout?.backClosesPanel ?? false) return;
        navigatorKey.currentState?.maybePop();
      },
      child: Navigator(
        key: navigatorKey,
        observers: observers,
        onGenerateRoute: (settings) =>
            MaterialPageRoute(settings: settings, builder: (_) => root),
      ),
    );
  }
}
