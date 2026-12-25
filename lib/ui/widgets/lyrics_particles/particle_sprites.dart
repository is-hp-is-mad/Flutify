import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../../../models/lyrics_particles.dart';
import 'glyph_points.dart';

/// Pictures of single particles, all in one image so that thousands of them
/// are drawn with one call.
///
/// Every shape is there in a few sizes: shrinking a large picture to a few
/// pixels would make it flicker.
class ParticleSprites {
  final ui.Image image;

  const ParticleSprites._(this.image);

  /// Edge lengths of the squares, one row of squares each.
  static const List<int> sizes = [96, 48, 24, 12];

  /// Free space around a shape, as a share of its square.
  static const double _padding = 1 / 12;

  static ParticleSprites? _sprites;
  static bool _drawing = false;

  /// Null while they are being drawn; [GlyphPoints.revision] tells when they
  /// are ready.
  static ParticleSprites? get instance {
    if (_sprites == null && !_drawing) {
      _drawing = true;
      unawaited(_draw());
    }
    return _sprites;
  }

  static Future<void> _draw() async {
    // Asked for while painting: start after that.
    await null;
    try {
      final recorder = ui.PictureRecorder();
      final canvas = ui.Canvas(recorder);
      final columns = LyricsParticleKind.values.length + 1;
      var top = 0.0;
      for (final size in sizes) {
        for (var column = 0; column < columns; column++) {
          canvas
            ..save()
            ..translate((column + .5) * size, top + size / 2)
            ..scale(size * (.5 - _padding));
          column == 0
              ? drawDust(canvas, const Color(0xFFFFFFFF))
              : drawShape(
                  canvas,
                  LyricsParticleKind.values[column - 1],
                  const Color(0xFFFFFFFF),
                );
          canvas.restore();
        }
        top += size;
      }
      final picture = recorder.endRecording();
      final image = await picture.toImage(columns * sizes.first, top.round());
      picture.dispose();
      _sprites = ParticleSprites._(image);
      GlyphPoints.revision.value++;
    } catch (_) {
      // Lyrics stay plain text.
    }
    _drawing = false;
  }

  /// Row of the picture to use for a particle [diameter] device pixels wide.
  static int rowFor(double diameter) {
    for (var i = sizes.length - 1; i > 0; i--) {
      if (diameter <= sizes[i] * 1.1) return i;
    }
    return 0;
  }

  /// The square of [kind], or of the fine dust when null, in [row].
  static Rect square(LyricsParticleKind? kind, int row) {
    var top = 0.0;
    for (var i = 0; i < row; i++) {
      top += sizes[i];
    }
    final size = sizes[row].toDouble();
    final column = kind == null ? 0 : kind.index + 1;
    return Rect.fromLTWH(column * size, top, size, size);
  }

  /// Scale that makes a shape of radius 1 [radius] large when drawn from
  /// [row].
  static double scaleFor(double radius, int row) =>
      radius / (sizes[row] * (.5 - _padding));

  // ---- Shapes, all within a circle of radius 1 around the origin ----

  static Paint _soft(Color color, List<double> alpha, List<double> stops) =>
      Paint()
        ..shader = ui.Gradient.radial(Offset.zero, 1, [
          for (final a in alpha) color.withValues(alpha: a),
        ], stops);

  static void drawDust(Canvas canvas, Color color) => canvas.drawCircle(
    Offset.zero,
    1,
    _soft(color, const [1, 1, .28, 0], const [0, .42, .62, 1]),
  );

  static void drawShape(Canvas canvas, LyricsParticleKind kind, Color color) {
    switch (kind) {
      case LyricsParticleKind.specks:
        canvas.drawCircle(
          Offset.zero,
          1,
          _soft(color, const [1, 1, .4, .12, 0], const [0, .3, .45, .7, 1]),
        );
      case LyricsParticleKind.snow:
        _drawFlake(canvas, color);
      case LyricsParticleKind.stars:
        _drawStar(canvas, color);
      case LyricsParticleKind.petals:
        _drawPetal(canvas, color);
      case LyricsParticleKind.bubbles:
        _drawBubble(canvas, color);
      case LyricsParticleKind.embers:
        _drawEmber(canvas, color);
    }
  }

  static void _drawFlake(Canvas canvas, Color color) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .15;
    for (var arm = 0; arm < 6; arm++) {
      canvas
        ..save()
        ..rotate(arm * math.pi / 3)
        ..drawLine(Offset.zero, const Offset(0, -.9), paint)
        ..drawLine(const Offset(0, -.5), const Offset(.26, -.76), paint)
        ..drawLine(const Offset(0, -.5), const Offset(-.26, -.76), paint)
        ..restore();
    }
  }

  static void _drawStar(Canvas canvas, Color color) {
    final path = Path()..moveTo(0, -1);
    for (var i = 1; i <= 4; i++) {
      final end = i * math.pi / 2;
      final between = end - math.pi / 4;
      path.quadraticBezierTo(
        .16 * math.sin(between),
        -.16 * math.cos(between),
        math.sin(end),
        -math.cos(end),
      );
    }
    canvas
      ..drawCircle(
        Offset.zero,
        1,
        _soft(color, const [.6, .16, 0], const [0, .4, .9]),
      )
      ..drawPath(path..close(), Paint()..color = color);
  }

  static void _drawPetal(Canvas canvas, Color color) {
    final path = Path()
      ..moveTo(0, .95)
      ..cubicTo(-.85, .35, -.7, -.7, -.2, -.92)
      ..quadraticBezierTo(-.06, -.86, 0, -.66)
      ..quadraticBezierTo(.06, -.86, .2, -.92)
      ..cubicTo(.7, -.7, .85, .35, 0, .95)
      ..close();
    canvas.drawPath(
      path,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, -.9),
          const Offset(0, 1),
          [color, color.withValues(alpha: .62)],
        ),
    );
  }

  static void _drawBubble(Canvas canvas, Color color) {
    canvas
      ..drawCircle(
        Offset.zero,
        .84,
        Paint()..color = color.withValues(alpha: .16),
      )
      ..drawCircle(
        Offset.zero,
        .82,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = .16,
      )
      ..drawArc(
        const Rect.fromLTRB(-.5, -.5, .5, .5),
        math.pi * 1.05,
        math.pi * .42,
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = .17,
      );
  }

  static void _drawEmber(Canvas canvas, Color color) {
    canvas
      ..save()
      ..scale(.55, 1)
      ..drawCircle(
        Offset.zero,
        1,
        _soft(color, const [1, 1, .35, 0], const [0, .34, .6, 1]),
      )
      ..restore();
  }
}
