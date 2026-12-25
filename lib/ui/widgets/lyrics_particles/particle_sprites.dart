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
                  shaded: true,
                  small: size < 48,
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

  /// With [shaded] it lies on a soft shadow, so that it stands out from the
  /// bright letter it is part of. A [small] one has no fine details.
  static void drawShape(
    Canvas canvas,
    LyricsParticleKind kind,
    Color color, {
    bool shaded = false,
    bool small = false,
  }) {
    if (shaded) _drawShade(canvas, kind, small: small);
    switch (kind) {
      case LyricsParticleKind.specks:
        canvas.drawCircle(
          Offset.zero,
          1,
          _soft(color, const [1, 1, .4, .12, 0], const [0, .3, .45, .7, 1]),
        );
      case LyricsParticleKind.snow:
        _drawFlake(canvas, color, small: small);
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

  static void _drawShade(
    Canvas canvas,
    LyricsParticleKind kind, {
    required bool small,
  }) {
    final paint = Paint()
      ..color = const Color(0xA6000000)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, .09)
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = .22;
    switch (kind) {
      // These shine.
      case LyricsParticleKind.specks || LyricsParticleKind.embers:
        break;
      case LyricsParticleKind.snow:
        canvas.drawPath(small ? _arms : _flake, paint..strokeWidth = .4);
      case LyricsParticleKind.stars:
        canvas.drawPath(_star, paint);
      case LyricsParticleKind.petals:
        canvas.drawPath(_petal, paint);
      case LyricsParticleKind.bubbles:
        canvas.drawCircle(Offset.zero, .82, paint..strokeWidth = .42);
    }
  }

  static final Path _flake = _flakeOf(branches: true);
  static final Path _arms = _flakeOf(branches: false);

  static Path _flakeOf({required bool branches}) {
    final path = Path();
    for (var arm = 0; arm < 6; arm++) {
      Offset at(double x, double y) {
        final turn = arm * math.pi / 3;
        return Offset(
          x * math.cos(turn) - y * math.sin(turn),
          x * math.sin(turn) + y * math.cos(turn),
        );
      }

      void line(Offset from, Offset to) => path
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy);
      line(Offset.zero, at(0, branches ? -.9 : -1));
      if (!branches) continue;
      line(at(0, -.48), at(.3, -.78));
      line(at(0, -.48), at(-.3, -.78));
    }
    return path;
  }

  static void _drawFlake(Canvas canvas, Color color, {required bool small}) =>
      canvas.drawPath(
        small ? _arms : _flake,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeWidth = small ? .2 : .17,
      );

  static final Path _star = () {
    final path = Path()..moveTo(0, -1);
    for (var i = 1; i <= 4; i++) {
      final end = i * math.pi / 2;
      final between = end - math.pi / 4;
      path.quadraticBezierTo(
        .2 * math.sin(between),
        -.2 * math.cos(between),
        math.sin(end),
        -math.cos(end),
      );
    }
    return path..close();
  }();

  static void _drawStar(Canvas canvas, Color color) =>
      canvas.drawPath(_star, Paint()..color = color);

  static final Path _petal = Path()
    ..moveTo(0, 1)
    ..cubicTo(-.72, .5, -.78, -.5, -.3, -.98)
    ..quadraticBezierTo(-.1, -.86, 0, -.52)
    ..quadraticBezierTo(.1, -.86, .3, -.98)
    ..cubicTo(.78, -.5, .72, .5, 0, 1)
    ..close();

  static void _drawPetal(Canvas canvas, Color color) => canvas.drawPath(
    _petal,
    Paint()
      ..shader = ui.Gradient.linear(const Offset(0, -.9), const Offset(0, 1), [
        color,
        color.withValues(alpha: .7),
      ]),
  );

  static void _drawBubble(Canvas canvas, Color color) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = .18;
    canvas
      ..drawCircle(Offset.zero, .82, line)
      ..drawArc(
        const Rect.fromLTRB(-.44, -.44, .44, .44),
        math.pi * 1.05,
        math.pi * .42,
        false,
        line,
      );
  }

  /// A spark with its tail below.
  static final Path _ember = Path()
    ..moveTo(0, 1)
    ..quadraticBezierTo(-.23, -.1, -.23, -.72)
    ..arcToPoint(const Offset(.23, -.72), radius: const Radius.circular(.23))
    ..quadraticBezierTo(.23, -.1, 0, 1)
    ..close();

  static void _drawEmber(Canvas canvas, Color color) {
    canvas
      ..save()
      ..translate(0, -.55)
      ..scale(.5)
      ..drawCircle(
        Offset.zero,
        1,
        _soft(color, const [.9, .4, 0], const [0, .45, 1]),
      )
      ..restore()
      ..drawPath(
        _ember,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, -.3),
            const Offset(0, 1),
            [color, color.withValues(alpha: .2)],
          ),
      );
  }
}
