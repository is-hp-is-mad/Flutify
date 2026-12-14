import 'package:flutter/widgets.dart';

/// Back icon for soft glass: a thin-line "<" like the one in the top-left of
/// HyperOS Settings, with no shaft.
///
/// Drawn in a [size] square cell: about 0.8 of the cell high, about half as
/// wide as it is high, with a stroke about 0.08 of the cell and round caps
/// and joins. Color and size default to [IconTheme], so in an AppBar or
/// IconButton it behaves like a regular icon.
class HyperBackChevron extends StatelessWidget {
  const HyperBackChevron({super.key, this.size, this.color});

  final double? size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final icon = IconTheme.of(context);
    final s = size ?? icon.size ?? 24;
    return Semantics(
      excludeSemantics: true,
      child: CustomPaint(
        size: Size.square(s),
        painter: _ChevronPainter(
          color ?? icon.color ?? const Color(0xFF000000),
        ),
      ),
    );
  }
}

class _ChevronPainter extends CustomPainter {
  const _ChevronPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.shortestSide;
    final h = s * 0.8, w = h * 0.48;
    final c = size.center(Offset.zero);
    // The visual weight sits left of the vertex; shift it right a bit so it
    // looks centered.
    final tip = Offset(c.dx - w * 0.5 + s * 0.02, c.dy);
    final path = Path()
      ..moveTo(tip.dx + w, c.dy - h / 2)
      ..lineTo(tip.dx, c.dy)
      ..lineTo(tip.dx + w, c.dy + h / 2);
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = s * 0.08
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..isAntiAlias = true,
    );
  }

  @override
  bool shouldRepaint(_ChevronPainter old) => old.color != color;
}
