import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// App-wide state of the back gesture preview, set by the UI layer.
abstract final class BackGesturePreview {
  /// The switch in settings. When off, the back gesture works as before and
  /// the page only moves once the finger is lifted.
  static bool enabled = true;

  /// Whether a nested navigator (one per tab) is the one that "back" goes to.
  ///
  /// Every page offers itself for the gesture, including the ones of other
  /// tabs and those covered by the player: without this check the gesture
  /// would close a page that can't be seen.
  static bool Function(NavigatorState navigator)? nestedNavigatorAccepts;

  static bool _accepts(NavigatorState navigator) {
    if (!enabled) return false;
    final root = Navigator.maybeOf(navigator.context, rootNavigator: true);
    return root == null ||
        root == navigator ||
        (nestedNavigatorAccepts?.call(navigator) ?? true);
  }
}

/// How the page looks while the back gesture holds it.
enum BackGestureStyle {
  /// MD3E: the page shrinks into a rounded card and fades out, following the
  /// Material spec for predictive back.
  card,

  /// Soft glass: the page slides aside with the finger, like its normal
  /// transition.
  slide,
}

/// Page transition with Android's predictive back: while the finger moves in
/// from the edge, the page below is already visible; letting go early keeps the
/// current page.
///
/// Android reports the gesture from version 14 on; elsewhere this is just
/// [idle]. Compared with Flutter's own [PredictiveBackPageTransitionsBuilder]
/// it leaves covered and inactive tabs alone and has a soft glass look.
class BackGestureTransitionsBuilder extends PageTransitionsBuilder {
  /// The transition when no gesture is involved.
  final PageTransitionsBuilder idle;
  final BackGestureStyle style;

  const BackGestureTransitionsBuilder({
    required this.idle,
    required this.style,
  });

  @override
  Duration get transitionDuration => idle.transitionDuration;

  @override
  Duration get reverseTransitionDuration => idle.reverseTransitionDuration;

  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      idle.delegatedTransition;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _BackGesture(
    route: route,
    animation: animation,
    secondaryAnimation: secondaryAnimation,
    style: style,
    idle: (context) => idle.buildTransitions<T>(
      route,
      context,
      animation,
      secondaryAnimation,
      child,
    ),
    child: child,
  );
}

class _BackGesture extends StatefulWidget {
  final PageRoute<Object?> route;
  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final BackGestureStyle style;
  final WidgetBuilder idle;
  final Widget child;

  const _BackGesture({
    required this.route,
    required this.animation,
    required this.secondaryAnimation,
    required this.style,
    required this.idle,
    required this.child,
  });

  @override
  State<_BackGesture> createState() => _BackGestureState();
}

class _BackGestureState extends State<_BackGesture>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  /// The route's own animation stays just short of finished during the
  /// gesture. A finished route hides the page below it.
  static const double _held = 0.999;

  /// How far the page follows, as part of the screen width.
  static const double _slideReach = 0.5;

  // Material: 90% size, at most 1/20 of the width minus an 8 dp margin aside
  static const double _cardShrink = 0.1;
  static const double _cardMargin = 8;
  static const double _cardRadius = 32;
  static const double _scrim = 0.2;

  static const Curve _slideCurve = Cubic(0.2, 0.9, 0.2, 1);

  /// 0 = untouched, 1 = pulled as far as the system reports.
  late final AnimationController _amount;

  /// Set while this page holds the gesture, until it is let go.
  NavigatorState? _navigator;

  /// This page is the one being closed (or kept) by the current gesture.
  bool _engaged = false;
  bool _fromRight = false;

  @override
  void initState() {
    super.initState();
    _amount = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    );
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _navigator?.didStopUserGesture();
    _amount.dispose();
    super.dispose();
  }

  bool get _canStart {
    final route = widget.route;
    final navigator = route.navigator;
    return navigator != null &&
        route.isCurrent &&
        route.popGestureEnabled &&
        BackGesturePreview._accepts(navigator);
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_canStart) return false;
    _amount
      ..stop()
      ..value = backEvent.progress;
    setState(() {
      _engaged = true;
      _navigator = widget.route.navigator;
      _fromRight = backEvent.swipeEdge == SwipeEdge.right;
    });
    widget.route.handleStartBackGesture(progress: _held);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    if (_navigator != null) _amount.value = backEvent.progress;
  }

  @override
  void handleCancelBackGesture() {
    if (_navigator == null) return;
    // The page below has to stay visible until this one is back in place, so
    // the route is told only then
    _amount.animateTo(0, curve: Curves.easeOutCubic).then((_) {
      if (!mounted || _navigator == null) return;
      _navigator = null;
      widget.route.handleCancelBackGesture();
      setState(() => _engaged = false);
    });
  }

  @override
  void handleCommitBackGesture() {
    if (_navigator == null) return;
    _amount.stop();
    _navigator = null;
    widget.route.handleCommitBackGesture();
  }

  @override
  Widget build(BuildContext context) {
    final gesture = widget.route.navigator?.userGestureInProgressNotifier;
    if (gesture == null) return widget.idle(context);
    return ValueListenableBuilder(
      valueListenable: gesture,
      builder: (context, inProgress, _) {
        if (inProgress && _engaged) return _topPage(context);
        if (inProgress && widget.style == BackGestureStyle.card) {
          return _below();
        }
        return widget.idle(context);
      },
    );
  }

  /// The page under the finger, and its way out once the gesture is done.
  Widget _topPage(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => AnimatedBuilder(
      animation: Listenable.merge([_amount, widget.animation]),
      child: widget.child,
      builder: (context, child) {
        final width = constraints.maxWidth;
        // 1 during the gesture, down to 0 while the page leaves
        final left = widget.animation.value >= _held
            ? 1.0
            : widget.animation.value;
        switch (widget.style) {
          case BackGestureStyle.slide:
            final here = 1 - _amount.value * _slideReach;
            final dx = width * (1 - here * _slideCurve.flipped.transform(left));
            return ClipRect(
              child: Transform.translate(offset: Offset(dx, 0), child: child),
            );
          case BackGestureStyle.card:
            final amount = _amount.value;
            final out = Curves.easeOutCubic.transform(1 - left);
            final reach = (width / 20 - _cardMargin).clamp(0.0, width);
            final side = _fromRight ? -1 : 1;
            return Transform.translate(
              offset: Offset(side * (reach * amount + width * 0.1 * out), 0),
              child: Transform.scale(
                scale: 1 - _cardShrink * amount,
                child: Opacity(
                  opacity: (1 - out * 1.5).clamp(0.0, 1.0),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(_cardRadius * amount),
                    child: child,
                  ),
                ),
              ),
            );
        }
      },
    ),
  );

  /// The page that comes back, slightly dimmed until the gesture is done.
  Widget _below() => AnimatedBuilder(
    animation: widget.secondaryAnimation,
    child: widget.child,
    builder: (context, child) => DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        color: Colors.black.withValues(
          alpha: _scrim * widget.secondaryAnimation.value,
        ),
      ),
      child: child,
    ),
  );
}
