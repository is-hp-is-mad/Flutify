import 'package:flutter/widgets.dart';

/// Measured text sizes: used to compute heights for fixed-height containers
/// (card shelves, grid rows).
///
/// Measures the single-line height at the current text scale
/// (MediaQuery.textScaler); the sample includes Chinese, since the Chinese
/// fallback font usually has a taller line height than Latin fonts, and
/// measuring with it keeps Chinese titles from overflowing.
class TextMetrics {
  TextMetrics._();

  static const String _sample = 'Ag汉字';

  static double lineHeight(BuildContext context, TextStyle? style) {
    final painter = TextPainter(
      text: TextSpan(text: _sample, style: style),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final height = painter.height;
    painter.dispose();
    return height;
  }
}
