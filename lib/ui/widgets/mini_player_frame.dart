import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme/flutify_tokens.dart';
import '../screens/player/player_expansion.dart';
import '../shell/ohos/hand_reach.dart';
import 'hyper_surface.dart';
import 'native_glass.dart';

/// The mini player's outer frame (shared by local and remote).
///
/// MD3E: a full-width capsule colored from the cover. Soft glass: a floating
/// control surface as wide and tall as the bottom bar, with the content
/// below visible through the blur.
abstract final class MiniPlayerStyle {
  /// Same as the bottom bar (miuix BottomNavigator): adaptive width (fills
  /// the width with 20dp margins on small screens, at most 480 on large
  /// ones).
  static const double _hyperMaxWidth = 480;

  static bool _compact(BuildContext context) =>
      context.tokens.hyperMaterial || MiniPlayerDock.maybeOf(context) != null;

  static double artworkSize(BuildContext context) =>
      _compact(context) ? 36 : 44;

  static EdgeInsets rowPadding(BuildContext context) => _compact(context)
      ? const EdgeInsets.fromLTRB(8, 5, 6, 5)
      : const EdgeInsets.fromLTRB(7, 7, 8, 9);

  /// Text and icon color. When [onSurface] is false it is drawn on the cover
  /// color (the copy used in the expand animation).
  static Color foreground(BuildContext context, {bool onSurface = true}) =>
      onSurface && context.tokens.translucentBar
      ? Theme.of(context).colorScheme.onSurface
      : Colors.white;

  static Color secondary(BuildContext context, {bool onSurface = true}) =>
      onSurface && context.tokens.translucentBar
      ? Theme.of(context).colorScheme.onSurfaceVariant
      : Colors.white70;

  /// Corner radius of the capsule surface; the expanding shell starts from
  /// the same radius.
  static BorderRadius surfaceRadius(BuildContext context) {
    final tokens = context.tokens;
    if (tokens.squareCorners) return tokens.radius(16);
    return BorderRadius.circular(tokens.hyperMaterial ? 24 : 32);
  }

  /// The material the soft-glass mini bar hands to the expanding shell: at
  /// P=0 the shell draws this mini bar as is, then grows into the player
  /// screen. [row] is a copy of the mini bar content without the cover. An
  /// opaque mini bar has no material (the shell uses the cover color
  /// directly).
  static PlayerPillMaterial? expansionMaterial(
    BuildContext context,
    Widget row,
  ) => context.tokens.translucentBar ? (surface: _glass, row: row) : null;

  static Widget _glass(
    BuildContext context,
    BorderRadius radius, [
    Widget child = const SizedBox.expand(),
  ]) {
    if (context.tokens.useNativeGlass) {
      // The expansion shell animates its own clip. Keep UIKit's radius stable
      // to avoid creating a new platform view for every frame of the flight.
      return NativeGlass(borderRadius: surfaceRadius(context), child: child);
    }
    return HyperBlendSurface(
      material: HyperBlendSurface.bar(context),
      borderRadius: radius,
      bloom: HyperBlendSurface.barBloom(context),
      shadow: true,
      child: child,
    );
  }
}

/// Outer margins and width.
class MiniPlayerBounds extends StatelessWidget {
  final Widget child;

  const MiniPlayerBounds({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    // The floating bar positions and sizes itself; when collapsed,
    // the row stays 56dp tall after the heart hides so it does not misalign
    // with the frame height
    if (MiniPlayerDock.maybeOf(context) != null) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: child,
      );
    }
    if (!context.tokens.translucentBar) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
        child: child,
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        // Adaptive width: exactly like the bottom tab bar (20dp on each side
        // on small screens, proportional up to 480 on large ones)
        final avail = math.max(0.0, constraints.maxWidth - 40);
        final barW = avail.clamp(280.0, MiniPlayerStyle._hyperMaxWidth);
        return Padding(
          padding: const EdgeInsets.fromLTRB(0, 6, 0, 8),
          child: Center(
            child: SizedBox(width: barW, child: child),
          ),
        );
      },
    );
  }
}

/// The mini player inside the floating bar: the floating bar
/// positions the frame (without the margins of [MiniPlayerBounds]), and
/// [fold] is the sink progress (0 above the navigation, 1 tucked between the
/// two round buttons).
class MiniPlayerDock extends InheritedWidget {
  final Animation<double> fold;

  const MiniPlayerDock({super.key, required this.fold, required super.child});

  /// Registers no dependency: reads the animation object once, and
  /// [MiniPlayerFoldAway] listens to the progress itself.
  static Animation<double>? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<MiniPlayerDock>()?.fold;

  /// Keeps the same floating-bar context when [child] is taken elsewhere: the
  /// expanding shell draws a copy of the mini bar content in the player
  /// screen route, and the copy must lay out exactly like the real one in the
  /// floating bar.
  static Widget carry(BuildContext context, Widget child) {
    final fold = maybeOf(context);
    return fold == null ? child : MiniPlayerDock(fold: fold, child: child);
  }

  @override
  bool updateShouldNotify(MiniPlayerDock oldWidget) => fold != oldWidget.fold;
}

/// The row inside the capsule: what plays, then the buttons.
///
/// For the left hand the buttons come first, with play still at the edge and
/// cover and title in the same order as before (see [HandReach]).
class MiniPlayerRowLayout extends StatelessWidget {
  final Widget artwork;

  /// Title and second line; takes the space left over.
  final Widget text;

  /// From the text to the edge.
  final List<Widget> actions;

  const MiniPlayerRowLayout({
    super.key,
    required this.artwork,
    required this.text,
    required this.actions,
  });

  /// Keeps text clear of the capsule's round end.
  static const double _textInset = 16;

  @override
  Widget build(BuildContext context) => HandSwap(
    left: HandReach.leftOf(context),
    builder: (context, left) {
      final padding = MiniPlayerStyle.rowPadding(context);
      // Keys carry the state (title scrolling, cover flight) across the swap
      final info = [
        KeyedSubtree(key: const ValueKey('mini-artwork'), child: artwork),
        const SizedBox(key: ValueKey('mini-gap'), width: 12),
        Expanded(key: const ValueKey('mini-text'), child: text),
      ];
      final buttons = [
        for (final (i, action) in actions.indexed)
          KeyedSubtree(key: ValueKey(('mini-action', i)), child: action),
      ];
      return Padding(
        padding: left
            ? padding.copyWith(left: padding.right, right: _textInset)
            : padding,
        child: Row(
          children: left
              ? [...buttons.reversed, const SizedBox(width: 6), ...info]
              : [...info, ...buttons],
        ),
      );
    },
  );
}

/// Parts that fade out first as the player sinks (heart, progress line).
/// Shown as is when [fold] is null.
class MiniPlayerFoldAway extends StatelessWidget {
  final Animation<double>? fold;

  /// Also gives up its width (buttons in the row).
  final bool collapse;
  final Widget child;

  const MiniPlayerFoldAway({
    super.key,
    required this.fold,
    this.collapse = false,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final fold = this.fold;
    if (fold == null) return child;
    return AnimatedBuilder(
      animation: fold,
      child: child,
      builder: (context, child) {
        final shown = (1 - fold.value.clamp(0.0, 1.0) * 2).clamp(0.0, 1.0);
        if (shown == 0) return const SizedBox.shrink();
        final faded = Opacity(opacity: shown, child: child);
        if (!collapse) return faded;
        return ClipRect(
          child: Align(
            alignment: Alignment.centerLeft,
            widthFactor: shown,
            child: faded,
          ),
        );
      },
    );
  }
}

/// The capsule surface.
class MiniPlayerSurface extends StatelessWidget {
  final Color background;
  final ShapeBorder shape;
  final Widget child;

  const MiniPlayerSurface({
    super.key,
    required this.background,
    required this.shape,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    if (tokens.translucentBar) {
      return MiniPlayerStyle._glass(
        context,
        MiniPlayerStyle.surfaceRadius(context),
        child,
      );
    }
    return AnimatedContainer(
      duration: context.motion(const Duration(milliseconds: 400)),
      curve: PlayerExpansionMotion.curve,
      decoration: ShapeDecoration(
        color: background,
        shape: shape,
        shadows: [
          BoxShadow(
            color: Colors.black.withAlpha(90),
            blurRadius: 20,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

/// Swipe left / right to change track. MD3E: only the release velocity
/// counts. Soft glass: the content follows the finger and changes track past
/// halfway or on a fling, otherwise it springs back.
class MiniPlayerSwipe extends StatefulWidget {
  final ValueChanged<bool> onSwipe; // true = next track
  final Widget child;

  const MiniPlayerSwipe({
    super.key,
    required this.onSwipe,
    required this.child,
  });

  @override
  State<MiniPlayerSwipe> createState() => _MiniPlayerSwipeState();
}

class _MiniPlayerSwipeState extends State<MiniPlayerSwipe>
    with SingleTickerProviderStateMixin {
  static const double _reach = 72; // max distance the content follows
  static const double _trigger = 48;

  late final AnimationController _offset;

  @override
  void initState() {
    super.initState();
    _offset = AnimationController.unbounded(vsync: this);
  }

  @override
  void dispose() {
    _offset.dispose();
    super.dispose();
  }

  void _end(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    final next = _offset.value < -_trigger || v < -300;
    final previous = _offset.value > _trigger || v > 300;
    if (next || previous) widget.onSwipe(next);
    _offset.animateTo(
      0,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!context.tokens.translucentBar) {
      return GestureDetector(
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v.abs() < 300) return;
          widget.onSwipe(v < 0);
        },
        child: widget.child,
      );
    }
    return GestureDetector(
      onHorizontalDragUpdate: (d) =>
          _offset.value = (_offset.value + d.delta.dx).clamp(-_reach, _reach),
      onHorizontalDragEnd: _end,
      child: AnimatedBuilder(
        animation: _offset,
        child: widget.child,
        builder: (context, child) => Opacity(
          opacity: 1 - (_offset.value.abs() / _reach) * 0.4,
          child: Transform.translate(
            offset: Offset(_offset.value, 0),
            child: child,
          ),
        ),
      ),
    );
  }
}
