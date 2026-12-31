import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_ui.dart' show Hy, HyperTheme, SpringValue;
import 'package:provider/provider.dart';

import '../../../core/perf_flags.dart';
import '../../../core/platform/flutify_platform.dart';
import '../../../l10n/l10n.dart';
import '../../../providers/playback_provider.dart';
import '../../../theme/flutify_tokens.dart';
import '../../widgets/connect/connect_actions.dart';
import '../../widgets/hyper_surface.dart';
import '../../widgets/liquid_glass.dart';
import '../../widgets/mini_player.dart';
import '../../widgets/mini_player_frame.dart';
import '../desktop/desktop_window.dart';
import 'ios_glass_navigation.dart';

/// Collapse state driven by vertical page scrolling: scrolling down to read
/// collapses the bottom bar, it only expands again back at the top, and
/// scrolling back up keeps it collapsed.
class FloatingBarFold extends ValueNotifier<bool> {
  FloatingBarFold() : super(false);

  /// How far to scroll down in total before collapsing, so slight finger jitter
  /// doesn't collapse it.
  static const double _threshold = 24;
  double _travel = 0;

  /// After a manual expand, the scroll in progress (usually momentum) no longer
  /// collapses the bar; this resets when the next scroll starts.
  bool _held = false;

  /// Expands on tapping the round button or switching tabs.
  void expand() {
    _travel = 0;
    _held = true;
    value = false;
  }

  /// For `NotificationListener<ScrollNotification>`; doesn't stop the
  /// notification.
  bool handle(ScrollNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis != Axis.vertical) return false;
    if (notification is ScrollStartNotification) {
      // Each mouse wheel notch sends a ScrollStart without dragDetails;
      // resetting on those would mean small wheel steps never reach the
      // collapse threshold.
      if (notification.dragDetails != null) _travel = 0;
      _held = false;
      return false;
    }
    if (notification is! ScrollUpdateNotification) return false;
    if (metrics.pixels <= metrics.minScrollExtent) {
      _travel = 0;
      value = false;
      return false;
    }
    final delta = notification.scrollDelta ?? 0;
    if (_held || metrics.outOfRange) return false;
    if (delta <= 0) {
      _travel = 0;
      return false;
    }
    _travel += delta;
    if (_travel > _threshold) value = true;
    return false;
  }
}

/// Floating bottom bar shared by iOS, Android and narrow desktop windows:
/// a mini player capsule + a three-item navigation pill (layout and motion of
/// Apple Music on iOS 26).
///
/// - Expanded: 16 margin on each side, the player (56 high) above the
///   navigation (64 high) with an 8 gap;
/// - Collapsing on scroll down: the navigation pill shrinks left into a round
///   button for the current tab, a search button splits off at the right end,
///   and the other items fade out. The player sinks between the two round
///   buttons and narrows, and the heart and progress line fold away. Scrolling
///   back to the top or tapping a round button expands it along the same path.
///   Everything is spring-driven;
/// - Each edge of the selected capsule follows its own spring, so it stretches
///   while moving and bounces as it settles; while moving or dragging the
///   capsule lifts, magnifies the content below and lights up its edge.
///
/// Material, icons and colors match [HyperBottomBar]. The height reported to
/// Scaffold is fixed at the expanded height, so collapsing doesn't change the
/// page's bottom padding.
class AndroidFloatingBar extends StatefulWidget {
  const AndroidFloatingBar({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    this.fold,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  /// Collapse state driven by page scrolling; when null the bar can only stay
  /// expanded.
  final FloatingBarFold? fold;

  static const int searchIndex = 1;

  static bool get platformSupported =>
      !kIsWeb &&
      const {
        TargetPlatform.android,
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }.contains(defaultTargetPlatform);

  static bool enabled(BuildContext context) =>
      platformSupported &&
      context.tokens.hyperMaterial &&
      // The system's bar can't fold: it covers the plain one.
      !context.tokens.useImmersiveGlass;

  @override
  State<AndroidFloatingBar> createState() => _AndroidFloatingBarState();
}

class _AndroidFloatingBarState extends State<AndroidFloatingBar>
    with TickerProviderStateMixin {
  static const double _margin = 16;
  static const double _gap = 8;
  static const double _bottomGap = 12;
  static const double _playerHeight = 56;
  static const double _navHeight = 64;
  static const double _dock = 56; // folded button diameter = player height
  static const double _inset = 3; // selected capsule inset from the pill edge
  static const double _iconSize = 26;
  static const double _labelHeight = Hy.footnote * 1.2;

  // Collapse progress: one spring for the navigation (shrinking, splitting) and
  // one for the player (sinking), with the player half a beat behind.
  late final _fold = SpringValue(
    this,
    value: _foldTarget,
    damping: 0.86,
    response: 0.42,
  );
  late final _sink = SpringValue(
    this,
    value: _foldTarget,
    damping: 0.82,
    response: 0.5,
  );

  // Left and right edges of the selected capsule (in items). The leading edge
  // is fast and the trailing one slow, so it stretches while moving; damping
  // below 1 makes it bounce when it settles.
  late final _left = SpringValue(this, value: widget.selectedIndex.toDouble());
  late final _right = SpringValue(this, value: widget.selectedIndex + 1.0);

  /// The capsule lifts while dragging.
  late final _lift = SpringValue(this, damping: 0.6, response: 0.3);

  /// Tab shown by the left round button when collapsed: the current tab, or the
  /// previous non-search tab while on the search page.
  late int _anchor = widget.selectedIndex == AndroidFloatingBar.searchIndex
      ? 0
      : widget.selectedIndex;

  /// Capsule position while following the finger (in items); null when not
  /// dragging.
  double? _drag;

  double get _foldTarget => (widget.fold?.value ?? false) ? 1 : 0;

  @override
  void initState() {
    super.initState();
    widget.fold?.addListener(_onFold);
  }

  @override
  void didUpdateWidget(AndroidFloatingBar old) {
    super.didUpdateWidget(old);
    if (old.fold != widget.fold) {
      old.fold?.removeListener(_onFold);
      widget.fold?.addListener(_onFold);
      _onFold();
    }
    if (old.selectedIndex != widget.selectedIndex) {
      final i = widget.selectedIndex;
      if (i != AndroidFloatingBar.searchIndex) _anchor = i;
      _settle(i, forward: i > old.selectedIndex);
      // Expand when the tab changes (while collapsed, tabs can only be changed
      // via the search button).
      widget.fold?.expand();
    }
  }

  @override
  void dispose() {
    widget.fold?.removeListener(_onFold);
    _fold.dispose();
    _sink.dispose();
    _left.dispose();
    _right.dispose();
    _lift.dispose();
    super.dispose();
  }

  void _onFold() {
    final to = _foldTarget;
    if (context.reduceMotion) {
      _fold.c.value = to;
      _sink.c.value = to;
      return;
    }
    _fold.to(to);
    _sink.to(to, response: to == 1 ? 0.5 : 0.42);
  }

  void _settle(int i, {required bool forward}) {
    if (context.reduceMotion) {
      _left.c.value = i.toDouble();
      _right.c.value = i + 1.0;
      return;
    }
    _left.to(
      i.toDouble(),
      damping: forward ? 0.7 : 0.62,
      response: forward ? 0.45 : 0.32,
    );
    _right.to(
      i + 1.0,
      damping: forward ? 0.62 : 0.7,
      response: forward ? 0.32 : 0.45,
    );
  }

  void _expand() => widget.fold?.expand();

  void _dragStart() {
    if (!context.reduceMotion) _lift.to(1);
  }

  void _dragUpdate(DragUpdateDetails d, double item) {
    final to = ((_drag ?? widget.selectedIndex.toDouble()) + d.delta.dx / item)
        .clamp(0.0, 2.0);
    _left.c.value = to;
    _right.c.value = to + 1;
    setState(() => _drag = to);
  }

  void _dragEnd() {
    final to = _drag?.round();
    final from = _drag ?? widget.selectedIndex.toDouble();
    setState(() => _drag = null);
    _lift.to(0);
    if (to == null) return;
    if (to != widget.selectedIndex) {
      widget.onSelected(to);
    } else {
      _settle(to, forward: from < to);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final items = FlutifyPlatform.isIOS
        ? IosGlassNavigation.itemsFor(context)
        : [
            (l10n.navHome, Icons.home_outlined, Icons.home_filled),
            (l10n.navSearch, Icons.search_rounded, Icons.search_rounded),
            (
              l10n.navLibrary,
              Icons.library_music_outlined,
              Icons.library_music_rounded,
            ),
          ];
    final hasTrack = context.select<PlaybackProvider, bool>(
      (p) => p.currentTrack != null,
    );
    final hasPlayer = ConnectActions.showRemote(context) || hasTrack;
    final bottom = MediaQuery.paddingOf(context).bottom + _bottomGap;
    final height = bottom + _navHeight + (hasPlayer ? _gap + _playerHeight : 0);
    final player = MiniPlayerDock(fold: _sink.c, child: const MiniPlayer());

    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, constraints) => AnimatedBuilder(
          animation: Listenable.merge([
            _fold.c,
            _sink.c,
            _left.c,
            _right.c,
            _lift.c,
          ]),
          child: FlutifyPlatform.isIOS ? _appear(context, player) : player,
          builder: (context, player) => _layout(
            context,
            items: items,
            width: constraints.maxWidth,
            height: height,
            bottom: bottom,
            player: hasPlayer ? player : null,
          ),
        ),
      ),
    );
  }

  // The dock inserts the whole player on first playback. Its inner
  // AnimatedSwitcher only animates subsequent changes, so animate the
  // insertion here, keeping the UIKit surface mounted throughout.
  Widget _appear(BuildContext context, Widget player) {
    if (context.reduceMotion) return player;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 420),
      curve: Curves.easeOutBack,
      child: player,
      builder: (context, t, child) => Opacity(
        key: const ValueKey('floating-bar-entrance'),
        opacity: t.clamp(0.0, 1.0),
        child: Transform.translate(
          offset: Offset(0, 14 * (1 - t)),
          child: Transform.scale(
            alignment: Alignment.bottomCenter,
            scale: 0.92 + 0.08 * t,
            child: child,
          ),
        ),
      ),
    );
  }

  Widget _surface(BuildContext context, double height, Widget child) {
    final tokens = context.tokens;
    if (tokens.hyperMaterial) {
      return HyperBlendSurface(
        material: HyperBlendSurface.bar(context),
        borderRadius: BorderRadius.circular(height / 2),
        bloom: HyperBlendSurface.barBloom(context),
        shadow: true,
        child: child,
      );
    }
    // UIKit clamps the capsule radius to half the current height. A stable
    // creation parameter keeps the same platform view throughout the spring.
    final radius = BorderRadius.circular(tokens.squareCorners ? 10 : 32);
    return LiquidGlass(
      borderRadius: radius,
      child: tokens.useNativeGlass
          ? child
          : ColoredBox(
              color: Theme.of(context).colorScheme.surface.withValues(
                alpha: (0.5 + tokens.glassOpacity * 0.5),
              ),
              child: child,
            ),
    );
  }

  Widget _layout(
    BuildContext context, {
    required List<(String, IconData, IconData)> items,
    required double width,
    required double height,
    required double bottom,
    required Widget? player,
  }) {
    final dark = HyperTheme.isDark(context);
    final tokens = context.tokens;
    final colorScheme = Theme.of(context).colorScheme;
    final ios = FlutifyPlatform.isIOS;
    final ink = ios ? colorScheme.onSurface : Hy.text(dark);
    final activeInk = ios ? colorScheme.primary : ink;
    final capsuleColor = dark
        ? const Color(0x1fffffff)
        : const Color(0x0f000000);
    final index = widget.selectedIndex;
    final selected = _drag?.round() ?? index;

    // The spring may overshoot slightly: position follows the overshoot, while
    // opacity and toggles are computed within [0, 1].
    final t = _fold.value.clamp(-0.1, 1.1);
    final s = _sink.value.clamp(-0.1, 1.1);
    // The spring settles within a tolerance of its target: treat values near 0
    // as fully expanded so no extra search button is stacked on top.
    final folded = t < 0.01 ? 0.0 : t.clamp(0.0, 1.0);
    final open = folded < 0.5;

    final margin = ios ? math.max(_margin, (width - 480) / 2) : _margin;
    final navBottom = height - bottom;
    final full = Rect.fromLTRB(
      margin,
      navBottom - _navHeight,
      width - margin,
      navBottom,
    );
    final leftDock = Rect.fromLTWH(margin, navBottom - _dock, _dock, _dock);
    final rightDock = Rect.fromLTWH(
      width - margin - _dock,
      navBottom - _dock,
      _dock,
      _dock,
    );
    final pill = Rect.lerp(full, leftDock, t)!;
    // The search button splits off the right end of the pill.
    final search = Rect.lerp(
      Rect.fromLTWH(full.right - _navHeight, full.top, _navHeight, _navHeight),
      rightDock,
      t,
    )!;
    final searchAlpha = (folded / 0.3).clamp(0.0, 1.0);

    final item = (full.width - 2 * _inset) / items.length;
    double slotCenter(int i) => full.left + _inset + item * (i + 0.5);
    final iconOpen = full.top + (_navHeight - _iconSize - _labelHeight) / 2;
    final iconTop = _lerp(iconOpen, leftDock.center.dy - _iconSize / 2, t);

    // Selected capsule: flattens when stretched and grows taller when squeezed
    // (jelly effect), and scales up slightly when lifted.
    final edgeLeft = full.left + _inset + _left.value * item;
    final edgeRight = full.left + _inset + _right.value * item;
    final stretch = ((edgeRight - edgeLeft) / item - 1).clamp(-0.3, 1.0);
    final squash = (_navHeight - 2 * _inset) * 0.08 * stretch;
    final velocity = (_left.c.velocity + _right.c.velocity).abs() / 2;
    final lift =
        math.max(_lift.value.clamp(0.0, 1.2), (velocity / 6).clamp(0.0, 1.0)) *
        (1 - folded);
    final capsuleOpen = Rect.fromLTRB(
      edgeLeft,
      full.top + _inset + squash,
      edgeRight,
      full.bottom - _inset - squash,
    );
    final capsule = Rect.lerp(
      capsuleOpen.inflate(2 * lift),
      leftDock.deflate(_inset),
      t,
    )!;
    final capsuleAlpha = (1 - folded * 1.5).clamp(0.0, 1.0);

    final pillContent = <Widget>[
      if (capsuleAlpha > 0)
        Positioned.fromRect(
          rect: capsule.shift(-pill.topLeft),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: capsuleColor.withValues(
                alpha: capsuleColor.a * capsuleAlpha,
              ),
              borderRadius: BorderRadius.circular(capsule.shortestSide / 2),
            ),
          ),
        ),
      for (final (i, (label, icon, selectedIcon)) in items.indexed)
        ..._item(
          center: _lerp(slotCenter(i), leftDock.center.dx, t) - pill.left,
          iconTop: iconTop - pill.top,
          width: item,
          icon: i == selected ? selectedIcon : icon,
          label: label,
          ink: i == selected ? activeInk : ink,
          iconAlpha: i == _anchor
              ? 1
              : (1 - folded / (i == AndroidFloatingBar.searchIndex ? 0.3 : 0.5))
                    .clamp(0.0, 1.0),
          labelAlpha: (1 - folded * 2.5).clamp(0.0, 1.0),
        ),
      // Tap targets: one per item when expanded; once collapsed, tapping
      // anywhere on the round button expands.
      if (open)
        for (final (i, (label, _, _)) in items.indexed)
          Positioned(
            left: slotCenter(i) - item / 2 - pill.left,
            width: item,
            top: 0,
            bottom: 0,
            child: Semantics(
              button: true,
              selected: i == index,
              label: label,
              child: MouseRegion(
                cursor: SystemMouseCursors.click,
                child: GestureDetector(
                  key: ValueKey('floating-bar-tab-$i'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onSelected(i),
                ),
              ),
            ),
          )
      else
        Positioned.fill(
          child: Semantics(
            button: true,
            label: items[_anchor].$1,
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: const ValueKey('floating-bar-expand'),
                behavior: HitTestBehavior.opaque,
                onTap: _expand,
              ),
            ),
          ),
        ),
    ];

    return Stack(
      clipBehavior: Clip.none,
      children: [
        // Same bottom gradient as the original bottom bar, backing the content
        // below the navigation.
        Positioned(
          key: const ValueKey('floating-bar-scrim'),
          left: 0,
          right: 0,
          bottom: 0,
          height: bottom + _navHeight,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    colorScheme.surface.withAlpha(0),
                    colorScheme.surface.withAlpha(120),
                  ],
                ),
              ),
            ),
          ),
        ),
        Positioned.fromRect(
          key: const ValueKey('floating-bar-nav'),
          rect: pill,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragStart: open ? (_) => _dragStart() : null,
            onHorizontalDragUpdate: open ? (d) => _dragUpdate(d, item) : null,
            onHorizontalDragEnd: open ? (_) => _dragEnd() : null,
            onHorizontalDragCancel: open ? _dragEnd : null,
            child: _surface(
              context,
              pill.height,
              SizedBox.expand(child: Stack(children: pillContent)),
            ),
          ),
        ),
        if (searchAlpha > 0)
          Positioned.fromRect(
            key: const ValueKey('floating-bar-search'),
            rect: search,
            child: IgnorePointer(
              ignoring: searchAlpha < 0.5,
              child: Opacity(
                opacity: searchAlpha,
                child: Semantics(
                  button: true,
                  selected: index == AndroidFloatingBar.searchIndex,
                  label: items[AndroidFloatingBar.searchIndex].$1,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        widget.onSelected(AndroidFloatingBar.searchIndex);
                        _expand();
                      },
                      child: _surface(
                        context,
                        search.height,
                        Stack(
                          fit: StackFit.expand,
                          children: [
                            if (index == AndroidFloatingBar.searchIndex)
                              Padding(
                                padding: const EdgeInsets.all(_inset),
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    color: capsuleColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                              ),
                            ExcludeSemantics(
                              child: Icon(
                                items[AndroidFloatingBar.searchIndex].$2,
                                size: _iconSize,
                                color: index == AndroidFloatingBar.searchIndex
                                    ? activeInk
                                    : ink,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (lift > 0.01)
          Positioned.fromRect(
            key: const ValueKey('floating-bar-lens'),
            rect: capsuleOpen.inflate(4 * lift),
            child: ValueListenableBuilder<bool>(
              valueListenable: DesktopWindow.fullscreenTransition,
              builder: (context, transitioning, _) => _SliderLens(
                size: capsuleOpen.inflate(4 * lift).size,
                lift: lift.clamp(0.0, 1.0),
                refract:
                    !tokens.useNativeGlass &&
                    !transitioning &&
                    !tokens.powerSaving &&
                    !PerfFlags.noBackdrop &&
                    !context.reduceMotion,
              ),
            ),
          ),
        if (player != null)
          Positioned.fromRect(
            key: const ValueKey('floating-bar-player'),
            rect: _player(full, leftDock, rightDock, navBottom, s),
            child: player,
          ),
      ],
    );
  }

  /// When expanded, spans the space between the side margins above the
  /// navigation; when collapsed, sits between the two round buttons aligned to
  /// their bottom.
  Rect _player(
    Rect full,
    Rect leftDock,
    Rect rightDock,
    double navBottom,
    double s,
  ) {
    final open = Rect.fromLTRB(
      full.left,
      full.top - _gap - _playerHeight,
      full.right,
      full.top - _gap,
    );
    final docked = Rect.fromLTRB(
      leftDock.right + _gap,
      navBottom - _playerHeight,
      math.max(leftDock.right + _gap, rightDock.left - _gap),
      navBottom,
    );
    return Rect.lerp(open, docked, s)!;
  }

  List<Widget> _item({
    required double center,
    required double iconTop,
    required double width,
    required IconData icon,
    required String label,
    required Color ink,
    required double iconAlpha,
    required double labelAlpha,
  }) => [
    if (iconAlpha > 0)
      Positioned(
        left: center - _iconSize,
        width: _iconSize * 2,
        top: iconTop,
        height: _iconSize,
        child: ExcludeSemantics(
          child: Opacity(
            opacity: iconAlpha,
            child: Icon(icon, size: _iconSize, color: ink),
          ),
        ),
      ),
    if (labelAlpha > 0)
      Positioned(
        left: center - width / 2,
        width: width,
        top: iconTop + _iconSize,
        child: ExcludeSemantics(
          child: Opacity(
            opacity: labelAlpha,
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: ink, fontSize: Hy.footnote, height: 1.2),
            ),
          ),
        ),
      ),
  ];

  static double _lerp(double a, double b, double t) => a + (b - a) * t;
}

/// The lifted selected capsule: magnifies the icons and background below
/// (refraction), and its edge lights up with the lift.
class _SliderLens extends StatelessWidget {
  const _SliderLens({
    required this.size,
    required this.lift,
    required this.refract,
  });

  final Size size;
  final double lift;

  /// No magnification in battery saver mode, with background blur off or with
  /// reduced motion; only the edge highlight is drawn.
  final bool refract;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      fit: StackFit.expand,
      children: [
        if (refract)
          RawMagnifier(
            size: size,
            magnificationScale: 1 + 0.1 * lift,
            decoration: const MagnifierDecoration(shape: StadiumBorder()),
          ),
        CustomPaint(painter: _LensRimPainter(lift)),
      ],
    ),
  );
}

class _LensRimPainter extends CustomPainter {
  const _LensRimPainter(this.lift);

  final double lift;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(size.shortestSide / 2),
    );
    canvas.drawRRect(
      rrect,
      Paint()..color = Colors.white.withValues(alpha: 0.06 * lift),
    );
    // Light comes from the top left: the top-left edge is brightest, the middle
    // darker, and the bottom-right edge has a faint reflection.
    canvas.drawRRect(
      rrect.deflate(0.6),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Colors.white.withValues(alpha: 0.7 * lift),
            Colors.white.withValues(alpha: 0.12 * lift),
            Colors.white.withValues(alpha: 0.45 * lift),
          ],
          stops: const [0, 0.5, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(_LensRimPainter old) => old.lift != lift;
}
