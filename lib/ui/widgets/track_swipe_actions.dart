import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/theme/md3e_colors.dart';
import '../../l10n/l10n.dart';
import '../../models/track.dart';
import '../../providers/library_provider.dart';
import '../../providers/playback_provider.dart';
import '../../providers/preferences_provider.dart';
import '../shell/shell_breakpoints.dart';
import 'toast/app_toast.dart';

/// 歌单 / 专辑曲目行的滑动手势（设置页「自定义功能」开启后生效，只在手机布局）：
/// 右滑「下个播放」，左滑加入音乐库（已在库中则移出），两者都同步到 Spotify 账号。
///
/// [trailingOverride] 替换左滑操作（自建歌单的左滑仍是移出歌单）。
/// 两个开关都关闭、桌面布局或 [enabled] 为 false 时原样返回 [child]。
class TrackSwipeGestures extends StatelessWidget {
  final SpotifyTrack track;
  final Widget child;
  final bool enabled;
  final TrackSwipeAction? trailingOverride;

  const TrackSwipeGestures({
    super.key,
    required this.track,
    required this.child,
    this.enabled = true,
    this.trailingOverride,
  });

  /// 当前是否会给曲目行加滑动手势（调用方据此决定是否保留旧的 Dismissible）。
  static bool active(BuildContext context) {
    final (
      playNext,
      library,
    ) = context.select<PreferencesProvider?, (bool, bool)>(
      (p) =>
          (p?.prefs.swipeToPlayNext ?? false, p?.prefs.swipeToLibrary ?? false),
    );
    return (playNext || library) &&
        !ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);
  }

  @override
  Widget build(BuildContext context) {
    final (
      playNext,
      library,
    ) = context.select<PreferencesProvider?, (bool, bool)>(
      (p) =>
          (p?.prefs.swipeToPlayNext ?? false, p?.prefs.swipeToLibrary ?? false),
    );
    if (!enabled ||
        track.id.isEmpty ||
        ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      return child;
    }
    final saved = context.select<LibraryProvider, bool>(
      (l) => l.isLiked(track.id),
    );
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // 白底上原色绿对比不足，图标改用加深版
    final green = theme.brightness == Brightness.light
        ? MD3EColors.spotifyGreenOnLight
        : MD3EColors.spotifyGreen;

    // Spotify 风格：品牌绿实心圆配黑色图标，背后一道从边缘渐隐的绿色光带
    final leading = playNext
        ? TrackSwipeAction(
            icon: Icons.playlist_play_rounded,
            iconColor: Colors.black,
            circleColor: MD3EColors.spotifyGreen,
            backgroundColor: green,
            semanticLabel: l10n.toastPlayNext,
            onTriggered: () {
              context.read<PlaybackProvider>().playNext(track);
              AppToast.show(
                context,
                l10n.toastPlayNext,
                icon: Icons.playlist_play_rounded,
                tone: ToastTone.success,
                duration: const Duration(seconds: 2),
              );
            },
          )
        : null;
    final trailing =
        trailingOverride ??
        (library
            // Spotify 的爱心：未点赞是绿色空心爱心，已点赞是绿色实心爱心（再滑即取消）
            ? TrackSwipeAction(
                icon: saved
                    ? Icons.favorite_rounded
                    : Icons.favorite_border_rounded,
                iconColor: green,
                circleColor: scheme.surfaceContainerHighest,
                backgroundColor: green,
                semanticLabel: saved ? l10n.likeRemove : l10n.likeAdd,
                onTriggered: () {
                  context.read<LibraryProvider>().toggleLike(track);
                  AppToast.show(
                    context,
                    saved ? l10n.toastLikeRemoved : l10n.toastLikeAdded,
                    icon: saved
                        ? Icons.favorite_border_rounded
                        : Icons.favorite_rounded,
                    tone: ToastTone.success,
                    duration: const Duration(seconds: 2),
                  );
                },
              )
            : null);
    if (leading == null && trailing == null) return child;
    return TrackSwipeActions(
      leading: leading,
      trailing: trailing,
      child: child,
    );
  }
}

/// 曲目行左右滑动出的操作（手势参照 Apple Music 7.0 `SwipeActionsConfig`，外观为 Spotify 风格）。
///
/// 行跟手滑开，露出边缘的圆形按钮：滑过「按钮宽度 + 剩余宽度 20%」或快速甩出时整行滑出并执行；
/// 只滑开一段则按位置（30%）和松手速度停在按钮宽度或收回，再点圆形按钮执行，点行本身、
/// 往回滑或滚动列表收起。执行后行弹回原位。
/// 与水平方向夹角 30° 以内的拖动（含触控板双指滑动）才算滑动，斜着滚列表不会误触。
/// 同一时间只有一行处于滑开状态：开始滑另一行时，之前滑开的那行自动收起。
/// [leading] 在行左侧（向右滑露出），[trailing] 在行右侧（向左滑露出），都可为 null。
class TrackSwipeActions extends StatefulWidget {
  final TrackSwipeAction? leading;
  final TrackSwipeAction? trailing;
  final Widget child;

  const TrackSwipeActions({
    super.key,
    this.leading,
    this.trailing,
    required this.child,
  });

  @override
  State<TrackSwipeActions> createState() => _TrackSwipeActionsState();
}

/// 一侧的操作：圆形按钮的图标与颜色，以及触发时的回调。
class TrackSwipeAction {
  final IconData icon;
  final Color iconColor;
  final Color circleColor;

  /// 露出区域的光带颜色：从行边缘向内渐隐，滑到可触发时加深；为 null 时透明。
  final Color? backgroundColor;
  final String semanticLabel;
  final VoidCallback onTriggered;

  const TrackSwipeAction({
    required this.icon,
    required this.iconColor,
    required this.circleColor,
    this.backgroundColor,
    required this.semanticLabel,
    required this.onTriggered,
  });
}

class _TrackSwipeActionsState extends State<TrackSwipeActions>
    with SingleTickerProviderStateMixin {
  static const double _circle = 44;

  // 以下比例取自 Apple Music 7.0 的 SwipeActionsConfig 默认值。
  /// 停留展开宽度占行宽的比例（AM actionWidthFraction）。
  static const double _revealFraction = 0.25;

  /// 整行滑出的触发点：停留宽度之外再滑过剩余宽度的这一比例（AM fullSwipeRatio）。
  static const double _fullSwipeRatio = 0.2;

  /// 松手时滑开超过停留宽度的这一比例就停在展开（AM snapThresholdFraction）。
  static const double _snapFraction = 0.3;

  /// 松手速度超过「停留宽度/秒」时按甩动方向多走一档（AM snapVelocityThreshold）。
  static const double _snapVelocity = 1;

  /// 甩出执行：速度超过「行宽 × 6 /秒」且已滑开停留宽度的 30%（AM fullSwipeVelocityThreshold）。
  static const double _fullSwipeVelocity = 6;
  static const double _fullSwipeMinDrag = 0.3;

  /// 甩出速度阈值按行宽计算时，行宽最多按这个宽度算（约为大屏手机的逻辑宽度）。
  /// 桌面窄窗口 / 平板的行宽可到近 800，「行宽 × 6」接近 4800px/s，
  /// 鼠标和触控板几乎甩不到；封顶后各种宽度都和手机上一样约 2500px/s 就能甩出。
  static const double _flingReferenceWidth = 420;

  /// 与水平方向夹角小于这个角度的拖动才算滑动（AM angleThresholdDegrees）。
  static const double _angleDegrees = 30;

  /// 临界阻尼弹簧：展开 / 滑出刚度 400，收回刚度 1500（AM animationStiffness / closeAnimationStiffness）。
  static final _openSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 400,
  );
  static final _closeSpring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 1500,
  );

  late final AnimationController _settle;

  double _dx = 0;
  double _width = 1;
  bool _armed = false;
  bool _dragging = false;
  ScrollPosition? _scroll;

  /// 当前滑开（或正在滑动）的那一行。
  static _TrackSwipeActionsState? _openRow;

  /// 停留展开时露出的宽度（圆形按钮 + 两侧留白），随行宽缩放。
  double get _revealExtent => (_width * _revealFraction).clamp(76.0, 112.0);

  double get _triggerExtent =>
      _revealExtent + (_width - _revealExtent) * _fullSwipeRatio;

  TrackSwipeAction? get _active => _dx > 0
      ? widget.leading
      : _dx < 0
      ? widget.trailing
      : null;

  @override
  void initState() {
    super.initState();
    // 不能懒创建：从未滑过的行在列表回收时会在 dispose 里才去找 TickerMode 祖先而断言
    _settle = AnimationController.unbounded(vsync: this)
      ..addListener(() => setState(() => _dx = _settle.value));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 和 AM 的 CloseSwipeActionsOnScroll 一样：列表一滚动就收起滑开的行
    final scroll = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (scroll != _scroll) {
      _scroll?.isScrollingNotifier.removeListener(_onScroll);
      _scroll = scroll?..isScrollingNotifier.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    if (_openRow == this) _openRow = null;
    _scroll?.isScrollingNotifier.removeListener(_onScroll);
    _settle.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (_scroll?.isScrollingNotifier.value == true && !_dragging && _dx != 0) {
      _animateTo(0);
    }
  }

  void _onStart(DragStartDetails _) {
    final previous = _openRow;
    if (previous != null && previous != this && previous.mounted) {
      previous._animateTo(0);
    }
    _openRow = this;
    _dragging = true;
  }

  void _onUpdate(DragUpdateDetails d) {
    _settle.stop();
    var next = (_dx + d.primaryDelta!).clamp(-_width, _width);
    if (widget.leading == null && next > 0) next = 0;
    if (widget.trailing == null && next < 0) next = 0;
    final armed = next.abs() >= _triggerExtent;
    if (armed != _armed) HapticFeedback.mediumImpact();
    setState(() {
      _dx = next;
      _armed = armed;
    });
  }

  void _onEnd(DragEndDetails d) {
    _dragging = false;
    final v = d.primaryVelocity ?? 0;
    final action = _active;
    if (action == null) {
      _animateTo(0, velocity: v);
      return;
    }
    final reveal = _revealExtent;
    final extent = _dx.abs();
    final flung =
        v.abs() > _fullSwipeVelocity * math.min(_width, _flingReferenceWidth) &&
        v.sign == _dx.sign &&
        extent > reveal * _fullSwipeMinDrag;
    if (_armed || flung) return _fire(action, velocity: v);
    // AM 的停靠规则：滑过 30% 算一档，松手够快再按甩动方向多走一档（往回甩就收起）
    var step = (extent / reveal + 1 - _snapFraction).floor();
    if (v.abs() > _snapVelocity * reveal) step += (v.sign * _dx.sign).round();
    _animateTo(step.clamp(0, 1) * _dx.sign * reveal, velocity: v);
  }

  void _onCancel() {
    _dragging = false;
    _animateTo(0);
  }

  /// 执行后整行先滑出到行宽，再快速收回原位。
  void _fire(TrackSwipeAction action, {double velocity = 0}) {
    final side = _dx == 0 ? 1.0 : _dx.sign;
    action.onTriggered();
    _armed = true;
    _animateTo(side * _width, velocity: velocity).whenComplete(() {
      if (!mounted) return;
      _armed = false;
      _animateTo(0);
    });
  }

  TickerFuture _animateTo(double target, {double velocity = 0}) {
    if (target == 0 && _openRow == this) _openRow = null;
    if (target == 0) _armed = false;
    _settle.value = _dx;
    final future = _settle.animateWith(
      SpringSimulation(
        target == 0 ? _closeSpring : _openSpring,
        _dx,
        target,
        velocity,
      ),
    );
    // 弹簧停在容差内而非精确值：收尾对齐，回到 0 时才能卸掉背景、恢复点按
    future.whenCompleteOrCancel(() {
      if (mounted && !_settle.isAnimating && (_dx - target).abs() < 1) {
        setState(() => _dx = target);
      }
    });
    return future;
  }

  @override
  Widget build(BuildContext context) {
    final action = _active;
    final open = _dx != 0;
    return LayoutBuilder(
      builder: (context, constraints) {
        _width = constraints.maxWidth;
        return RawGestureDetector(
          behavior: HitTestBehavior.translucent,
          gestures: {
            _AngledHorizontalDragRecognizer:
                GestureRecognizerFactoryWithHandlers<
                  _AngledHorizontalDragRecognizer
                >(
                  () => _AngledHorizontalDragRecognizer(
                    maxAngle: _angleDegrees * math.pi / 180,
                    debugOwner: this,
                  ),
                  (r) => r
                    ..onStart = _onStart
                    ..onUpdate = _onUpdate
                    ..onEnd = _onEnd
                    ..onCancel = _onCancel,
                ),
          },
          child: Stack(
            children: [
              if (action != null)
                Positioned.fill(child: _background(context, action)),
              Transform.translate(
                offset: Offset(_dx, 0),
                child: open
                    ? Stack(
                        children: [
                          // 展开时点行先收起，不触发播放
                          IgnorePointer(child: widget.child),
                          Positioned.fill(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _animateTo(0),
                            ),
                          ),
                        ],
                      )
                    : widget.child,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _background(BuildContext context, TrackSwipeAction action) {
    final leading = _dx > 0;
    final extent = _dx.abs();
    // 圆形按钮跟着露出的宽度长大，到停留宽度时为完整大小
    final grow = (extent / _revealExtent).clamp(0.0, 1.0);
    final scale = _armed ? 1.12 : 0.6 + 0.4 * grow;
    final circle = Semantics(
      button: true,
      label: action.semanticLabel,
      child: GestureDetector(
        onTap: () => _fire(action),
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 120),
          child: Container(
            width: _circle,
            height: _circle,
            decoration: BoxDecoration(
              color: action.circleColor,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 8,
                  offset: const Offset(0, 2),
                ),
              ],
            ),
            child: Icon(action.icon, color: action.iconColor, size: 24),
          ),
        ),
      ),
    );
    return Align(
      alignment: leading ? Alignment.centerLeft : Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            width: extent,
            decoration: _glow(action.backgroundColor, leading),
            alignment: Alignment.center,
            child: OverflowBox(
              maxWidth: double.infinity,
              child: Opacity(opacity: grow, child: circle),
            ),
          ),
        ),
      ),
    );
  }

  /// 行边缘最浓、向内渐隐的光带；越过触发点时整体加深，提示松手即执行。
  BoxDecoration? _glow(Color? color, bool leading) {
    if (color == null) return null;
    final edge = _armed ? 0.55 : 0.32;
    final inner = _armed ? 0.22 : 0.06;
    return BoxDecoration(
      gradient: LinearGradient(
        begin: leading ? Alignment.centerLeft : Alignment.centerRight,
        end: leading ? Alignment.centerRight : Alignment.centerLeft,
        colors: [
          color.withValues(alpha: edge),
          color.withValues(alpha: inner),
        ],
      ),
    );
  }
}

/// 只接受与水平方向夹角小于 [maxAngle] 的拖动；更斜的拖动留给纵向列表滚动。
///
/// 鼠标拖动不会滚动列表（[ScrollBehavior.dragDevices] 默认不含鼠标），列表不参与竞争，
/// 行上的点按识别器移出容差后这里是唯一的竞争者，手势竞技场会直接判给它，
/// 所以斜着拖鼠标也能滑开，不需要对鼠标单独放宽角度。
class _AngledHorizontalDragRecognizer extends HorizontalDragGestureRecognizer {
  _AngledHorizontalDragRecognizer({required this.maxAngle, super.debugOwner});

  final double maxAngle;

  /// 本次手势从按下（或触控板双指开始）以来的累计位移。
  Offset _moved = Offset.zero;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _moved = Offset.zero;
    super.addAllowedPointer(event);
  }

  // 触控板双指滑动（macOS / Windows 精确式触控板）走 PointerPanZoom 事件，没有 PointerDown
  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    _moved = Offset.zero;
    super.addAllowedPointerPanZoom(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      _moved += event.delta;
    } else if (event is PointerPanZoomUpdateEvent) {
      _moved += event.panDelta;
    }
    super.handleEvent(event);
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      ) &&
      math.atan2(_moved.dy.abs(), _moved.dx.abs()) < maxAngle;
}
