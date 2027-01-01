import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:hyper_glass/hyper_glass.dart' show ViewShadow;

import '../../../core/debug_toggles.dart';
import '../../../core/perf_flags.dart';
import '../../../core/utils/frame_stats.dart';
import '../../../theme/flutify_tokens.dart';
import '../../shell/desktop/desktop_window.dart';
import '../freeze_when_covered.dart';
import '../native_glass.dart';
import 'immersive_menu.dart';

/// The "⋯" more menu: an Apple Music context-menu-style morph of "source button
/// → glass blob → menu" (analysis and rationale in
/// docs/apple-music-player-and-more-motion-analysis-and-plan.md §4, §7.5–7.7).
///
/// Opening ([O] measured stages):
/// 1. A near-circular glass blob appears at the ⋯ button, and the button itself
///    hides;
/// 2. The blob stretches continuously into the menu, first horizontally then
///    vertically, with the corner radius and clip changing in sync;
/// 3. The menu content is laid out ahead of time in its final layout, starting
///    blurred, scaled and partially clipped, and only becomes sharp and
///    tappable afterwards.
///
/// Closing isn't the opening played backwards: the content leaves first → the
/// shell shrinks back to the source point → the ⋯ button is restored last.
/// Closing starts from the current visual state (closing midway through opening
/// doesn't jump).
///
/// Nested menus ([submenus]) switch within the same shell instead of closing
/// and popping up again (see Sort By).
///
/// Durations and curves are an **[E] engineering fit**: the main opening morph
/// is about 380 ms, the tail about 460 ms. Closing at the recorded 150 ms felt
/// too abrupt (on a phone it looks "silly fast"), so it is stretched to about
/// 380 ms, with content, height and width collapsing in staggered order. These
/// are not AnimationKit's private spring values.
///
/// Menu content is drawn scaled down by [AppleMoreMenu.contentScale] (following
/// iOS context menu row height, font size and icon proportions), while the
/// frame width stays the same.
class AppleMoreMenu {
  AppleMoreMenu._();

  /// Drawing scale of the menu content: items are laid out at their original
  /// size, then the whole thing is scaled down to this ratio. Based on iOS
  /// screenshots (menu about 250pt wide, rows about 43pt, icons about 19pt),
  /// the original 50dp row height, 24dp icons and 16sp text are a bit large;
  /// times 0.88 they become 44 / 21 / 14. The frame width stays the same. [E]
  static const double contentScale = 0.88;

  /// Pops up from the widget at [context] (the ⋯ button); returns the value of
  /// the selected item.
  ///
  /// When a value in [submenus] is tapped the menu doesn't close but switches
  /// in place to that submenu.
  static Future<T?> show<T>(
    BuildContext context,
    List<PopupMenuEntry<T>> items, {
    Map<T, AppleSubmenu<T>> submenus = const {},
    double width = 250,
  }) {
    FrameStats.watch('「⋯」菜单');
    final navigator = Navigator.of(context, rootNavigator: true);
    final overlay = navigator.overlay!.context.findRenderObject()! as RenderBox;
    final box = context.findRenderObject();
    final Rect anchor;
    if (box is RenderBox && box.hasSize && box.attached) {
      anchor = MatrixUtils.transformRect(
        box.getTransformTo(overlay),
        Offset.zero & box.size,
      );
    } else {
      anchor = Rect.fromCenter(
        center: overlay.size.topRight(const Offset(-32, 64)),
        width: 40,
        height: 40,
      );
    }
    Future<T?> morph() => navigator.push(
      AppleMoreMenuRoute<T>(
        anchor: anchor,
        items: items,
        submenus: submenus,
        width: width,
        sourceOpacity: context
            .findAncestorStateOfType<_AppleMoreMenuSourceState>()
            ?._opacity,
        reduceMotion: context.reduceMotion,
        capturedThemes: InheritedTheme.capture(
          from: context,
          to: navigator.context,
        ),
      ),
    );
    if (ImmersiveMenu.canShow(context, items) &&
        submenus.values.every(
          (submenu) => ImmersiveMenu.canShow(context, submenu.items()),
        )) {
      return ImmersiveMenu.show(
        context,
        anchor,
        items,
        submenus: submenus,
        otherwise: () => context.mounted ? morph() : Future.value(),
      );
    }
    return morph();
  }
}

/// A submenu: a title + lazily built items.
class AppleSubmenu<T> {
  const AppleSubmenu({required this.title, required this.items, this.load});

  final String title;
  final List<PopupMenuEntry<T>> Function() items;

  /// Fetches what [items] can't list yet. Called when the submenu opens: the
  /// items known by then show at once, with a progress row below them, and
  /// [items] is asked again once the future completes.
  final Future<void> Function()? load;
}

/// Wraps the ⋯ button: hides the button itself while the menu is open (it has
/// become the blob) and shows it again last when closing.
class AppleMoreMenuSource extends StatefulWidget {
  const AppleMoreMenuSource({super.key, required this.child});

  final Widget child;

  @override
  State<AppleMoreMenuSource> createState() => _AppleMoreMenuSourceState();
}

class _AppleMoreMenuSourceState extends State<AppleMoreMenuSource> {
  /// Not disposed with the State: the menu route may outlive the button (e.g.
  /// the page exits first after tapping "Delete"), and writing to it afterwards
  /// is harmless.
  final ValueNotifier<double> _opacity = ValueNotifier(1);

  /// On Android, while the menu covers the page, the page is frozen into an
  /// image ([FreezeWhenCovered]); the button's fade out / in has to be
  /// re-snapshotted into it, otherwise the frozen image keeps the pressed
  /// button under the menu blob.
  final _frozen = FreezeOpacityFollower();

  @override
  void initState() {
    super.initState();
    _opacity.addListener(_follow);
  }

  void _follow() {
    if (mounted) _frozen.update(context, _opacity.value);
  }

  @override
  void dispose() {
    _opacity.removeListener(_follow);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: _opacity,
    child: widget.child,
    builder: (context, opacity, child) =>
        Opacity(opacity: opacity.clamp(0.0, 1.0), child: child),
  );
}

class AppleMoreMenuRoute<T> extends PopupRoute<T> {
  AppleMoreMenuRoute({
    required this.anchor,
    required this.items,
    required this.capturedThemes,
    this.submenus = const {},
    this.width = 250,
    this.reduceMotion = false,
    this.sourceOpacity,
  });

  /// Rectangle of the source button in Overlay coordinates.
  final Rect anchor;
  final List<PopupMenuEntry<T>> items;
  final Map<T, AppleSubmenu<T>> submenus;
  final CapturedThemes capturedThemes;
  final double width;
  final bool reduceMotion;

  /// Opacity of the source button (provided by [AppleMoreMenuSource]); null
  /// when not wrapped.
  final ValueNotifier<double>? sourceOpacity;

  _AppleMoreMenuState<T>? _menu;

  /// Opening: main morph ~380 ms, content tail settles by ~460 ms. [M]→[E]
  @override
  Duration get transitionDuration =>
      reduceMotion ? const Duration(milliseconds: 150) : _openDuration;

  /// Closing: content leaves first, shell collapses, ⋯ restored, ~380 ms in
  /// total. [E]
  @override
  Duration get reverseTransitionDuration =>
      reduceMotion ? const Duration(milliseconds: 150) : _closeDuration;

  static const _openDuration = Duration(milliseconds: 460);
  static const _closeDuration = Duration(milliseconds: 380);

  @override
  Color? get barrierColor => const Color(0x14000000);

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Dismiss';

  @override
  void install() {
    super.install();
    animation!.addListener(_syncSource);
  }

  void _syncSource() {
    final source = sourceOpacity;
    if (source == null) return;
    final menu = _menu;
    source.value = menu == null || !menu.mounted
        ? 0
        : menu._lookFor(animation!).source;
  }

  @override
  bool didPop(T? result) {
    // Tapped a submenu entry: switch levels in place without closing the menu.
    final menu = _menu;
    if (result != null &&
        submenus.containsKey(result) &&
        menu != null &&
        menu.mounted &&
        menu._level == null &&
        animation!.status != AnimationStatus.reverse) {
      menu._enter(result);
      return false;
    }
    return super.didPop(result);
  }

  @override
  void dispose() {
    animation?.removeListener(_syncSource);
    sourceOpacity?.value = 1;
    super.dispose();
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => capturedThemes.wrap(_AppleMoreMenu<T>(route: this));
}

/// Per-frame value of each channel. `w`/`h`: horizontal/vertical progress of
/// the shell from blob (0) to menu (1).
class _Look {
  const _Look({
    required this.w,
    required this.h,
    required this.blob,
    required this.content,
    required this.blur,
    required this.scale,
    required this.source,
  });

  final double w, h, blob, content, blur, scale, source;

  static const closed = _Look(
    w: 0,
    h: 0,
    blob: 0,
    content: 0,
    blur: 1,
    scale: 0.9,
    source: 1,
  );

  static double _in(double v, double a, double b, [Curve c = Curves.linear]) =>
      c.transform(((v - a) / (b - a)).clamp(0.0, 1.0));

  /// Opening: first stretch horizontally (fast), then expand downwards
  /// (slightly slower); content only sharpens in the later part of the morph.
  static _Look open(double v) {
    final blob = _in(v, 0, 0.12, Curves.easeOut);
    return _Look(
      w: _in(v, 0, 0.72, const Cubic(0.25, 0.9, 0.3, 1)),
      h: _in(v, 0.06, 0.86, Curves.easeOutCubic),
      blob: blob,
      content: _in(v, 0.26, 0.72, Curves.easeOut),
      blur: 1 - _in(v, 0.22, 0.86, Curves.easeOut),
      scale: lerpDouble(0.9, 1, _in(v, 0.15, 0.9, Curves.easeOutCubic))!,
      source: 1 - blob,
    );
  }

  /// Closing: [t] in [0,1] is progress since closing started, starting from
  /// [from].
  ///
  /// Content fades out first with a slight blur; the shell shrinks its height
  /// first, then its width, and finally the blob fades out and ⋯ is restored.
  /// Each channel uses ease-in-out and overlaps the others, so it doesn't
  /// vanish all at once.
  static _Look close(_Look from, double t) {
    double to(double a, double b, double start, double end, [Curve? c]) =>
        lerpDouble(a, b, _in(t, start, end, c ?? Curves.easeInOut))!;
    const shrink = Cubic(0.45, 0, 0.25, 1);
    return _Look(
      content: to(from.content, 0, 0, 0.42, Curves.easeInOut),
      blur: to(from.blur, 0.7, 0, 0.5),
      scale: to(from.scale, 0.9, 0, 0.85, Curves.easeInOutCubic),
      h: to(from.h, 0, 0.06, 0.82, shrink),
      w: to(from.w, 0, 0.16, 0.92, shrink),
      blob: to(from.blob, 0, 0.74, 1),
      source: to(from.source, 1, 0.78, 1),
    );
  }
}

class _AppleMoreMenu<T> extends StatefulWidget {
  const _AppleMoreMenu({super.key, required this.route});

  final AppleMoreMenuRoute<T> route;

  @override
  State<_AppleMoreMenu<T>> createState() => _AppleMoreMenuState<T>();
}

class _AppleMoreMenuState<T> extends State<_AppleMoreMenu<T>>
    with SingleTickerProviderStateMixin {
  static const double _inset = 12;
  static const double _vPad = 6;
  static const double _radius = 20;
  static const double _scale = AppleMoreMenu.contentScale;

  /// Level switch (0 = main menu, 1 = submenu).
  late final AnimationController _levelT = AnimationController.unbounded(
    vsync: this,
  );

  T? _level;
  List<PopupMenuEntry<T>>? _childItems;

  /// The open submenu is still fetching some of its items.
  bool _childLoading = false;

  /// Measured content heights: main menu / submenu.
  double? _mainHeight;
  double? _childHeight;

  /// State when closing started (closing midway through opening doesn't jump).
  _Look? _closingFrom;
  double _closingAt = 1;

  _Look _look = _Look.closed;

  @override
  void initState() {
    super.initState();
    widget.route._menu = this;
    widget.route.animation!.addStatusListener(_onStatus);
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse && _closingFrom == null) {
      _closingFrom = _look;
      _closingAt = math.max(widget.route.animation!.value, 0.001);
    }
  }

  @override
  void dispose() {
    widget.route.animation?.removeStatusListener(_onStatus);
    if (widget.route._menu == this) widget.route._menu = null;
    _levelT.dispose();
    super.dispose();
  }

  void _enter(T key) {
    final submenu = widget.route.submenus[key]!;
    setState(() {
      _level = key;
      _childItems = submenu.items();
      _childLoading = submenu.load != null;
      _childHeight = null;
    });
    _animateLevel(1);
    if (submenu.load != null) unawaited(_load(key, submenu));
  }

  Future<void> _load(T key, AppleSubmenu<T> submenu) async {
    try {
      await submenu.load!();
    } on Object catch (e) {
      debugPrint('[menu] 子菜单没有加载完：$e');
    }
    // Closed or left in the meantime
    if (!mounted || _level != key || _closingFrom != null) return;
    setState(() {
      _childItems = submenu.items();
      _childLoading = false;
    });
  }

  void _back() => _animateLevel(0).then((_) {
    if (mounted && _levelT.value <= 0.001) {
      setState(() {
        _level = null;
        _childItems = null;
        _childLoading = false;
      });
    }
  });

  TickerFuture _animateLevel(double to) {
    if (widget.route.reduceMotion) {
      _levelT.value = to;
      return TickerFuture.complete();
    }
    return _levelT.animateWith(
      SpringSimulation(
        SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: math.pow(2 * math.pi / 0.36, 2).toDouble(),
          ratio: 1,
        ),
        _levelT.value,
        to,
        _levelT.velocity,
        snapToEnd: true,
        tolerance: const Tolerance(distance: 0.002, velocity: 0.05),
      ),
    );
  }

  _Look _lookFor(Animation<double> animation) {
    final v = animation.value;
    if (widget.route.reduceMotion) {
      return _Look(
        w: 1,
        h: 1,
        blob: v,
        content: v,
        blur: 0,
        scale: 1,
        source: v >= 1 ? 0 : 1 - v,
      );
    }
    final from = _closingFrom;
    if (from != null) return _Look.close(from, 1 - v / _closingAt);
    return _Look.open(v);
  }

  /// Final menu position: expands from a corner of the ⋯ button towards the
  /// inside of the screen, flipping to the other side when it doesn't fit.
  Rect _place(Size screen, EdgeInsets safe, double height) {
    final anchor = widget.route.anchor;
    final width = math.min(widget.route.width, screen.width - _inset * 2);
    final maxHeight = math.max(
      48.0,
      screen.height - safe.top - safe.bottom - _inset * 2,
    );
    final h = math.min(height, maxHeight);
    final growLeft = anchor.center.dx > screen.width / 2;
    final left = growLeft ? anchor.right + 4 - width : anchor.left - 4;
    final minTop = safe.top + _inset;
    final maxBottom = screen.height - safe.bottom - _inset;
    final growDown = anchor.center.dy < screen.height / 2;
    var top = growDown ? anchor.top - 4 : anchor.bottom + 4 - h;
    top = top.clamp(minTop, math.max(minTop, maxBottom - h));
    return Rect.fromLTWH(
      left.clamp(_inset, math.max(_inset, screen.width - _inset - width)),
      top,
      width,
      h,
    );
  }

  /// Laid-out menu height (before scaling down).
  double _estimate(List<PopupMenuEntry<T>> items) =>
      items.fold<double>(_vPad * 2, (sum, item) => sum + item.height);

  /// [contentHeight] is the laid-out height; the shell is positioned using the
  /// scaled-down height.
  void _report(bool child, double contentHeight) {
    final total = (contentHeight + _vPad * 2) * _scale;
    final current = child ? _childHeight : _mainHeight;
    if (current != null && (current - total).abs() < 0.5) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => child ? _childHeight = total : _mainHeight = total);
    });
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final media = MediaQuery.of(context);
    return LayoutBuilder(
      builder: (context, box) => AnimatedBuilder(
        animation: Listenable.merge([route.animation!, _levelT]),
        builder: (context, _) {
          final screen = box.biggest;
          final look = _look = _lookFor(route.animation!);
          final main = _place(
            screen,
            media.padding,
            _mainHeight ?? _estimate(route.items) * _scale,
          );
          final childItems = _childItems;
          final level = _levelT.value.clamp(0.0, 1.0);
          final child = childItems == null
              ? null
              : _place(
                  screen,
                  media.padding,
                  _childHeight ??
                      (_estimate(childItems) +
                              _headerHeight +
                              (_childLoading ? 50 : 0)) *
                          _scale,
                );
          final menu = child == null ? main : Rect.lerp(main, child, level)!;
          return _frame(context, look, menu, main, child, level);
        },
      ),
    );
  }

  static const double _headerHeight = 50;

  Widget _frame(
    BuildContext context,
    _Look look,
    Rect menu,
    Rect mainRect,
    Rect? childRect,
    double level,
  ) {
    final anchor = widget.route.anchor;
    final d = anchor.shortestSide.clamp(28.0, 44.0);
    final blob = Rect.fromCenter(center: anchor.center, width: d, height: d);
    final shell = Rect.fromLTRB(
      lerpDouble(blob.left, menu.left, look.w)!,
      lerpDouble(blob.top, menu.top, look.h)!,
      lerpDouble(blob.right, menu.right, look.w)!,
      lerpDouble(blob.bottom, menu.bottom, look.h)!,
    );
    final radius = math.min(
      lerpDouble(d / 2, _radius, math.min(look.w, look.h))!,
      shell.shortestSide / 2,
    );
    final scheme = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    // Content grows out of the corner nearest the ⋯ button.
    final alignment = Alignment(
      anchor.center.dx >= menu.center.dx ? 1 : -1,
      anchor.center.dy >= menu.center.dy ? 1 : -1,
    );
    final interactive =
        widget.route.animation!.status == AnimationStatus.completed ||
        (_closingFrom == null && look.content > 0.9);

    Widget layer(Rect rect, Widget content, double opacity, double dx) {
      final sigma = look.blur * 8 + (1 - opacity) * 4;
      // Lay out at 1/_scale size, then draw scaled down: row height, icons and
      // text shrink proportionally.
      final sized = OverflowBox(
        alignment: Alignment.topLeft,
        minWidth: rect.width / _scale,
        maxWidth: rect.width / _scale,
        minHeight: rect.height / _scale,
        maxHeight: rect.height / _scale,
        child: Transform.scale(
          alignment: Alignment.topLeft,
          scale: _scale,
          child: content,
        ),
      );
      Widget child = Transform.scale(
        alignment: alignment,
        scale: look.scale,
        child: sized,
      );
      // Android (Impeller): for most of the opening, blurring the content costs
      // a menu-sized offscreen layer plus a Gaussian blur every frame, on top
      // of the shell's background blur, and "⋯" opening drops frames. On phones
      // the content only fades and scales, without blur.
      if (sigma > 0.3 &&
          !widget.route.reduceMotion &&
          defaultTargetPlatform != TargetPlatform.android) {
        child = ImageFiltered(
          imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
          child: child,
        );
      }
      return Positioned(
        left: rect.left - shell.left + dx,
        top: rect.top - shell.top,
        width: rect.width,
        height: rect.height,
        child: Opacity(
          // Stays in the tree even when invisible: it is needed to measure the
          // menu items' real height.
          opacity: (look.content * opacity).clamp(0.0, 1.0),
          child: child,
        ),
      );
    }

    final layers = <Widget>[
      layer(
        mainRect,
        _content(context, widget.route.items, false, header: null),
        1 - level,
        -24 * level,
      ),
      if (childRect != null && _childItems != null)
        layer(
          childRect,
          _content(
            context,
            _childItems!,
            true,
            header: widget.route.submenus[_level]?.title,
          ),
          level,
          24 * (1 - level),
        ),
    ];

    Widget surface = KeyedSubtree(
      key: const ValueKey('apple-more-menu-shell'),
      child: _glass(
        context,
        BorderRadius.circular(radius),
        IgnorePointer(
          ignoring: !interactive,
          child: Stack(clipBehavior: Clip.hardEdge, children: layers),
        ),
      ),
    );
    if (look.blob < 1) {
      surface = Opacity(opacity: look.blob.clamp(0.0, 1.0), child: surface);
    }
    final shadow = (math.min(look.w, look.h) * look.blob).clamp(0.0, 1.0);
    final themed = Theme(
      data: Theme.of(context).copyWith(
        dividerTheme: DividerThemeData(
          color: scheme.onSurface.withValues(alpha: 0.12),
        ),
      ),
      child: surface,
    );
    // Soft glass uses the hollow system shadow like the bottom bar: a BoxShadow
    // is a solid blurred rounded rectangle that shows through translucent glass
    // (and leaves a diagonal seam visible inside the glass).
    if (context.tokens.useNativeGlass) {
      return Stack(
        children: [Positioned.fromRect(rect: shell, child: themed)],
      );
    }
    if (context.tokens.hyperMaterial) {
      return Stack(
        children: [
          Positioned.fromRect(
            rect: shell,
            child: ViewShadow(
              radius: radius,
              hollow: true,
              opacity: shadow,
              // While morphing, the shell changes size and radius every frame:
              // stretch the previous shadow image, and draw an accurate one
              // again once it stops, otherwise Impeller renders the shadow
              // offscreen every frame.
              resizing:
                  widget.route.animation!.status != AnimationStatus.completed ||
                  _levelT.isAnimating,
              child: themed,
            ),
          ),
        ],
      );
    }
    return Stack(
      children: [
        Positioned.fromRect(
          rect: shell,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                if (shadow > 0)
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: (dark ? 0.35 : 0.16) * shadow,
                    ),
                    blurRadius: 40,
                    offset: const Offset(0, 12),
                  ),
              ],
            ),
            child: themed,
          ),
        ),
      ],
    );
  }

  /// The shell: heavily blurs what's underneath, then lays a translucent page
  /// surface color on top (modeled on Apple Music's context menu). No separate
  /// dark/light material: the album / artist pages' surface color already
  /// follows the cover and dark mode, so tinting the menu with it gives the
  /// same color as the page and bottom bar. No blur in battery saver mode, with
  /// background blur off, or during a full-screen switch. The shadow fades in
  /// with the morph via [_frame], so it isn't added here.
  Widget _glass(BuildContext context, BorderRadius radius, Widget child) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = context.tokens;
    if (tokens.useNativeGlass &&
        !PerfFlags.noBackdrop &&
        !DebugToggles.of(context).isOff(DebugToggle.glassBackdrop)) {
      // UIKit fits the capsule to the growing frame without remounting it.
      return NativeGlass(
        borderRadius: BorderRadius.circular(_radius),
        child: child,
      );
    }
    return ClipRRect(
      borderRadius: radius,
      child: ValueListenableBuilder<bool>(
        valueListenable: DesktopWindow.fullscreenTransition,
        builder: (context, transitioning, _) {
          final blur =
              !transitioning &&
              !tokens.powerSaving &&
              !PerfFlags.noBackdrop &&
              !DebugToggles.of(context).isOff(DebugToggle.glassBackdrop);
          final fill = DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.surface.withValues(alpha: blur ? 0.62 : 0.94),
              borderRadius: radius,
              border: Border.all(
                color: scheme.onSurface.withValues(alpha: 0.10),
                width: 0.5,
              ),
            ),
            child: child,
          );
          if (!blur) return fill;
          return BackdropFilter(
            filter: ImageFilter.blur(
              sigmaX: _blurSigma,
              sigmaY: _blurSigma,
              tileMode: TileMode.mirror,
            ),
            child: fill,
          );
        },
      ),
    );
  }

  /// Heavier than the bottom bar glass (soft glass thin glass ≈ 2.3); 24 blurs
  /// it down to a color patch, so 9 was settled on from real-device results.
  static const double _blurSigma = 9;

  Widget _content(
    BuildContext context,
    List<PopupMenuEntry<T>> items,
    bool child, {
    required String? header,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      type: MaterialType.transparency,
      child: Semantics(
        scopesRoute: true,
        namesRoute: true,
        explicitChildNodes: true,
        role: SemanticsRole.menu,
        label: MaterialLocalizations.of(context).popupMenuLabel,
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: _vPad),
          child: _SizeReporter(
            onHeight: (h) => _report(child, h),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (header != null) ...[
                  InkWell(
                    key: const ValueKey('apple-more-menu-back'),
                    onTap: _back,
                    child: SizedBox(
                      height: _headerHeight - 13,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: Row(
                          children: [
                            Icon(
                              Icons.chevron_left_rounded,
                              size: 24,
                              color: scheme.onSurface,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: Text(
                                header,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                  color: scheme.onSurface,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  const Divider(height: 13, indent: 20, endIndent: 20),
                ],
                ...items,
                if (child && _childLoading)
                  const SizedBox(
                    key: ValueKey('apple-more-menu-loading'),
                    height: 50,
                    child: Center(
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Reports the child's height after layout (used to position the menu by its
/// actual height).
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onHeight, super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderSizeReporter ro) =>
      ro.onHeight = onHeight;
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}
