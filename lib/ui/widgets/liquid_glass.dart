import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:hyper_glass/hyper_glass.dart';

import '../../core/debug_toggles.dart';
import '../../core/perf_flags.dart';
import '../../theme/flutify_tokens.dart';
import '../shell/desktop/desktop_window.dart';
import 'hyper_surface.dart';
import 'native_glass.dart';

/// A restrained iOS-style glass container.
///
/// Three stacked layers:
/// 1. Background blur (plain blur; it used to compose in a 1.15x saturation
///    boost, but the Windows engine hits an access violation with a composed
///    BackdropFilter on route pops / window resizes, and the WER dump confirmed
///    the whole stack is inside flutter_windows.dll, so only a single blur
///    layer is used);
/// 2. A very faint white fill (the glass itself is nearly invisible; the blur
///    defines its shape);
/// 3. A hairline border, slightly brighter at the top than the bottom,
///    suggesting light from above.
///
/// Design principle: glass should "step back" and let the content and
/// background speak; no layer should catch the eye. Performance: every instance
/// is one BackdropFilter, so keep only a few per page. A BackdropFilter copies
/// what's underneath every frame, a fixed cost even with a tiny blur radius;
/// when the background is moving (lyrics page) that cost hits every frame, see
/// [backdrop].
class LiquidGlass extends StatelessWidget {
  final Widget child;

  /// When null, scaled from a 28px base by the "corner style".
  final BorderRadius? borderRadius;
  final EdgeInsetsGeometry padding;

  /// Blur radius; when null, uses the "Glass blur" setting.
  final double? blur;

  /// Glass fill brightness (0~1); when null, uses the "Glass opacity" setting
  /// (about 0.05 by default).
  final double? tint;

  /// Whether to actually blur what's underneath. When false only the fill and
  /// border are drawn, with no BackdropFilter.
  ///
  /// Only for glass that always sits over nothing but the lyrics flowing
  /// background (`LiquidArtworkBackground`): that background is already blurred
  /// with σ=70, so blurring again looks no different, yet it saves a background
  /// copy every frame. Must stay true when sharp content such as lyrics or
  /// covers may be underneath.
  final bool backdrop;

  /// Opacity of the frosted base in battery saver mode: enough to cover sharp
  /// content underneath while keeping a bit of translucency.
  static const double _powerSavingFill = 0.86;

  const LiquidGlass({
    super.key,
    required this.child,
    this.borderRadius,
    this.padding = EdgeInsets.zero,
    this.blur,
    this.tint,
    this.backdrop = true,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    final radius = borderRadius ?? tokens.radius(28);
    final sigma = blur ?? tokens.glassSigma;
    if (tokens.useNativeGlass &&
        !PerfFlags.noBackdrop &&
        !DebugToggles.of(context).isOff(DebugToggle.glassBackdrop)) {
      return NativeGlass(
        borderRadius: radius,
        child: Padding(padding: padding, child: child),
      );
    }
    if (tokens.hyperMaterial && !tokens.powerSaving) {
      final hyper = _hyper(context, radius);
      if (hyper != null) return hyper;
    }
    final body = CustomPaint(
      foregroundPainter: _HairlinePainter(radius),
      child: ColoredBox(
        color: Colors.white.withValues(alpha: tint ?? tokens.glassTint),
        child: Padding(padding: padding, child: child),
      ),
    );
    // No copying or blurring of what's underneath; lay down a more solid
    // surface color instead so text on top stays readable.
    Widget frosted() => ClipRRect(
      borderRadius: radius,
      child: ColoredBox(
        color: Theme.of(
          context,
        ).colorScheme.surfaceContainerHigh.withValues(alpha: _powerSavingFill),
        child: body,
      ),
    );
    if (tokens.powerSaving && backdrop) return frosted();
    if (!backdrop ||
        PerfFlags.noBackdrop ||
        DebugToggles.of(context).isOff(DebugToggle.glassBackdrop)) {
      return ClipRRect(borderRadius: radius, child: body);
    }
    return ClipRRect(
      borderRadius: radius,
      // During a system full-screen switch the engine compositor hits an access
      // violation with BackdropFilter (see DesktopWindow.fullscreenTransition),
      // so for those ~300ms degrade to unblurred glass, which is barely
      // noticeable.
      child: ValueListenableBuilder<bool>(
        valueListenable: DesktopWindow.fullscreenTransition,
        builder: (context, transitioning, _) {
          // No blur during the switch (about 1 s): lay down the same frosted
          // base as battery saver mode; drawing only the faint fill would make
          // the player bar and others nearly transparent, showing the content
          // underneath.
          if (transitioning) return frosted();
          // grouped: shares one background sample when there's an enclosing
          // BackdropGroup, otherwise identical to a normal BackdropFilter.
          return BackdropFilter.grouped(
            filter: ImageFilter.blur(
              sigmaX: sigma,
              sigmaY: sigma,
              tileMode: TileMode.mirror,
            ),
            child: body,
          );
        },
      ),
    );
  }
}

extension on LiquidGlass {
  /// With the "soft glass" material: inside a `HyperGlassScene` (the player
  /// screen) draws real soft glass; outside a scene uses the floating bar's
  /// color-blended blur instead. Glass outside a scene with only the flowing
  /// background underneath ([backdrop] false) stays as it is, so it doesn't pay
  /// for an extra background copy.
  Widget? _hyper(BuildContext context, BorderRadius radius) {
    final content = Padding(padding: padding, child: child);
    if (HyperGlassScene.isIn(context)) {
      // The glass shader draws the rounded shape itself via an SDF, so no
      // ClipRRect around it: Skia bakes clipping into the GPU program, so with
      // a clip the program differs from the warmed-up one and has to be
      // compiled when the lyrics page first opens (about 150~200 ms of dropped
      // frames), plus an extra clip cost every frame. Only the content on top
      // is clipped, so text and icons stay inside the rounded corners.
      return HyperGlass(
        borderRadius: radius.topLeft.x,
        bloom: HyperBlendSurface.barBloom(context),
        child: ClipRRect(borderRadius: radius, child: content),
      );
    }
    if (!backdrop) return null;
    return HyperBlendSurface(
      material: HyperBlendSurface.bar(context),
      borderRadius: radius,
      bloom: HyperBlendSurface.barBloom(context),
      shadow: true,
      child: content,
    );
  }
}

/// Hairline border: 14% white at the top edge, 4% white at the bottom.
class _HairlinePainter extends CustomPainter {
  final BorderRadius borderRadius;

  _HairlinePainter(this.borderRadius);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.6
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: 0.14),
          Colors.white.withValues(alpha: 0.04),
        ],
      ).createShader(rect);
    canvas.drawRRect(borderRadius.toRRect(rect).deflate(0.3), paint);
  }

  @override
  bool shouldRepaint(_HairlinePainter oldDelegate) =>
      oldDelegate.borderRadius != borderRadius;
}
