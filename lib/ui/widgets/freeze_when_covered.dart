import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// When the page is covered by a sheet such as a menu or bottom panel, freezes
/// [child] into a single image and only paints that image every frame
/// afterwards.
///
/// Android uses Impeller, which has no raster cache: the sheet's background
/// blur has to repaint the whole page underneath every frame, recomputing the
/// player screen's soft glass, lyrics and cover, so every frame overruns while
/// the menu or share panel slides. While covered the content underneath can't
/// be seen clearly anyway, and freezing only costs one frame of snapshotting.
///
/// After the sheet closes, the freeze continues only while its exit animation
/// is still playing (so what's underneath doesn't repaint every frame), and
/// live painting resumes as soon as the animation stops. In these cases it
/// resumes immediately without waiting for the exit animation, so the stale
/// image from when it was covered never shows:
/// - The root Navigator has no observer from [createObserver] installed, so
///   there is no way to know how long the exit will take;
/// - A Navigator in the subtree changed pages (going to an album / artist from
///   the player screen or a menu: the sheet closes first, then the page is
///   pushed in the tab);
/// - The user touched the screen again (switching tabs, scrolling a list);
/// - At most [maxHold] has passed, in case the exit animation never stops.
///
/// When tapping "Share" in the "⋯" menu, the menu closes and the panel pops up
/// in the same frame, so there is no unfreeze in between. Anything in the
/// subtree that needs to change while frozen (the "⋯" button fading out / in
/// with the menu) calls [refresh] to retake the snapshot. When fully covered by
/// an opaque page (the full-screen player screen) the snapshot is dropped and
/// retaken as things look when it is uncovered again. Subtrees containing
/// platform views can't be snapshotted and paint normally.
class FreezeWhenCovered extends StatefulWidget {
  const FreezeWhenCovered({
    super.key,
    required this.child,
    this.enabled = true,
    this.maxHold = const Duration(milliseconds: 600),
  });

  final Widget child;
  final bool enabled;

  /// How much longer to stay frozen after the sheet closes (waiting for its
  /// exit animation).
  final Duration maxHold;

  /// Creates an observer to install on the root Navigator
  /// (`MaterialApp.navigatorObservers`, one per Navigator, created once in a
  /// State): it records sheets that are exiting, so pages underneath stay
  /// frozen only during the exit animation.
  static NavigatorObserver createObserver() => _ExitObserver();

  /// Something in the subtree needs to change while frozen: retakes the
  /// snapshot as things currently look where [context] is. Does nothing when
  /// not frozen.
  static void refresh(BuildContext context) {
    var state = context.findAncestorStateOfType<_FreezeWhenCoveredState>();
    while (state != null) {
      state._refresh();
      state = state.context.findAncestorStateOfType<_FreezeWhenCoveredState>();
    }
  }

  @override
  State<FreezeWhenCovered> createState() => _FreezeWhenCoveredState();
}

/// Opacity that changes with a sheet inside a frozen page (the "⋯" button and
/// the artist page's "i" button fade out when a sheet opens and fade in when it
/// closes).
///
/// Retaking the snapshot every frame would repaint the whole page again, so
/// this only retakes it when the change is large enough ([step]) or reaches an
/// end (0 / 1). A fade in or out retakes at most three or four times, and the
/// frozen image never keeps a ghost of the button or its pressed look.
class FreezeOpacityFollower {
  FreezeOpacityFollower({this.step = 0.3});

  final double step;
  double _captured = 1;

  void update(BuildContext context, double opacity) {
    final v = opacity.clamp(0.0, 1.0);
    if (v == _captured) return;
    if (v > 0 && v < 1 && (v - _captured).abs() < step) return;
    _captured = v;
    FreezeWhenCovered.refresh(context);
  }
}

/// Records routes popped from the root Navigator whose exit animation is still
/// playing.
class _ExitObserver extends NavigatorObserver with ChangeNotifier {
  /// The single observer installed on each Navigator; it registers itself in
  /// any callback, so it is always registered by the time a sheet is popped.
  static final _byNavigator = Expando<_ExitObserver>();

  static _ExitObserver? of(NavigatorState nav) {
    final o = _byNavigator[nav];
    return o != null && identical(o.navigator, nav) ? o : null;
  }

  final _exiting = <TransitionRoute<dynamic>>{};

  void _register() {
    final nav = navigator;
    if (nav != null) _byNavigator[nav] = this;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _register();

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _register();

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _register();

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _register();
    if (route is! TransitionRoute<dynamic>) return;
    final animation = route.animation;
    if (animation == null || animation.status != AnimationStatus.reverse) {
      return;
    }
    _exiting.add(route);
    void onStatus(AnimationStatus status) {
      if (status == AnimationStatus.reverse) return;
      animation.removeStatusListener(onStatus);
      if (_exiting.remove(route)) notifyListeners();
    }

    animation.addStatusListener(onStatus);
  }

  /// Whether any sheet is still exiting.
  bool get exiting {
    // Clean up routes that have already been disposed (navigator became null)
    // while at it.
    _exiting.removeWhere((r) => !identical(r.navigator, navigator));
    return _exiting.isNotEmpty;
  }
}

class _FreezeWhenCoveredState extends State<FreezeWhenCovered> {
  final _controller = SnapshotController();

  /// The sheet has closed and we're waiting for it to finish exiting.
  bool _holding = false;
  Timer? _holdLimit;

  /// A Navigator in the subtree changed pages while frozen: the snapshot is
  /// stale, so don't wait when uncovered.
  bool _stale = false;
  bool _shown = true;
  _ExitObserver? _observer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown != _shown) {
      _shown = shown;
      // Don't paint while fully covered by an opaque page; retake when
      // uncovered instead of showing the stale image from when it was covered.
      // Don't clear when covered: the old layer from that frame is still
      // attached, and clearing would just retake a snapshot of the whole page
      // for nothing.
      if (shown && _controller.allowSnapshotting) _controller.clear();
    }
    _update();
  }

  @override
  void didUpdateWidget(FreezeWhenCovered oldWidget) {
    super.didUpdateWidget(oldWidget);
    _update();
  }

  void _update() {
    if (!widget.enabled) {
      _thaw();
      return;
    }
    final covered = !(ModalRoute.isCurrentOf(context) ?? true);
    if (covered) {
      _stopHolding();
      _controller.allowSnapshotting = true;
      return;
    }
    if (!_controller.allowSnapshotting || _holding) return;
    final nav = Navigator.maybeOf(context);
    final observer = nav == null ? null : _ExitObserver.of(nav);
    if (_stale || observer == null || !observer.exiting) {
      _thaw();
      return;
    }
    _holding = true;
    _observer = observer..addListener(_onExitChanged);
    GestureBinding.instance.pointerRouter.addGlobalRoute(_onPointer);
    _holdLimit = Timer(widget.maxHold, _thaw);
  }

  void _onExitChanged() {
    if (!(_observer?.exiting ?? false)) _thaw();
  }

  void _onPointer(PointerEvent event) {
    if (event is PointerDownEvent) _thaw();
  }

  bool _onNavigation(NavigationNotification notification) {
    if (_holding) {
      _thaw();
    } else if (_controller.allowSnapshotting) {
      _stale = true;
    }
    return false;
  }

  void _stopHolding() {
    if (!_holding) return;
    _holding = false;
    _holdLimit?.cancel();
    _holdLimit = null;
    _observer?.removeListener(_onExitChanged);
    _observer = null;
    GestureBinding.instance.pointerRouter.removeGlobalRoute(_onPointer);
  }

  void _thaw() {
    _stopHolding();
    _stale = false;
    if (mounted) _controller.allowSnapshotting = false;
  }

  void _refresh() {
    if (_controller.allowSnapshotting) _controller.clear();
  }

  @override
  void dispose() {
    _stopHolding();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<NavigationNotification>(
        onNotification: _onNavigation,
        child: SnapshotWidget(
          controller: _controller,
          mode: SnapshotMode.permissive,
          autoresize: true,
          child: widget.child,
        ),
      );
}
