import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

/// 所在页面被菜单、底部面板这类弹层盖住时，把 [child] 定格成一张图，之后每帧只画这张图。
///
/// 安卓用 Impeller，没有光栅缓存：弹层的背景模糊每帧都要先把下面整页重画一遍，
/// 播放页的柔光玻璃、歌词、封面全都跟着重算，菜单和分享面板滑动时每帧都超时。
/// 盖住的这段时间下面的内容反正看不清，定格后只多付一帧截图的开销。
///
/// 弹层关掉后，只在它的退场动画还在播时继续定格（下面不跟着每帧重画），动画一停就恢复实时绘制；
/// 下面这些情况不等退场动画，立刻恢复，免得露出盖上时那张旧图：
/// - 根 Navigator 没装 [createObserver] 建的观察者，不知道退场还要多久；
/// - 子树里的 Navigator 换了页面（从播放页、菜单点进专辑 / 艺人：先关弹层再在 Tab 里压栈）；
/// - 用户又按下了屏幕（切 Tab、滚动列表）；
/// - 最长等 [maxHold]，以防退场动画迟迟不停。
///
/// 从「⋯」菜单点「分享」时菜单关掉、面板弹出在同一帧，中间不会解冻。
/// 定格期间子树里要变样的东西（「⋯」按钮随菜单淡出 / 淡入）调用 [refresh] 重截一张。
/// 被不透明的页面整个盖住（播放页全屏）时丢掉截图，再露出来时按当时的样子重截。
/// 子树里有平台视图时截不了图，照常绘制。
class FreezeWhenCovered extends StatefulWidget {
  const FreezeWhenCovered({
    super.key,
    required this.child,
    this.enabled = true,
    this.maxHold = const Duration(milliseconds: 600),
  });

  final Widget child;
  final bool enabled;

  /// 弹层关掉后最多再定格多久（等它的退场动画）。
  final Duration maxHold;

  /// 建一个装在根 Navigator 上的观察者（`MaterialApp.navigatorObservers`，每个 Navigator 一个，
  /// 在 State 里建一次）：记下正在退场的弹层，下面的页面据此只在退场动画期间保持定格。
  static NavigatorObserver createObserver() => _ExitObserver();

  /// 定格期间子树里有东西要变样：按 [context] 所在处当前的样子重截一张。没在定格时什么都不做。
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

/// 定格页面里随弹层变化的不透明度（「⋯」按钮、艺人页「i」按钮在弹层展开时淡出、收回时淡入）。
///
/// 每帧都重截会把整页又画回去，这里只在变化够大（[step]）或到头（0 / 1）时重截，
/// 一次淡入淡出最多重截三四次，定格的图里不会留下按钮的残影或按下的样子。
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

/// 记下根 Navigator 上被弹出、退场动画还在播的路由。
class _ExitObserver extends NavigatorObserver with ChangeNotifier {
  /// 每个 Navigator 上装的那一个；任何回调里登记，弹层出栈时一定已经登记过。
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

  /// 是否还有弹层在退场。
  bool get exiting {
    // 已经销毁的路由（navigator 变成 null）顺手清掉
    _exiting.removeWhere((r) => !identical(r.navigator, navigator));
    return _exiting.isNotEmpty;
  }
}

class _FreezeWhenCoveredState extends State<FreezeWhenCovered> {
  final _controller = SnapshotController();

  /// 弹层已关、正在等它退场。
  bool _holding = false;
  Timer? _holdLimit;

  /// 定格期间子树里的 Navigator 换过页面：截图已经过时，露出来时不再等。
  bool _stale = false;
  bool _shown = true;
  _ExitObserver? _observer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final shown = TickerMode.valuesOf(context).enabled;
    if (shown != _shown) {
      _shown = shown;
      // 被不透明的页面整个盖住时不画；再露出来时重截，不拿盖上那一刻的旧图顶着。
      // 盖上时不清：那一帧旧图层还挂着，清了会白白把整页重截一遍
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
