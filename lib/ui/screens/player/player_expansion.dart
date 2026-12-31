import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';

import '../../../core/platform/flutify_platform.dart';
import '../../../core/render/clip_safe_fill.dart';
import '../../../theme/flutify_tokens.dart';
import '../../../theme/md3e_shapes.dart';
import '../../widgets/cover_image.dart';

/// Motion model for mini bar ↔ player screen (based on Apple Music; see
/// docs/apple-music-player-and-more-motion-analysis-and-plan.md §3, §7.2–7.4).
///
/// Every channel reads a single progress `P∈[0,1]` (= the route controller's
/// value; 0 = mini bar, 1 = player screen); there are no longer separate
/// CurvedAnimation / Hero timelines:
///
/// - The shell is the mini bar itself: at P=0 it has the mini bar's position,
///   corner radius and material, then grows outward, rather than a separate
///   panel rising from the bottom of the screen;
/// - The top edge moves linearly with P from the mini bar's top edge to the top
///   of the screen (1:1 with the finger while dragging);
/// - The sides, bottom edge and corner radius first grow within `[0, morphEnd]`
///   into a floating card with rounded corners and margins all round (AM
///   expansion frame-by-frame captures: the card keeps its margins and corners
///   all the way), then fill the screen within `[settleStart, 1]`;
/// - The player screen content is pinned to the card's top edge, scales
///   proportionally with the card's width and is clipped by its bottom edge,
///   rather than fading in in place;
/// - P itself is driven by springs (one set for expanding, one for collapsing),
///   inheriting the finger's velocity on release; every other channel is a
///   non-linear function of P, so the opacity channels never overshoot.
///
/// Note: apart from the MarqueeView/sheet structure, the values here are all
/// **[E] engineering candidates**, derived by comparing against the
/// `light-expand/collapse` frame-by-frame captures, not Apple's private
/// original parameters. AM collapses by "sliding down at full width and only
/// shrinking into a capsule at the bottom", which is asymmetric with expanding;
/// here collapsing retraces the expansion path, so the shape doesn't jump while
/// dragging or when reversing midway.
class PlayerExpansionMotion {
  PlayerExpansionMotion._();

  /// Used as the route duration only when animations are turned off (once the
  /// spring takes over, the route ignores it).
  static const duration = Duration(milliseconds: 600);
  static const reverseDuration = Duration(milliseconds: 480);

  /// Showing / hiding the mini bar (AnimatedSize) still uses this
  /// non-overshooting curve.
  static const curve = Cubic(0.22, 1.0, 0.36, 1.0);

  /// Morph phase: as P goes from 0 to this, the mini bar grows into a floating
  /// card (sides, bottom edge, corner radius). [E]
  static const double morphEnd = 0.5;

  /// Settle phase: as P goes from this to 1, the card's margins and corner
  /// radius shrink to 0 and it fills the screen. [E]
  static const double settleStart = 0.6;

  /// Margin between the floating card and the screen's sides and bottom (uses
  /// the mini bar's when the mini bar sits closer to the edge). [E]
  static const double cardInset = 8;

  /// Corner radius of the floating card (close to the iPhone screen's corner
  /// radius); back to 0 when fully expanded. [E]
  static const double sheetRadius = 36;

  /// Shadow the floating card casts on the page below (opacity at its
  /// strongest). [E]
  static const double cardShadow = 0.3;

  /// Expand spring: critically damped, response≈0.46 s (frame-by-frame
  /// captures: most of the travel is covered in about 0.2 s). [E]
  static final SpringDescription presentSpring =
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: _stiffness(0.46),
        ratio: 1,
      );

  /// Collapse spring: response≈0.36 s, critically damped (the opacity channels
  /// must not overshoot, and it must settle smoothly within sub-pixel tolerance
  /// in 0.59s). [E]
  static final SpringDescription dismissSpring =
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: _stiffness(0.36),
        ratio: 1,
      );

  // A short, lightly damped iOS spring. Keep the same simulation when the
  // finger lets go so the sheet and cover inherit a single release velocity.
  static final _iosPresent = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 410),
    bounce: 0.08,
  );
  static final _iosDismiss = SpringDescription.withDurationAndBounce(
    duration: const Duration(milliseconds: 340),
    bounce: 0.06,
  );

  static double _stiffness(double response) =>
      math.pow(2 * math.pi / response, 2).toDouble();

  /// Springs from [from] to [to]; [velocity] is in P per second. Snaps exactly
  /// to the end value to avoid stopping at 0.9996.
  ///
  /// - Expanding to 1: [morph]=1 and [float] has zero slope at the end;
  ///   `distance: 0.002` is kept so the page unlocks interaction in time at
  ///   ~0.62s;
  /// - Collapsing to 0: P=1 corresponds to ~700dp of travel, so the tolerance
  ///   is tightened to `0.0004` (< 0.3dp), working with [morph]'s soft-landing
  ///   tail, which removes the jolt where the capsule's last frame suddenly
  ///   collapsed from +2.6dp (~8px) to its resting height, while the total
  ///   duration stays at ~0.59s.
  static Simulation simulation({
    required double from,
    required double to,
    double velocity = 0,
  }) {
    final expanding = to >= from;
    return SpringSimulation(
      FlutifyPlatform.isIOS
          ? (expanding ? _iosPresent : _iosDismiss)
          : (expanding ? presentSpring : dismissSpring),
      from,
      to,
      velocity,
      snapToEnd: true,
      tolerance: expanding
          ? const Tolerance(distance: 0.002, velocity: 0.05)
          : const Tolerance(distance: 0.0004, velocity: 0.015),
    );
  }

  /// Whether to expand or collapse after release: decided by the position
  /// projected 0.18 s ahead at the current velocity, so a fast fling decides
  /// the direction outright. [velocity] is in P per second (upward expansion is
  /// positive). [E] Replaceable release rule.
  ///
  /// When [opening] is true the drag is pulling up from the mini bar: past 1/4
  /// it expands; otherwise it is pulling down from the player screen: pulling
  /// down 1/4 collapses it. Both directions need only a short drag, matching
  /// the feel of a sheet.
  static bool shouldExpand(
    double progress,
    double velocity, {
    bool opening = false,
  }) {
    if (velocity > 1.2) return true;
    if (velocity < -1.2) return false;
    final projected = progress + velocity * 0.18;
    return opening ? projected >= 0.25 : projected >= 0.75;
  }

  /// Morph-phase progress s∈[0,1]: 1 when P≥[morphEnd]. It starts fast and
  /// lands softly with zero slope over the last few pixels near P=0, so the 6×
  /// slope of [Curves.easeOutCubic] at P=0 doesn't amplify the remaining tail
  /// into an abrupt last-frame stop of the bottom bar's height and width.
  static double morph(double p) {
    // A folded phone bar is much narrower than the screen. Spread its
    // widening over the full drag to avoid a jump on the first few pixels.
    if (FlutifyPlatform.isIOS) return p * (2 - p);
    final u = (p / morphEnd).clamp(0.0, 1.0);
    const toeK = 0.015;
    final toe = (u / (u + toeK)) * (1 + toeK);
    return Curves.easeOutCubic.transform(u) * toe;
  }

  /// Float amount f∈[0,1]: 1 when P≤[settleStart] (full margins and corner
  /// radius), 0 at P=1 (fills the screen).
  static double float(double p) =>
      1 -
      Curves.easeInOut.transform(
        ((p - settleStart) / (1 - settleStart)).clamp(0.0, 1.0),
      );

  /// Shell geometry: the top edge is linear; the sides, bottom edge and corner
  /// radius first grow into a floating card, then fill the screen.
  ///
  /// Starts from the rect of any [source] (the wide expanded mini bar, or the
  /// narrow folded mini bar parked between two round buttons); each of the four
  /// edges is monotonic, exactly the mini bar at P=0 and exactly the full
  /// screen at P=1.
  static ({Rect bounds, double radius, double morph, double float}) geometry(
    double p,
    Rect source,
    Size size,
    double sourceRadius,
  ) {
    final s = morph(p);
    final f = float(p);
    // Each edge's margin to the screen edge: the mini bar's → the card's → 0
    double inset(double from) =>
        lerpDouble(from, math.min(from, cardInset), s)! * f;
    final bounds = Rect.fromLTRB(
      inset(source.left),
      lerpDouble(source.top, 0, p)!,
      size.width - inset(size.width - source.right),
      size.height - inset(size.height - source.bottom),
    );
    final radius = lerpDouble(sourceRadius, sheetRadius, s)! * f;
    return (bounds: bounds, radius: radius, morph: s, float: f);
  }

  /// Strength of the card shadow: fades in as it leaves the mini bar and fades
  /// out as it fills the screen.
  static double shadow(double p) => cardShadow * morph(p) * float(p);

  /// Opacity of the mini bar row (title / buttons).
  ///
  /// When collapsing, it starts appearing at the top edge once the shell is
  /// halfway (P≈0.5) and is fully shown when P≤[compactSettled], so the text is
  /// right on the mini bar as the shell lands back on it; when expanding it
  /// likewise leaves during the first half. [E]
  static double compactOpacity(double p) =>
      1 -
      Curves.easeInOut.transform(
        ((p - compactSettled) / (compactFadeEnd - compactSettled)).clamp(
          0.0,
          1.0,
        ),
      );

  /// The mini bar row starts leaving (expanding) / appearing (collapsing) here.
  static const double compactFadeEnd = 0.5;

  /// Below this the mini bar row is fully opaque.
  static const double compactSettled = 0.14;

  /// Reveal of each block of player screen content: appears only after the
  /// shell is past halfway, staggered from the mini bar row; the larger
  /// [start], the later.
  static double reveal(double p, [double start = 0]) {
    final from = (0.42 + start * 0.4).clamp(0.0, 0.95);
    return Curves.easeOut.transform(((p - from) / (1 - from)).clamp(0.0, 1.0));
  }

  /// Reveal of the player screen background (artwork color): spans almost the
  /// whole travel, so the mini bar's color blends smoothly into the player
  /// screen's. [E]
  static double backdrop(double p) =>
      Curves.easeInOut.transform((p / 0.75).clamp(0.0, 1.0));

  /// Artwork flight progress: runs over the whole travel, so the mini bar
  /// artwork flies all the way to the player screen artwork's position, rather
  /// than first growing at the bottom and then being carried up by the shell.
  /// [E]
  static double artwork(double p) => _artworkCurve.transform(p);

  static const Curve _artworkCurve = Cubic(0.3, 0.1, 0.25, 1);

  /// Soft-glass mini bar: the artwork color fades from transparent to opaque
  /// within P∈[0, this value], so the shell blends from glass all the way to
  /// the artwork color (and reveals the glass again when collapsing). [E]
  static const double dissolveEnd = 0.34;

  /// Presentation progress of the current player screen (read by the page below
  /// for scaling and dimming). 0 when there is no player screen.
  static final ValueNotifier<double> presentation = ValueNotifier(0);
}

/// What the pill looks like: its surface colour and the compact row that fades
/// back in while the full-screen player collapses into it.
typedef PlayerExpansionLook = ({Color color, Widget compactChild});

/// The mini bar's own material (soft glass): [surface] paints the same material
/// in a box of any size, and [row] is the row shown on the mini bar at rest
/// (without the artwork, with the same text color as on the mini bar).
///
/// With this, the shell is the mini bar itself at P=0, and the real mini bar is
/// hidden entirely while the player screen exists; as the shell grows, the
/// material blends into the artwork color and the row blends into white text on
/// it.
typedef PlayerPillMaterial = ({
  Widget Function(BuildContext context, BorderRadius radius) surface,
  Widget row,
});

class PlayerExpansionOrigin {
  const PlayerExpansionOrigin({
    required this.bounds,
    required this.color,
    required this.borderRadius,
    required this.compactChild,
    this.restartTitles,
    this.currentBounds,
    this.currentBorderRadius,
    this.currentLook,
    this.currentMaterial,
    this.artworkRect,
    this.setArtworkHidden,
    this.translucent = false,
  });

  final Rect bounds;

  /// The pill's colour and compact row at the moment the player opened.
  final Color color;
  final BorderRadius borderRadius;
  final Widget compactChild;
  final VoidCallback? restartTitles;

  /// The mini bar's live position and corner radius (so it doesn't fall back to
  /// the stale snapshot from the moment of opening while, e.g., the floating
  /// bottom bar's sink spring is still moving).
  final Rect? Function()? currentBounds;
  final BorderRadius? Function()? currentBorderRadius;

  /// Reads what the pill looks like right now. The track can change while the
  /// full-screen player covers the pill, so the collapse must land on the
  /// current track rather than the snapshot taken when the route was pushed.
  final PlayerExpansionLook Function()? currentLook;

  /// The mini bar's current material; null for an opaque mini bar or when there
  /// is no mini bar.
  final PlayerPillMaterial? Function()? currentMaterial;

  /// The current position (in Navigator coordinates) and URL of the mini bar
  /// artwork; null when there is no mini bar.
  final ({Rect rect, String imageUrl})? Function()? artworkRect;

  /// Hides the artwork in the mini bar while the player screen is on top: the
  /// artwork in flight is that artwork. When the mini bar provides a
  /// [PlayerPillMaterial], the whole bar is hidden: the shell is the bar
  /// itself.
  final ValueChanged<bool>? setArtworkHidden;

  /// The pill is see-through glass: the artwork colour must dissolve in over it near the pill instead of
  /// landing as a solid bar that turns to glass when the route ends.
  final bool translucent;

  Rect get liveBounds => currentBounds?.call() ?? bounds;

  BorderRadius get liveBorderRadius =>
      currentBorderRadius?.call() ?? borderRadius;

  PlayerExpansionLook get look =>
      currentLook?.call() ?? (color: color, compactChild: compactChild);

  PlayerPillMaterial? get material => currentMaterial?.call();
}

class PlayerExpansionSource extends StatefulWidget {
  const PlayerExpansionSource({
    super.key,
    required this.color,
    required this.borderRadius,
    required this.compactChild,
    required this.child,
    this.translucent = false,
    this.material,
  });

  final Color color;
  final BorderRadius borderRadius;
  final Widget compactChild;
  final Widget child;

  /// See [PlayerExpansionOrigin.translucent].
  final bool translucent;

  /// See [PlayerPillMaterial].
  final PlayerPillMaterial? material;

  static final _sources = Expando<_PlayerExpansionSourceState>();
  static final _artworkHidden = Expando<ValueNotifier<bool>>();

  static ValueNotifier<bool> _hiddenFor(NavigatorState navigator) =>
      _artworkHidden[navigator] ??= ValueNotifier(false);

  static Key titleKey(BuildContext context, Object trackKey) => ValueKey((
    trackKey,
    context
            .dependOnInheritedWidgetOfExactType<_MiniPlayerTitleScope>()
            ?.revision ??
        0,
  ));

  static PlayerExpansionOrigin? capture(BuildContext context) {
    final navigator = Navigator.of(context, rootNavigator: true);
    final source = _sources[navigator];
    if (source == null || !source.mounted) return null;
    final box = source.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return null;
    final navigatorBox = navigator.context.findRenderObject();
    final bounds =
        box.localToGlobal(Offset.zero, ancestor: navigatorBox) & box.size;
    final color = source.widget.color;
    final compactChild = source.widget.compactChild;
    return PlayerExpansionOrigin(
      bounds: bounds,
      color: color,
      borderRadius: source.widget.borderRadius,
      compactChild: compactChild,
      restartTitles: () => _sources[navigator]?._restartTitles(),
      translucent: source.widget.translucent,
      setArtworkHidden: (hidden) => _hiddenFor(navigator).value = hidden,
      currentBounds: () {
        final live = _sources[navigator];
        if (live == null || !live._active || !navigator.mounted) return null;
        final liveBox = live.context.findRenderObject();
        final navBox = navigator.context.findRenderObject();
        if (liveBox is! RenderBox ||
            !liveBox.attached ||
            !liveBox.hasSize ||
            navBox is! RenderBox ||
            !navBox.attached) {
          return null;
        }
        return MatrixUtils.transformRect(
          liveBox.getTransformTo(navBox),
          Offset.zero & liveBox.size,
        );
      },
      currentBorderRadius: () {
        final live = _sources[navigator];
        return live == null || !live._active ? null : live.widget.borderRadius;
      },
      artworkRect: () {
        final art = _sources[navigator]?._artwork;
        if (art == null || !art._active || !navigator.mounted) return null;
        final artBox = art.context.findRenderObject();
        final navBox = navigator.context.findRenderObject();
        if (artBox is! RenderBox ||
            !artBox.attached ||
            !artBox.hasSize ||
            navBox is! RenderBox) {
          return null;
        }
        return (
          rect: MatrixUtils.transformRect(
            artBox.getTransformTo(navBox),
            Offset.zero & artBox.size,
          ),
          imageUrl: art.widget.imageUrl,
        );
      },
      currentMaterial: () {
        final live = _sources[navigator];
        return live == null || !live._active ? null : live.widget.material;
      },
      currentLook: () {
        // Look the source up again: it is rebuilt with the new track, and may
        // even be replaced (local <-> remote mini player) while the route is up.
        final live = _sources[navigator];
        if (live == null || !live._active) {
          return (color: color, compactChild: compactChild);
        }
        return (
          color: live.widget.color,
          compactChild: live.widget.compactChild,
        );
      },
    );
  }

  @override
  State<PlayerExpansionSource> createState() => _PlayerExpansionSourceState();
}

class _PlayerExpansionSourceState extends State<PlayerExpansionSource> {
  bool _active = true;
  NavigatorState? _navigator;
  int _titleRevision = 0;
  _PlayerArtworkHeroState? _artwork;

  void _restartTitles() {
    if (mounted) setState(() => _titleRevision++);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _navigator = Navigator.of(context, rootNavigator: true);
    PlayerExpansionSource._sources[_navigator!] = this;
  }

  @override
  void activate() {
    super.activate();
    _active = true;
  }

  @override
  void deactivate() {
    _active = false;
    super.deactivate();
  }

  @override
  void dispose() {
    _active = false;
    if (_navigator != null &&
        PlayerExpansionSource._sources[_navigator!] == this) {
      PlayerExpansionSource._sources[_navigator!] = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // While the player screen is on top, pause the Tickers inside the mini bar
    // (such as the title marquee), and when there is a glass material hide the
    // real bar (at P=0 the shell paints this very mini bar; the real one still
    // takes up space and still receives gestures).
    final child = ValueListenableBuilder<bool>(
      valueListenable: PlayerExpansionSource._hiddenFor(_navigator!),
      child: widget.child,
      builder: (context, hidden, child) => TickerMode(
        enabled: !hidden,
        child: widget.material != null
            ? Opacity(opacity: hidden ? 0 : 1, child: child)
            : child!,
      ),
    );
    return _MiniPlayerTitleScope(
      source: this,
      revision: _titleRevision,
      child: child,
    );
  }
}

class _MiniPlayerTitleScope extends InheritedWidget {
  const _MiniPlayerTitleScope({
    required this.source,
    required this.revision,
    required super.child,
  });

  final _PlayerExpansionSourceState source;
  final int revision;

  @override
  bool updateShouldNotify(_MiniPlayerTitleScope oldWidget) =>
      revision != oldWidget.revision;
}

/// Player screen side: passes the flight state to the [PlayerArtworkHero] in
/// the page.
class _PlayerExpansionScope extends InheritedWidget {
  const _PlayerExpansionScope({
    required this.transition,
    required this.artworkHidden,
    required super.child,
  });

  final _PlayerExpansionTransitionState transition;
  final bool artworkHidden;

  @override
  bool updateShouldNotify(_PlayerExpansionScope oldWidget) =>
      artworkHidden != oldWidget.artworkHidden;
}

/// Player screen shell: mini bar rect → full screen; corner radius, clipping,
/// artwork and both content layers are all computed from the same P.
///
/// The optional drag callbacks hang on the shell itself (outside the route's
/// IgnorePointer), so it can be grabbed again mid-collapse.
class PlayerExpansionTransition extends StatefulWidget {
  const PlayerExpansionTransition({
    super.key,
    required this.animation,
    required this.origin,
    required this.child,
    this.onDragStart,
    this.onDragUpdate,
    this.onDragEnd,
  });

  final Animation<double> animation;
  final PlayerExpansionOrigin? origin;
  final Widget child;

  final VoidCallback? onDragStart;

  /// Vertical displacement (pixels, downward is positive).
  final ValueChanged<double>? onDragUpdate;

  /// Release velocity (pixels per second, downward is positive).
  final ValueChanged<double>? onDragEnd;

  @override
  State<PlayerExpansionTransition> createState() =>
      _PlayerExpansionTransitionState();
}

class _PlayerExpansionTransitionState extends State<PlayerExpansionTransition> {
  final _contentKey = GlobalKey();
  _PlayerArtworkHeroState? _target;

  void _handleAnimationStatus(AnimationStatus status) {
    // The title marquee restarts only after landing back on the mini bar, not
    // unpredictably right as the collapse begins.
    if (status == AnimationStatus.dismissed) {
      widget.origin?.restartTitles?.call();
    }
  }

  @override
  void initState() {
    super.initState();
    widget.animation.addStatusListener(_handleAnimationStatus);
  }

  @override
  void didUpdateWidget(PlayerExpansionTransition oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.animation != widget.animation) {
      oldWidget.animation.removeStatusListener(_handleAnimationStatus);
      widget.animation.addStatusListener(_handleAnimationStatus);
    }
  }

  @override
  void dispose() {
    widget.animation.removeStatusListener(_handleAnimationStatus);
    super.dispose();
  }

  /// Position of the player screen artwork in the content's own coordinates
  /// (excluding the shell's translation). From the previous frame's layout;
  /// stable at rest.
  ({Rect rect, String imageUrl})? _targetArtwork() {
    final target = _target;
    final content = _contentKey.currentContext?.findRenderObject();
    if (target == null || !target._active || content is! RenderBox) {
      return null;
    }
    final box = target.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    return (
      rect: MatrixUtils.transformRect(
        box.getTransformTo(content),
        Offset.zero & box.size,
      ),
      imageUrl: target.widget.imageUrl,
    );
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = context.reduceMotion;
    final targetCorner = context.tokens.corner(MD3EShapes.radiusExtraLarge);
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
        animation: widget.animation,
        child: widget.child,
        builder: (context, child) =>
            _frame(constraints.biggest, child!, reduceMotion, targetCorner),
      ),
    );
  }

  Widget _frame(
    Size size,
    Widget child,
    bool reduceMotion,
    double targetCorner,
  ) {
    final origin = widget.origin;
    final p = widget.animation.value.clamp(0.0, 1.0);
    // Read every frame: collapsing must land on the track playing right now and
    // the live capsule position, not the snapshot from when it opened.
    final look = origin?.look;
    final material = origin?.material;
    final liveBounds = origin?.liveBounds;
    // After rotating, the mini bar may have been unmounted and the position
    // recorded at open time lies outside the current screen: in that case don't
    // collapse toward off-screen; treat it as if there is no mini bar
    final screen = (Offset.zero & size).inflate(1);
    final sourceBounds =
        liveBounds != null &&
            screen.contains(liveBounds.topLeft) &&
            screen.contains(liveBounds.bottomRight)
        ? liveBounds
        : null;
    final sourceRadius = origin?.liveBorderRadius;

    late final Rect bounds;
    late final double radius;
    if (origin == null || sourceBounds == null || sourceRadius == null) {
      // No mini bar (remote switch, unmounted): don't fake a fixed capsule; the
      // whole page rises from the bottom.
      bounds = Offset(0, size.height * (1 - p)) & size;
      radius = PlayerExpansionMotion.sheetRadius * (1 - p);
    } else {
      final g = PlayerExpansionMotion.geometry(
        p,
        sourceBounds,
        size,
        sourceRadius.topLeft.x,
      );
      bounds = g.bounds;
      radius = g.radius;
    }
    // The player screen is laid out at full-screen size, pinned to the card's
    // top-left corner and scaled with the card's width: with card margins,
    // content isn't clipped at the sides.
    final scale = size.width <= 0 ? 1.0 : bounds.width / size.width;

    // Artwork flight: mini bar artwork → player screen artwork (at its position
    // after the shell's translation and scaling), over the whole travel.
    // [_targetArtwork] is read in the same frame's layout callback via the
    // [LayoutBuilder] placed after [surface], so the real target rect is
    // available from frame 0 of opening (including frame 0 of a swipe-up drag),
    // with no one-frame lag or thumbnail jump.
    final from = origin?.artworkRect?.call();
    final flying = !reduceMotion && from != null && p < 0.999;
    Widget? flight;
    if (flying) {
      // On iOS interpolate between the two actual cover frames. Using the
      // moving sheet as a destination would apply its translation twice.
      final matched = FlutifyPlatform.isIOS;
      final a = matched ? p : PlayerExpansionMotion.artwork(p);
      final maxTargetCorner = matched ? targetCorner : targetCorner * scale;
      flight = LayoutBuilder(
        builder: (context, _) {
          final to = _targetArtwork();
          var end = to?.rect;
          if (!matched && end != null) {
            end = Rect.fromLTWH(
              bounds.left + end.left * scale,
              bounds.top + end.top * scale,
              end.width * scale,
              end.height * scale,
            );
          }
          final rect = end == null ? from.rect : Rect.lerp(from.rect, end, a)!;
          final endRadius = end == null
              ? from.rect.shortestSide / 2
              : math.min(maxTargetCorner, end.shortestSide / 2);
          final cornerRadius = lerpDouble(
            from.rect.shortestSide / 2,
            endRadius,
            a,
          )!;
          final url = to?.imageUrl ?? from.imageUrl;
          return CustomSingleChildLayout(
            delegate: _ArtworkFlightDelegate(rect),
            child: IgnorePointer(
              child: Opacity(
                opacity: end == null ? 1 - a : 1,
                child: ClipRRect(
                  key: const ValueKey('player-artwork-flight'),
                  borderRadius: BorderRadius.circular(cornerRadius),
                  child: CoverImage(
                    url: url,
                    size: math.max(rect.width, 1),
                    cacheSize: 400,
                    filterQuality: FilterQuality.medium,
                  ),
                ),
              ),
            ),
          );
        },
      );
    }

    // Glass mini bar: the shell starts as glass, and the artwork color covers
    // it within [0, dissolveEnd].
    final translucent = origin?.translucent == true;
    final tint = translucent
        ? Curves.easeInOut.transform(
            (p / PlayerExpansionMotion.dissolveEnd).clamp(0.0, 1.0),
          )
        : 1.0;
    Widget color = ColoredBox(
      color: clipSafeFill(look?.color ?? const Color(0xFF3A3A42)),
    );
    if (translucent) {
      color = Opacity(
        key: const ValueKey('player-expansion-dissolve'),
        opacity: tint,
        child: color,
      );
    }

    final compactOpacity = origin == null
        ? 0.0
        : PlayerExpansionMotion.compactOpacity(p);
    Widget? row;
    if (look != null && compactOpacity > 0) {
      // With a glass material, the row blends from its mini bar look into white
      // text on the artwork color; without one, the real mini bar is still
      // underneath, so this row appears together with the artwork color to
      // avoid two rows of text overlapping.
      row = material == null
          ? look.compactChild
          : Stack(
              fit: StackFit.expand,
              children: [
                if (tint < 1)
                  Opacity(
                    key: const ValueKey('player-expansion-resting-row'),
                    opacity: 1 - tint,
                    child: material.row,
                  ),
                Opacity(
                  key: const ValueKey('player-expansion-tinted-row'),
                  opacity: tint,
                  child: look.compactChild,
                ),
              ],
            );
    }
    // Once fully expanded to fill the screen with zero corner radius, bypass
    // the anti-aliased ClipPath clipping; also don't wrap the full-screen
    // player containing a BackdropGroup in a RepaintBoundary, which avoids
    // blurry artwork and text from offscreen rasterization at non-integer
    // logical pixels on high-DPI screens.
    final settled = bounds == (Offset.zero & size) && radius <= 0.001;
    // Rounded-rect clip: Impeller has a dedicated rounded-rect clip, whereas a
    // path clip has to re-tessellate the path every frame the shape changes
    final surface = ClipRRect(
      key: const ValueKey('player-expansion-surface'),
      clipBehavior: settled ? Clip.none : Clip.antiAlias,
      clipper: _PlayerSurfaceClipper(bounds, BorderRadius.circular(radius)),
      child: Stack(
        fit: StackFit.expand,
        children: [
          color,
          Transform.translate(
            offset: bounds.topLeft,
            child: Transform.scale(
              scale: scale,
              alignment: Alignment.topLeft,
              child: SizedBox.expand(
                key: _contentKey,
                child: _PlayerExpansionScope(
                  transition: this,
                  artworkHidden: flying,
                  child: child,
                ),
              ),
            ),
          ),
          if (row != null && sourceBounds != null)
            Positioned(
              // Horizontally fixed at the mini bar's position, so the text
              // lines up exactly with the mini bar when it lands
              left: sourceBounds.left,
              top: bounds.top - 12 * (1 - compactOpacity),
              width: sourceBounds.width,
              height: sourceBounds.height,
              child: IgnorePointer(
                child: ExcludeSemantics(
                  child: Opacity(
                    key: const ValueKey('player-expansion-compact'),
                    opacity: material == null
                        ? compactOpacity * tint
                        : compactOpacity,
                    child: row,
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    // The glass material already has its own ViewShadow, so the card shadow
    // fades in with the artwork-color dissolve progress, avoiding a jump from
    // two shadows stacking near P→0.
    final shadow = origin == null
        ? 0.0
        : PlayerExpansionMotion.shadow(p) * (material != null ? tint : 1.0);
    final shell = Stack(
      fit: StackFit.expand,
      children: [
        if (shadow > 0)
          IgnorePointer(
            key: const ValueKey('player-expansion-shadow'),
            child: CustomPaint(
              painter: _CardShadowPainter(
                bounds,
                radius,
                shadow,
                hollow: tint < 1,
              ),
            ),
          ),
        if (material != null && tint < 1)
          Positioned.fromRect(
            key: const ValueKey('player-expansion-material'),
            rect: bounds,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: material.surface(context, BorderRadius.circular(radius)),
              ),
            ),
          ),
        surface,
        ?flight,
      ],
    );
    if (widget.onDragUpdate == null) return shell;
    return GestureDetector(
      key: const ValueKey('player-expansion-drag'),
      behavior: HitTestBehavior.deferToChild,
      onVerticalDragStart: (_) => widget.onDragStart?.call(),
      onVerticalDragUpdate: (d) => widget.onDragUpdate?.call(d.delta.dy),
      onVerticalDragEnd: (d) => widget.onDragEnd?.call(d.primaryVelocity ?? 0),
      onVerticalDragCancel: () => widget.onDragEnd?.call(0),
      child: shell,
    );
  }
}

class _ArtworkFlightDelegate extends SingleChildLayoutDelegate {
  const _ArtworkFlightDelegate(this.rect);

  final Rect rect;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      BoxConstraints.tight(rect.size);

  @override
  Offset getPositionForChild(Size size, Size childSize) => rect.topLeft;

  @override
  bool shouldRelayout(_ArtworkFlightDelegate oldDelegate) =>
      rect != oldDelegate.rect;
}

class _PlayerSurfaceClipper extends CustomClipper<RRect> {
  const _PlayerSurfaceClipper(this.bounds, this.radius);

  final Rect bounds;
  final BorderRadius radius;

  @override
  RRect getClip(Size size) => radius.toRRect(bounds);

  @override
  bool shouldReclip(_PlayerSurfaceClipper oldClipper) =>
      bounds != oldClipper.bounds || radius != oldClipper.radius;
}

/// Shadow the floating card casts on the page below. Only the part outside the
/// card is painted: the card itself may still be translucent glass.
class _CardShadowPainter extends CustomPainter {
  const _CardShadowPainter(
    this.bounds,
    this.radius,
    this.opacity, {
    required this.hollow,
  });

  final Rect bounds;
  final double radius;
  final double opacity;

  /// While the card is still translucent glass, the area under the card is cut
  /// out; once the card is opaque it covers it, so no path clip is done every
  /// frame.
  final bool hollow;

  @override
  void paint(Canvas canvas, Size size) {
    final card = RRect.fromRectAndRadius(bounds, Radius.circular(radius));
    canvas.save();
    if (hollow) {
      canvas.clipPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(Offset.zero & size)
          ..addRRect(card),
      );
    }
    canvas
      ..drawRRect(
        card.shift(const Offset(0, 8)),
        Paint()
          ..color = Colors.black.withValues(alpha: opacity)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 24),
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_CardShadowPainter oldDelegate) =>
      bounds != oldDelegate.bounds ||
      radius != oldDelegate.radius ||
      opacity != oldDelegate.opacity ||
      hollow != oldDelegate.hollow;
}

/// A block of player screen content revealed along with the morph phase. The
/// content already moves and scales with the shell; this only adds a slight
/// staggered rise and fade-in.
class PlayerExpansionReveal extends StatelessWidget {
  const PlayerExpansionReveal({
    super.key,
    required this.animation,
    required this.child,
    this.start = 0.14,
    this.rise = 0.85,
    this.opacityKey,
    this.progress,
  });

  final Animation<double>? animation;
  final Widget child;
  final double start;
  final double rise;
  final Key? opacityKey;

  /// Custom reveal progress (defaults to [PlayerExpansionMotion.reveal]); for
  /// example the background uses [PlayerExpansionMotion.backdrop] for a
  /// full-length color blend.
  final double Function(double p)? progress;

  @override
  Widget build(BuildContext context) {
    final animation = this.animation;
    if (animation == null) return child;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final p = animation.value.clamp(0.0, 1.0);
        final progress =
            this.progress?.call(p) ?? PlayerExpansionMotion.reveal(p, start);
        return IgnorePointer(
          ignoring: p < 1,
          child: Opacity(
            key: opacityKey,
            opacity: progress,
            child: FractionalTranslation(
              translation: Offset(0, rise * 0.3 * (1 - progress)),
              child: child,
            ),
          ),
        );
      },
    );
  }
}

/// The artwork in the mini bar and on the player screen. The flight is painted
/// by [PlayerExpansionTransition] from the same P; this widget only registers
/// its own position and hides the real artwork during the flight, so two
/// artworks never show at once.
class PlayerArtworkHero extends StatefulWidget {
  const PlayerArtworkHero({
    super.key,
    required this.imageUrl,
    required this.child,
  });

  final String imageUrl;
  final Widget child;

  @override
  State<PlayerArtworkHero> createState() => _PlayerArtworkHeroState();
}

class _PlayerArtworkHeroState extends State<PlayerArtworkHero> {
  /// The element is in the tree (its RenderObject can't be read after
  /// deactivate and before it is reattached).
  bool _active = true;
  _PlayerExpansionTransitionState? _transition;
  _PlayerExpansionSourceState? _source;
  ValueNotifier<bool>? _sourceHidden;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _unregister();
    final scope = context
        .dependOnInheritedWidgetOfExactType<_PlayerExpansionScope>();
    if (scope != null) {
      _transition = scope.transition.._target = this;
      return;
    }
    final source = context
        .getInheritedWidgetOfExactType<_MiniPlayerTitleScope>()
        ?.source;
    if (source != null) {
      _source = source.._artwork = this;
      _sourceHidden = PlayerExpansionSource._hiddenFor(
        Navigator.of(context, rootNavigator: true),
      );
    }
  }

  void _unregister() {
    if (_transition?._target == this) _transition!._target = null;
    if (_source?._artwork == this) _source!._artwork = null;
    _transition = null;
    _source = null;
    _sourceHidden = null;
  }

  @override
  void activate() {
    super.activate();
    _active = true;
  }

  @override
  void deactivate() {
    _active = false;
    super.deactivate();
  }

  @override
  void dispose() {
    _active = false;
    _unregister();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_transition != null) {
      final hidden =
          context
              .dependOnInheritedWidgetOfExactType<_PlayerExpansionScope>()
              ?.artworkHidden ??
          false;
      return Opacity(opacity: hidden ? 0 : 1, child: widget.child);
    }
    final sourceHidden = _sourceHidden;
    if (sourceHidden == null) return widget.child;
    return ValueListenableBuilder<bool>(
      valueListenable: sourceHidden,
      child: widget.child,
      builder: (context, hidden, child) =>
          Opacity(opacity: hidden ? 0 : 1, child: child),
    );
  }
}
