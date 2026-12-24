import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../models/lyrics.dart';

/// Where one word of a line sits in the text and when it is sung.
@immutable
class SuperWord {
  final int start;
  final int end;
  final int startMs;
  final int endMs;

  const SuperWord({
    required this.start,
    required this.end,
    required this.startMs,
    required this.endMs,
  });

  /// How much of the word has been sung at [ms], 0 to 1.
  double progressAt(int ms) {
    if (ms <= startMs) return 0;
    if (ms >= endMs) return 1;
    return (ms - startMs) / (endMs - startMs);
  }

  /// Finds the timed words of [line] in its text. Empty when one of them is
  /// missing there: no sweep is better than one in the wrong place.
  static List<SuperWord> of(LyricLine line) {
    final words = <SuperWord>[];
    var cursor = 0;
    for (final word in line.wordTimings) {
      final text = word.text.trim();
      if (word.isWhitespace || text.isEmpty) continue;
      final at = line.words.indexOf(text, cursor);
      if (at < 0) return const [];
      cursor = at + text.length;
      words.add(
        SuperWord(
          start: at,
          end: cursor,
          startMs: word.startTimeMs,
          endMs: math.max(word.startTimeMs, word.endTimeMs),
        ),
      );
    }
    return words;
  }
}

/// Text in the largest size that fits its box, up to [maxFontSize].
///
/// With [words] it is drawn in [dimColor] and filled with the text color word
/// by word as [positionMs] moves on; only the painting repeats for that, not
/// the layout.
class SuperLineText extends StatelessWidget {
  final String text;

  /// Font family, weight and color; the size is chosen here.
  final TextStyle style;
  final double maxFontSize;
  final TextAlign align;
  final int? maxLines;
  final List<SuperWord> words;
  final Color dimColor;
  final ValueListenable<int>? positionMs;

  const SuperLineText(
    this.text, {
    super.key,
    required this.style,
    required this.maxFontSize,
    this.align = TextAlign.center,
    this.maxLines,
    this.words = const [],
    this.dimColor = Colors.white38,
    this.positionMs,
  });

  /// Below this share of [maxFontSize] a text with [maxLines] is cut off
  /// instead of getting even smaller.
  static const double _minShare = 0.6;

  static TextPainter _layout(
    String text,
    TextStyle style,
    TextAlign align,
    TextDirection direction,
    double width,
    int? maxLines,
  ) => TextPainter(
    text: TextSpan(text: text, style: style),
    textAlign: align,
    textDirection: direction,
    maxLines: maxLines,
    ellipsis: maxLines == null ? null : '…',
  )..layout(maxWidth: width);

  /// The largest font size up to [max] at which [text] fits [box] without
  /// breaking a word apart.
  static double fit({
    required String text,
    required TextStyle style,
    required Size box,
    required double max,
    TextDirection direction = TextDirection.ltr,
    int? maxLines,
  }) {
    if (box.isEmpty || max <= 1) return 1;
    bool fits(double size) {
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: style.copyWith(fontSize: size),
        ),
        textDirection: direction,
        maxLines: maxLines,
      )..layout(maxWidth: box.width);
      final ok = painter.height <= box.height && !painter.didExceedMaxLines;
      painter.dispose();
      return ok;
    }

    // The longest word, measured without a limit: in a layout that is too
    // narrow for it, the word is already broken and counts as its parts.
    final free = TextPainter(
      text: TextSpan(text: text, style: style.copyWith(fontSize: 100)),
      textDirection: direction,
    )..layout();
    final word = free.minIntrinsicWidth / 100;
    free.dispose();
    final top = word <= 0 ? max : math.min(max, box.width / word);
    if (top <= 1) return 1;
    if (fits(top)) return top;
    var low = 1.0;
    var high = top;
    for (var i = 0; i < 9; i++) {
      final middle = (low + high) / 2;
      if (fits(middle)) {
        low = middle;
      } else {
        high = middle;
      }
    }
    return low;
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final box = constraints.biggest;
        var size = fit(
          text: text,
          style: style,
          box: box,
          max: maxFontSize,
          direction: direction,
          maxLines: maxLines,
        );
        if (maxLines != null) size = math.max(size, maxFontSize * _minShare);
        final painter = _layout(
          text,
          style.copyWith(fontSize: size),
          align,
          direction,
          box.width,
          maxLines,
        );
        return Semantics(
          label: text,
          child: _SuperLine(
            painter: painter,
            dimPainter: words.isEmpty
                ? null
                : _layout(
                    text,
                    style.copyWith(fontSize: size, color: dimColor),
                    align,
                    direction,
                    box.width,
                    maxLines,
                  ),
            words: words,
            positionMs: positionMs,
          ),
        );
      },
    );
  }
}

/// Owns the painters of one layout and draws them.
class _SuperLine extends StatefulWidget {
  final TextPainter painter;
  final TextPainter? dimPainter;
  final List<SuperWord> words;
  final ValueListenable<int>? positionMs;

  const _SuperLine({
    required this.painter,
    required this.dimPainter,
    required this.words,
    required this.positionMs,
  });

  @override
  State<_SuperLine> createState() => _SuperLineState();
}

class _SuperLineState extends State<_SuperLine> {
  @override
  void didUpdateWidget(_SuperLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    oldWidget.painter.dispose();
    oldWidget.dimPainter?.dispose();
  }

  @override
  void dispose() {
    widget.painter.dispose();
    widget.dimPainter?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: widget.painter.size,
    painter: SuperLinePainter(
      painter: widget.painter,
      dimPainter: widget.dimPainter,
      words: widget.words,
      positionMs: widget.positionMs,
    ),
  );
}

class SuperLinePainter extends CustomPainter {
  final TextPainter painter;
  final TextPainter? dimPainter;
  final List<SuperWord> words;
  final ValueListenable<int>? positionMs;

  SuperLinePainter({
    required this.painter,
    required this.dimPainter,
    required this.words,
    required this.positionMs,
  }) : super(repaint: dimPainter == null ? null : positionMs);

  /// Boxes of every word, looked up once per layout.
  late final List<List<TextBox>> _boxes = [
    for (final word in words)
      painter.getBoxesForSelection(
        TextSelection(baseOffset: word.start, extentOffset: word.end),
      ),
  ];

  /// The part of the text sung at [ms], as rectangles.
  @visibleForTesting
  List<Rect> sungAt(int ms) {
    final sung = <Rect>[];
    for (var i = 0; i < words.length; i++) {
      final progress = words[i].progressAt(ms);
      if (progress <= 0) continue;
      // A word wrapped over two lines fills one after the other.
      final boxes = _boxes[i];
      final total = boxes.fold(0.0, (sum, box) => sum + box.right - box.left);
      var left = total * progress;
      for (final box in boxes) {
        if (left <= 0) break;
        final width = math.min(left, box.right - box.left);
        left -= width;
        // Taller than the glyphs' box, so accents are never cut off.
        sung.add(
          box.direction == TextDirection.rtl
              ? Rect.fromLTRB(
                  box.right - width,
                  box.top - 2,
                  box.right + 1,
                  box.bottom + 2,
                )
              : Rect.fromLTRB(
                  box.left - 1,
                  box.top - 2,
                  box.left + width,
                  box.bottom + 2,
                ),
        );
      }
    }
    return sung;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final dim = dimPainter;
    if (dim == null) {
      painter.paint(canvas, Offset.zero);
      return;
    }
    dim.paint(canvas, Offset.zero);
    final sung = sungAt(positionMs?.value ?? 0);
    if (sung.isEmpty) return;
    final path = Path();
    sung.forEach(path.addRect);
    canvas
      ..save()
      ..clipPath(path);
    painter.paint(canvas, Offset.zero);
    canvas.restore();
  }

  @override
  bool shouldRepaint(SuperLinePainter oldDelegate) =>
      oldDelegate.painter != painter ||
      oldDelegate.dimPainter != dimPainter ||
      oldDelegate.positionMs != positionMs;
}
