import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../../models/lyrics.dart';
import '../../../models/lyrics_particles.dart';
import '../lyrics_particles/glyph_points.dart';
import '../lyrics_particles/particle_pace.dart';
import '../lyrics_particles/particle_painter.dart';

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
/// by word as [positionMs] moves on, with [particles] gathering in the strokes
/// where it is being sung; only the painting repeats for that, not the layout.
/// With [reveal] a word can't be seen at all before it is sung.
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
  final LyricsParticles particles;
  final bool reveal;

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
    this.particles = LyricsParticles.off,
    this.reveal = false,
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

  /// Runs that must stay in one piece. Han characters and kana may break
  /// anywhere, so they don't count.
  static final RegExp _words = RegExp(
    r'[^\s\u2E80-\u30FF\u3400-\u9FFF\uF900-\uFAFF\uFF00-\uFFEF]+',
  );

  /// Width of the longest word for each pixel of font size.
  static double _longestWord(
    String text,
    TextStyle style,
    TextDirection direction,
  ) {
    var longest = 0.0;
    for (final match in _words.allMatches(text)) {
      final painter = TextPainter(
        text: TextSpan(text: match[0], style: style.copyWith(fontSize: 100)),
        textDirection: direction,
      )..layout();
      longest = math.max(longest, painter.width / 100);
      painter.dispose();
    }
    return longest;
  }

  /// The narrowest width that keeps [text] on as many lines as [width] does:
  /// lines of about the same length instead of one leftover word.
  static double _balanced(
    String text,
    TextStyle style,
    TextDirection direction,
    double width,
  ) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: direction,
    );
    int linesAt(double width) {
      painter.layout(maxWidth: width);
      return painter.computeLineMetrics().length;
    }

    final lines = linesAt(width);
    var high = width;
    if (lines > 1) {
      var low = math.max(
        width / 2,
        _longestWord(text, style, direction) * (style.fontSize ?? 0),
      );
      for (var i = 0; i < 7 && low < high; i++) {
        final middle = (low + high) / 2;
        if (linesAt(middle) > lines) {
          low = middle;
        } else {
          high = middle;
        }
      }
    }
    painter.dispose();
    return high;
  }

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

    final word = _longestWord(text, style, direction);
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
        final width = maxLines == null
            ? _balanced(
                text,
                style.copyWith(fontSize: size),
                direction,
                box.width,
              )
            : box.width;
        final painter = _layout(
          text,
          style.copyWith(fontSize: size),
          align,
          direction,
          width,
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
                    width,
                    maxLines,
                  ),
            words: words,
            positionMs: positionMs,
            particles: particles,
            reveal: reveal,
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
  final LyricsParticles particles;
  final bool reveal;

  const _SuperLine({
    required this.painter,
    required this.dimPainter,
    required this.words,
    required this.positionMs,
    required this.particles,
    required this.reveal,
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
      particles: widget.particles,
      reveal: widget.reveal,
      deviceScale: MediaQuery.devicePixelRatioOf(context),
    ),
  );
}

class SuperLinePainter extends CustomPainter {
  final TextPainter painter;
  final TextPainter? dimPainter;
  final List<SuperWord> words;
  final ValueListenable<int>? positionMs;
  final LyricsParticles particles;
  final bool reveal;
  final double deviceScale;

  SuperLinePainter({
    required this.painter,
    required this.dimPainter,
    required this.words,
    required this.positionMs,
    this.particles = LyricsParticles.off,
    this.reveal = false,
    this.deviceScale = 1,
  }) : super(
         repaint: dimPainter == null
             ? null
             : particles.visible
             ? Listenable.merge([positionMs, GlyphPoints.revision])
             : positionMs,
       );

  /// Width of the soft edge of the sweep, in em: wider with particles, which
  /// are there while the text becomes solid.
  static const double _edge = .4;
  static const double _particleEdge = .7;

  double get _fontSize => painter.text?.style?.fontSize ?? 0;

  /// Boxes of every word, looked up once per layout.
  late final List<List<TextBox>> _boxes = [
    for (final word in words) _boxesOf(word.start, word.end),
  ];

  List<TextBox> _boxesOf(int start, int end) => painter.getBoxesForSelection(
    TextSelection(baseOffset: start, extentOffset: end),
  );

  late final List<ParticleWord> _particleWords = [
    for (final (word, _, _) in _placedWords) word,
  ];

  late final ParticlePace _pace = LyricsParticlePainter.pace(
    _particleWords,
    _fontSize,
  );

  /// [words] one after another, as the particles need them.
  late final List<SuperWord> _inTurn = () {
    final ends = ParticlePace.endsOf([
      for (final word in words) (startMs: word.startMs, endMs: word.endMs),
    ]);
    return [
      for (final (i, word) in words.indexed)
        SuperWord(
          start: word.start,
          end: word.end,
          startMs: word.startMs,
          endMs: ends[i],
        ),
    ];
  }();

  /// The words as the particles need them. One that is wrapped over several
  /// lines is taken apart into its letters. Each with the index of its word
  /// and how far into that it starts.
  late final List<(ParticleWord, int, double)> _placedWords = () {
    final text = painter.text?.toPlainText() ?? '';
    final lines = painter.computeLineMetrics();
    ParticleWord place(int start, int end, int startMs, int endMs, TextBox b) {
      final middle = (b.top + b.bottom) / 2;
      final line = lines.firstWhere(
        (line) => middle < line.baseline + line.descent,
        orElse: () => lines.last,
      );
      return ParticleWord(
        text: text.substring(start, end),
        startMs: startMs,
        endMs: endMs,
        left: b.left,
        baseline: line.baseline,
        width: b.right - b.left,
        rtl: b.direction == TextDirection.rtl,
      );
    }

    final placed = <(ParticleWord, int, double)>[];
    for (final (i, word) in _inTurn.indexed) {
      final boxes = _boxes[i];
      if (boxes.length == 1) {
        placed.add((
          place(word.start, word.end, word.startMs, word.endMs, boxes.single),
          i,
          0,
        ));
        continue;
      }
      final letters = text.substring(word.start, word.end).characters.toList();
      final duration = word.endMs - word.startMs;
      var at = word.start;
      var offset = 0.0;
      for (final (k, letter) in letters.indexed) {
        final end = at + letter.length;
        final boxes = _boxesOf(at, end);
        if (boxes.isNotEmpty) {
          if (letter.trim().isNotEmpty) {
            placed.add((
              place(
                at,
                end,
                word.startMs + duration * k ~/ letters.length,
                word.startMs + duration * (k + 1) ~/ letters.length,
                boxes.first,
              ),
              i,
              offset,
            ));
          }
          offset += boxes.first.right - boxes.first.left;
        }
        at = end;
      }
    }
    return placed;
  }();

  /// The part of the text sung at [ms], as rectangles.
  @visibleForTesting
  List<Rect> sungAt(int ms) => [
    for (final part in _sungAt(words, ms, 0)) part.rect,
  ];

  /// How far the sweep has come in word [i], including its soft end.
  double _reached(int i, double progress, double edge) {
    final width = _boxes[i].fold(0.0, (sum, b) => sum + b.right - b.left);
    return (width + edge) * progress;
  }

  /// The same with where the sweep is in a part that is still growing (null in
  /// a finished one). Its soft end is [edge] wide and has to leave the word too.
  List<({Rect rect, double? front, bool rtl})> _sungAt(
    List<SuperWord> words,
    int ms,
    double edge,
  ) {
    final sung = <({Rect rect, double? front, bool rtl})>[];
    for (var i = 0; i < words.length; i++) {
      final progress = words[i].progressAt(ms);
      if (progress <= 0) continue;
      // A word wrapped over two lines fills one after the other.
      final boxes = _boxes[i];
      var left = _reached(i, progress, edge);
      for (final box in boxes) {
        if (left <= 0) break;
        final growing = edge > 0 && left < box.right - box.left + edge;
        final reached = left;
        final width = math.min(left, box.right - box.left);
        left -= width;
        final rtl = box.direction == TextDirection.rtl;
        // A bit wider than the box where the word starts, but not into the
        // soft end of the word before.
        final before = growing ? 0 : 1;
        sung.add((
          // Taller than the glyphs' box, so accents are never cut off.
          rect: rtl
              ? Rect.fromLTRB(
                  box.right - width,
                  box.top - 2,
                  box.right + before,
                  box.bottom + 2,
                )
              : Rect.fromLTRB(
                  box.left - before,
                  box.top - 2,
                  box.left + width,
                  box.bottom + 2,
                ),
          front: !growing
              ? null
              : rtl
              ? box.right - reached
              : box.left + reached,
          rtl: rtl,
        ));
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
    final ms = positionMs?.value ?? 0;
    if (!reveal) dim.paint(canvas, Offset.zero);
    final style = painter.text?.style;
    final withParticles =
        particles.visible &&
        style != null &&
        LyricsParticlePainter.ready(_particleWords, style);
    final sungMs = withParticles ? _pace.textMs(ms) : ms;
    final sung = withParticles ? _inTurn : words;
    final edge = _fontSize * (withParticles ? _particleEdge : _edge);
    if (withParticles || reveal) {
      _paintSoft(canvas, size, sung, sungMs, edge);
    } else {
      final rects = sungAt(ms);
      if (rects.isEmpty) return;
      final path = Path();
      rects.forEach(path.addRect);
      canvas
        ..save()
        ..clipPath(path);
      painter.paint(canvas, Offset.zero);
      canvas.restore();
    }
    if (!withParticles) return;
    for (final (word, i, offset) in _placedWords) {
      word.front = _reached(i, sung[i].progressAt(sungMs), edge) - offset;
    }
    LyricsParticlePainter.paint(
      canvas,
      words: _particleWords,
      ms: ms,
      particles: particles,
      fontSize: _fontSize,
      deviceScale: deviceScale,
      color: style.color ?? Colors.white,
      edge: edge,
    );
  }

  /// The sung text with a soft end [edge] wide where it is being sung.
  void _paintSoft(
    Canvas canvas,
    Size size,
    List<SuperWord> words,
    int ms,
    double edge,
  ) {
    final parts = _sungAt(words, ms, edge);
    if (parts.isEmpty) return;
    final path = Path();
    for (final part in parts) {
      path.addRect(part.rect);
    }
    // One layer for the whole line, for as long as a word grows.
    final layer = parts.any((part) => part.front != null);
    canvas
      ..save()
      ..clipPath(path);
    if (layer) canvas.saveLayer((Offset.zero & size).inflate(4), Paint());
    painter.paint(canvas, Offset.zero);
    for (final (:rect, :front, :rtl) in parts) {
      if (front == null) continue;
      canvas.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.dstIn
          ..shader = ui.Gradient.linear(
            Offset(rtl ? front + edge : front - edge, 0),
            Offset(front, 0),
            const [Colors.white, Color(0x00FFFFFF)],
          ),
      );
    }
    if (layer) canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(SuperLinePainter oldDelegate) =>
      oldDelegate.painter != painter ||
      oldDelegate.dimPainter != dimPainter ||
      oldDelegate.positionMs != positionMs ||
      oldDelegate.particles != particles ||
      oldDelegate.reveal != reveal ||
      oldDelegate.deviceScale != deviceScale;
}
