import 'dart:async';

import 'package:flutter/widgets.dart';

/// Visibility switch and color source for the mobile shell "chrome" (bottom
/// navigation + mini player bar).
///
/// Full-screen immersive pages (the watch feed) request hiding when they become
/// the current page of their tab, and withdraw the request when they stop being
/// current (e.g. an album page is pushed on top) or are disposed. Pages with
/// their own background (artist, album) report it via [ShellBackdrop] when they
/// become current, and the chrome switches its brightness and background to
/// match. Requests are tracked per tab Navigator: the shell only looks at the
/// tab currently shown, so switching to another tab shows the chrome as usual.
class ShellChrome extends ChangeNotifier {
  ShellChrome._();

  static final ShellChrome instance = ShellChrome._();

  /// Requester → the Navigator it lives in.
  final Map<Object, NavigatorState> _hideRequests = {};

  /// [owner] requests ([hide] true) or withdraws hiding; [navigator] is the tab
  /// Navigator that owner lives in.
  void request(Object owner, NavigatorState? navigator, {required bool hide}) {
    final changed = hide && navigator != null
        ? _hideRequests[owner] != navigator
        : _hideRequests.containsKey(owner);
    if (!changed) return;
    if (hide && navigator != null) {
      _hideRequests[owner] = navigator;
    } else {
      _hideRequests.remove(owner);
    }
    notifyListeners();
  }

  /// Requester → its Navigator and page background; later reports come later.
  final Map<Object, (NavigatorState, Color)> _backdrops = {};

  /// [owner] reports ([color] non-null) or withdraws its page background.
  void setBackdrop(Object owner, NavigatorState? navigator, Color? color) {
    final next = navigator != null && color != null ? (navigator, color) : null;
    if (_backdrops[owner] == next) return;
    _backdrops.remove(owner);
    if (next != null) _backdrops[owner] = next;
    notifyListeners();
  }

  /// Background of the current page of [navigator] (the tab shown); null when
  /// no page reported one, in which case the chrome uses the app theme.
  Color? backdropFor(NavigatorState? navigator) {
    Color? color;
    for (final (owner, value) in _backdrops.values) {
      if (owner == navigator) color = value;
    }
    return color;
  }

  /// Whether any page on [navigator] (the tab shown) asks to hide the chrome.
  bool hiddenFor(NavigatorState? navigator) =>
      navigator != null && _hideRequests.containsValue(navigator);
}

/// Reports the page's background to the shell: takes effect while this page is
/// the current page of its tab, withdrawn when covered by another page or
/// disposed.
class ShellBackdrop extends StatefulWidget {
  /// Page background; null means this page uses the app theme and reports
  /// nothing.
  final Color? color;
  final Widget child;

  const ShellBackdrop({super.key, required this.color, required this.child});

  @override
  State<ShellBackdrop> createState() => _ShellBackdropState();
}

class _ShellBackdropState extends State<ShellBackdrop> {
  @override
  void dispose() {
    // Deferred to a microtask so the shell isn't told to rebuild while the tree
    // is being unmounted.
    final chrome = ShellChrome.instance;
    final owner = this;
    scheduleMicrotask(() => chrome.setBackdrop(owner, null, null));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // ModalRoute.isCurrentOf triggers a rebuild when the route stack changes.
    final isCurrent = ModalRoute.isCurrentOf(context) ?? true;
    final navigator = Navigator.maybeOf(context);
    final color = isCurrent ? widget.color : null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ShellChrome.instance.setBackdrop(this, navigator, color);
    });
    return widget.child;
  }
}
