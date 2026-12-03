import 'package:flutter/widgets.dart';

/// 柔光玻璃的返回图标：HyperOS 设置页左上角那样的细线「<」，没有箭杆。
///
/// 画在 [size] 见方的格子里：高约格子的 0.8，宽约高的一半，线宽约格子的 0.08、圆头圆角。
/// 颜色和大小默认跟 [IconTheme]，放在 AppBar、IconButton 里和普通图标一样。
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
        painter: _ChevronPainter(color ?? icon.color ?? const Color(0xFF000000)),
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
    // 视觉重心在折点左侧，整体右移一点，看起来居中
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
