import 'package:flutter/widgets.dart';

/// Shows [child] only once the enclosing overlay has settled, and removes it
/// before the overlay closes; draws nothing in between.
///
/// On Android, a platform view such as WebView has to start Chromium when it
/// is created during the few hundred milliseconds the overlay slides in, and
/// while it moves with the panel every frame must also be composited by the
/// system, so the overlay drops frames the whole way. Dragging the panel also
/// changes the animation value, but the overlay is still there, so the child
/// stays; it is only removed when the overlay is actually closed (no longer
/// the current route).
class RouteSettled extends StatefulWidget {
  const RouteSettled({super.key, required this.child});

  final Widget child;

  @override
  State<RouteSettled> createState() => _RouteSettledState();
}

class _RouteSettledState extends State<RouteSettled> {
  Animation<double>? _animation;
  ModalRoute<Object?>? _route;
  bool _settled = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route = ModalRoute.of(context);
    final animation = _route?.animation;
    if (identical(animation, _animation)) return;
    _animation?.removeStatusListener(_onStatus);
    _animation = animation?..addStatusListener(_onStatus);
    _settled =
        animation == null || animation.status == AnimationStatus.completed;
  }

  void _onStatus(AnimationStatus status) {
    final settled = switch (status) {
      AnimationStatus.completed => true,
      AnimationStatus.forward => _settled,
      AnimationStatus.reverse ||
      AnimationStatus.dismissed => _settled && (_route?.isCurrent ?? true),
    };
    if (settled != _settled && mounted) setState(() => _settled = settled);
  }

  @override
  void dispose() {
    _animation?.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _settled ? widget.child : const SizedBox.shrink();
}
