import 'package:flutter/material.dart';

/// Back / forward history of the content area (the ‹ › buttons in the
/// desktop top bar).
///
/// Navigator itself only has a back stack; as a [NavigatorObserver] this
/// records pages popped by "back" and re-pushes them with their original
/// builder on forward. The rules match a browser:
/// - Back: pop the current page and put it on the forward stack;
/// - Forward: take a page off the forward stack and reopen it;
/// - The user opens any new page: clear the forward stack.
class ContentHistory extends NavigatorObserver with ChangeNotifier {
  final List<WidgetBuilder> _forward = [];
  bool _replaying = false;
  bool _goingBack = false;

  bool get canGoBack => navigator?.canPop() ?? false;
  bool get canGoForward => _forward.isNotEmpty;

  void back() {
    final nav = navigator;
    if (nav == null || !nav.canPop()) return;
    _goingBack = true;
    nav.pop();
    _goingBack = false;
  }

  void forward() {
    final nav = navigator;
    if (nav == null || _forward.isEmpty) return;
    final builder = _forward.removeLast();
    _replaying = true;
    nav.push(MaterialPageRoute<void>(builder: builder));
    _replaying = false;
  }

  /// Returns to the root page (tapping "Home" or tapping the current
  /// navigation item again), clearing the forward stack as well.
  void popToRoot() {
    navigator?.popUntil((route) => route.isFirst);
    _forward.clear();
    notifyListeners();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (!_replaying && route is PageRoute) _forward.clear();
    _notifyLater();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (_goingBack && route is MaterialPageRoute) _forward.add(route.builder);
    _notifyLater();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _notifyLater();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _notifyLater();

  /// Observer callbacks happen during Navigator build / layout, so notifying
  /// listeners to rebuild is deferred to the end of the frame.
  void _notifyLater() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
}
