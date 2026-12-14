import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../theme/md3e_colors.dart';

/// Flutify brand mark: a continuous-curvature rounded square (superellipse)
/// with a three-stop diagonal gradient, mint -> brand green -> deep teal
/// (plus a radial sheen in the top-left), and a white equalizer waveform
/// glyph (three fully rounded vertical bars, the middle one tallest).
///
/// Uses the same proportions as the app icon: the master is
/// `tool/brand/generate_logo.py` (which generates
/// `assets/brand/flutify_logo.svg` and the per-platform icons); change both
/// together when editing the geometry. Drawn as pure vectors, sharp at any
/// size; [glow] adds a soft brand-colored glow for the sign-in page.
class FlutifyMark extends StatelessWidget {
  final double size;
  final bool glow;

  const FlutifyMark({super.key, this.size = 72, this.glow = true});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(size * 0.3),
        boxShadow: glow
            ? [
                BoxShadow(
                  color: MD3EColors.spotifyGreen.withAlpha(70),
                  blurRadius: size * 0.6,
                  spreadRadius: -size * 0.12,
                  offset: Offset(0, size * 0.18),
                ),
              ]
            : null,
      ),
      child: CustomPaint(painter: _MarkPainter()),
    );
  }
}

class _MarkPainter extends CustomPainter {
  // Geometry kept in sync with generate_logo.py (side length 1)
  static const _greenMint = Color(0xFF63EA8E);
  static const _greenBrand = Color(0xFF1ED760);
  static const _greenDeep = Color(0xFF0B7A3E);
  static const _n = 5.0;
  static const _t = 0.105;
  static const _barXs = [0.32, 0.50, 0.68];
  static const _barTops = [0.355, 0.240, 0.320];
  static const _barBots = [0.645, 0.760, 0.680];

  /// Outline of the superellipse |x|^n + |y|^n = 1 (n = 5, close to the
  /// continuous-curvature corners of iOS icons).
  static Path _plate(double s) {
    const steps = 160;
    final path = Path();
    final c = s / 2;
    for (var i = 0; i < steps; i++) {
      final a = 2 * math.pi * i / steps;
      final ca = math.cos(a), sa = math.sin(a);
      final x = c + c * ca.sign * math.pow(ca.abs(), 2 / _n);
      final y = c + c * sa.sign * math.pow(sa.abs(), 2 / _n);
      i == 0 ? path.moveTo(x, y) : path.lineTo(x, y);
    }
    return path..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final rect = Offset.zero & size;

    final plate = _plate(s);
    canvas.drawPath(
      plate,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [_greenMint, _greenBrand, _greenDeep],
          stops: [0.0, 0.52, 1.0],
        ).createShader(rect),
    );

    // Top-left radial sheen + top highlight stroke, for a sense of depth
    canvas.drawPath(
      plate,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.64, -0.8),
          radius: 0.9,
          colors: [Colors.white.withAlpha(41), Colors.white.withAlpha(0)],
        ).createShader(rect),
    );
    canvas.drawPath(
      plate,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, s * 0.012)
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.center,
          colors: [Colors.white.withAlpha(80), Colors.white.withAlpha(0)],
        ).createShader(rect),
    );

    // Glyph: three fully rounded equalizer bars (middle one tallest, rising
    // and falling side to side)
    final ink = Paint()..color = Colors.white;
    final r = Radius.circular(_t / 2 * s);
    for (var i = 0; i < 3; i++) {
      canvas.drawRRect(
        RRect.fromLTRBR(
          (_barXs[i] - _t / 2) * s,
          _barTops[i] * s,
          (_barXs[i] + _t / 2) * s,
          _barBots[i] * s,
          r,
        ),
        ink,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
