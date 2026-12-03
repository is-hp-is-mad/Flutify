import 'package:flutter/widgets.dart';

/// 所在弹层停稳后才放 [child]，收起前先拿掉；其间什么都不画。
///
/// 安卓上 WebView 这类平台视图在弹层滑入的几百毫秒里创建要启动 Chromium，
/// 跟着面板每帧移动时整帧还要和系统合成，弹层一路掉帧。拖动面板时动画值也会变，
/// 但弹层还在，这时不拿掉；只有弹层真的被关掉（不再是当前路由）才拿掉。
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
    _settled = animation == null || animation.status == AnimationStatus.completed;
  }

  void _onStatus(AnimationStatus status) {
    final settled = switch (status) {
      AnimationStatus.completed => true,
      AnimationStatus.forward => _settled,
      AnimationStatus.reverse || AnimationStatus.dismissed => _settled && (_route?.isCurrent ?? true),
    };
    if (settled != _settled && mounted) setState(() => _settled = settled);
  }

  @override
  void dispose() {
    _animation?.removeStatusListener(_onStatus);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _settled ? widget.child : const SizedBox.shrink();
}
