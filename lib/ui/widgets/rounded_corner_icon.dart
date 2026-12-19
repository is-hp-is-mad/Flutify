import 'package:flutter/widgets.dart';

/// The Material `rounded_corner` icon, drawn as paths instead of taken from
/// the icon font.
///
/// The stock glyph draws one of its dots twice, and Windows text rendering
/// knocks the overlap out, so that dot went missing there. Drawing the same
/// outlines directly looks the same on every platform. Size, color and
/// opacity come from the ambient [IconTheme], like [Icon].
class RoundedCornerIcon extends StatelessWidget {
  const RoundedCornerIcon({super.key, this.size, this.color});

  /// Side length; defaults to the [IconTheme] size.
  final double? size;

  /// Defaults to the [IconTheme] color.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = IconTheme.of(context);
    final side = size ?? theme.size ?? 24;
    final base = color ?? theme.color ?? const Color(0xFF000000);
    final ink = base.withValues(alpha: base.a * (theme.opacity ?? 1.0));
    return SizedBox.square(
      dimension: side,
      child: CustomPaint(painter: _RoundedCornerPainter(ink)),
    );
  }
}

class _RoundedCornerPainter extends CustomPainter {
  const _RoundedCornerPainter(this.color);

  final Color color;

  /// Lower-left corners of the eleven dots, in the glyph's 512-unit space
  /// with y pointing up; each dot is [_dot] wide.
  static const _dots = [
    (64, 64),
    (149, 64),
    (235, 64),
    (320, 64),
    (405, 64),
    (64, 149),
    (64, 235),
    (64, 320),
    (64, 405),
    (149, 405),
    (405, 149),
  ];
  static const double _dot = 43;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 512, -size.height / 512);
    canvas.translate(0, -512);
    final path = Path()
      ..moveTo(448, 341)
      ..cubicTo(448, 400, 400, 448, 341, 448)
      ..lineTo(235, 448)
      ..lineTo(235, 405)
      ..lineTo(341, 405)
      ..cubicTo(377, 405, 405, 377, 405, 341)
      ..lineTo(405, 235)
      ..lineTo(448, 235)
      ..close();
    for (final (x, y) in _dots) {
      path.addRect(Rect.fromLTWH(x.toDouble(), y.toDouble(), _dot, _dot));
    }
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_RoundedCornerPainter oldDelegate) =>
      oldDelegate.color != color;
}
