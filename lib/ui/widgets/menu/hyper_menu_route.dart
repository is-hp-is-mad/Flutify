import 'dart:math' as math;
import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:hyper_glass/hyper_ui.dart' show ArcMotion, menuRectFor;

import '../../../theme/flutify_tokens.dart';
import '../hyper_surface.dart';

/// Popup menu route for soft-glass mode: the `ArcAnimation` of the miuix
/// dropdown menu (the same one as hyper_glass's `ArcMenu`).
///
/// - The menu expands from a 5:1 bar at 69% of the final width, pinned to the
///   side of the menu facing the anchor;
/// - Size and position each follow their own spring, swapped when collapsing
///   (`ArcMotion`); opacity is linear, 50 ms in and 200 ms out;
/// - Content scales proportionally with the width rather than flying in item
///   by item; the real geometry changes, so the blend blur always samples
///   what is below it;
/// - Upstream also blurs the content to 30dp while collapsing; we skip that:
///   Skia compiles a new program for every blur strength, so a sigma that
///   keeps changing during the animation makes the first menu close stutter.
///
/// Menu items are still [PopupMenuEntry]: tapping one returns the selected
/// value via `Navigator.pop(value)` as usual.
class HyperMenuRoute<T> extends PopupRoute<T> {
  HyperMenuRoute({
    required this.anchor,
    required this.items,
    required this.theme,
    required this.capturedThemes,
    this.width = defaultWidth,
  });

  static const double defaultWidth = 280;

  /// The anchor rectangle in Overlay coordinates.
  final Rect anchor;
  final List<PopupMenuEntry<T>> items;
  final ThemeData theme;
  final CapturedThemes capturedThemes;
  final double width;

  @override
  Color? get barrierColor => null;

  @override
  bool get barrierDismissible => true;

  @override
  String? get barrierLabel => 'Dismiss';

  // Animation is driven by ArcMotion; transitionDuration sets how long the
  // underlying menu recedes / blurs when a submenu is pushed.
  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 320);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) {
    return capturedThemes.wrap(
      Theme(
        data: theme,
        child: _HyperMenu<T>(route: this),
      ),
    );
  }
}

class _HyperMenu<T> extends StatefulWidget {
  const _HyperMenu({super.key, required this.route});

  final HyperMenuRoute<T> route;

  @override
  State<_HyperMenu<T>> createState() => _HyperMenuState<T>();
}

class _HyperMenuState<T> extends State<_HyperMenu<T>>
    with TickerProviderStateMixin {
  late final ArcMotion _motion = ArcMotion(this);

  /// Total laid-out height of the menu items: [PopupMenuEntry.height] is only
  /// the declared value; on desktop the items are actually taller, and using
  /// the declared value would clip the bottom of the menu.
  double? _measured;

  /// miuix_appcompat_drop_down_menu_padding_small
  static const double _vPad = 11;
  static const double _inset = 12;

  @override
  void initState() {
    super.initState();
    widget.route.animation!.addStatusListener(_onRouteStatus);
    _motion.set(true);
  }

  void _onRouteStatus(AnimationStatus status) {
    if (status == AnimationStatus.reverse && _motion.open) _motion.set(false);
  }

  @override
  void dispose() {
    widget.route.animation?.removeStatusListener(_onRouteStatus);
    _motion.dispose();
    super.dispose();
  }

  /// PopupWindowStrategy.getYInWindowAlignTop: by default expands down from
  /// the anchor top; if it does not fit, pins to the bottom when there is more
  /// space below, otherwise places the whole menu above the anchor.
  static Rect _place(Rect anchor, Size screen, double width, double height) {
    final x = menuRectFor(anchor, screen, width, height, growUp: false).left;
    final top = math.max(anchor.top, _inset);
    final double y;
    if (top + height < screen.height - _inset) {
      y = top;
    } else if (screen.height - anchor.top >= anchor.top) {
      y = screen.height - _inset - height;
    } else {
      y = anchor.top - height;
    }
    final maxY = math.max(_inset, screen.height - _inset - height);
    return Rect.fromLTWH(x, y.clamp(_inset, maxY), width, height);
  }

  @override
  Widget build(BuildContext context) {
    final route = widget.route;
    final height =
        _measured ??
        route.items.fold<double>(
          _vPad * 2,
          (total, item) => total + item.height,
        );
    return LayoutBuilder(
      builder: (context, box) {
        final screen = box.biggest;
        final anchor = route.anchor;
        final menu = _place(
          anchor,
          screen,
          math.min(route.width, screen.width - _inset * 2),
          math.min(height, screen.height - _inset * 2),
        );
        final listenables = <Listenable>[
          _motion.listenable,
          if (route.secondaryAnimation != null) route.secondaryAnimation!,
        ];
        return AnimatedBuilder(
          animation: Listenable.merge(listenables),
          builder: (context, _) => _frame(context, anchor, menu),
        );
      },
    );
  }

  void _onContentHeight(double h) {
    final total = h + _vPad * 2;
    if (_measured != null && (total - _measured!).abs() < 0.5) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _measured = total);
    });
  }

  Widget _frame(BuildContext context, Rect anchor, Rect menu) {
    final frame = _motion.frame(
      anchor,
      menu,
      endRadius: context.tokens.corner(24),
    );
    final secRaw = widget.route.secondaryAnimation?.value ?? 0.0;
    final clampedSec = secRaw.clamp(0.0, 1.0);
    final sec = Curves.easeOutCubic.transform(clampedSec);
    // The underlying menu barely recedes (only a very slight scale); the
    // foreground menu stands out mainly through content blur and slight
    // dimming.
    final bgScale = lerpDouble(1.0, 0.99, sec)!;
    final contentOpacity = lerpDouble(1.0, 0.72, sec)!;
    // Blur only the menu content (not the HyperBlendSurface), so saveLayer
    // does not break the underlying BackdropFilter and let background text
    // show through
    final bgBlur = (sec * 6).roundToDouble() * 0.5;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dimColor = Color.lerp(
      Colors.transparent,
      isDark ? const Color(0x2E000000) : const Color(0x14000000),
      sec,
    )!;

    Widget content = OverflowBox(
      alignment: Alignment.topLeft,
      minWidth: menu.width,
      maxWidth: menu.width,
      minHeight: menu.height,
      maxHeight: menu.height,
      child: Transform.scale(
        alignment: Alignment.topLeft,
        scale: frame.scale,
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: _vPad),
            // Same semantics as showMenu: PopupMenuItem needs a menu parent
            child: Semantics(
              scopesRoute: true,
              namesRoute: true,
              explicitChildNodes: true,
              role: SemanticsRole.menu,
              label: MaterialLocalizations.of(context).popupMenuLabel,
              child: SingleChildScrollView(
                child: _SizeReporter(
                  onHeight: _onContentHeight,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: widget.route.items,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (bgBlur > 0) {
      content = ImageFiltered(
        imageFilter: ImageFilter.blur(
          sigmaX: bgBlur,
          sigmaY: bgBlur,
          tileMode: TileMode.decal,
        ),
        child: content,
      );
    }
    if (contentOpacity < 1.0) {
      content = Opacity(opacity: contentOpacity, child: content);
    }
    if (sec > 0) {
      content = Stack(
        fit: StackFit.passthrough,
        children: [
          content,
          Positioned.fill(
            child: IgnorePointer(child: ColoredBox(color: dimColor)),
          ),
        ],
      );
    }

    Widget surface = HyperBlendSurface(
      material: HyperBlendSurface.menu(context),
      borderRadius: BorderRadius.circular(frame.radius),
      bloom: HyperBlendSurface.menuBloom(context),
      shadow: true,
      // Menu items are laid out at the final size and scale with the width
      child: content,
    );
    if (sec > 0) {
      surface = IgnorePointer(
        child: Transform.scale(
          scale: bgScale,
          alignment: Alignment.center,
          child: surface,
        ),
      );
    }

    return Stack(
      children: [
        Positioned.fromRect(
          rect: frame.rect,
          child: Opacity(
            // Stays in the tree even when invisible: it measures the real
            // height of the menu items
            opacity: frame.visible ? _motion.alpha.value : 0,
            child: surface,
          ),
        ),
      ],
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
