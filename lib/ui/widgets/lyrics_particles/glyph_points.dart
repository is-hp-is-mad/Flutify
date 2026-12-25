import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';

/// Points spread over the ink of a word, in em: multiply by the font size.
///
/// They are ordered from coarse to fine. Any number of points taken from the
/// start covers the whole word evenly, so a lower density uses fewer of the
/// same points.
class GlyphPoints {
  /// From the left edge of the word.
  final Float32List x;

  /// From the baseline, negative above it.
  final Float32List y;

  /// How many points from the start are far enough apart for large shapes.
  final int coarse;

  GlyphPoints._(this.x, this.y, this.coarse);

  int get length => x.length;

  /// Font size at which words are sampled, in pixels.
  static const double _em = 64;

  /// Distances between points, in pixels at [_em].
  static const List<double> _spacing = [20, 10.5, 7.2, 5.2, 4, 3, 2.3, 1.8];

  static const int _maxCached = 600;

  static final LinkedHashMap<_Word, GlyphPoints> _cache = LinkedHashMap();

  /// Words still to do, in order: those of the line being sung before others.
  static final LinkedHashSet<_Word> _urgent = LinkedHashSet();
  static final LinkedHashSet<_Word> _later = LinkedHashSet();
  static bool _running = false;
  static bool _listening = false;
  static int _session = 0;

  /// Nothing is tried before this after a failure.
  static DateTime? _pausedUntil;

  /// Counts up whenever points asked for through [of] have become available.
  static final ValueNotifier<int> revision = ValueNotifier(0);

  /// The points of [text] in [style], or null while they are being worked out.
  /// Font size and color don't matter. [urgent] words
  /// come before the others.
  static GlyphPoints? of(
    String text,
    TextStyle style, {
    TextDirection direction = TextDirection.ltr,
    bool urgent = false,
  }) {
    final word = _Word(text, style, direction);
    final points = _cache.remove(word);
    if (points != null) {
      _cache[word] = points;
      return points;
    }
    if (_pausedUntil?.isAfter(DateTime.now()) ?? false) return null;
    (urgent ? _urgent : _later).add(word);
    if (!_running) {
      _running = true;
      if (!_listening) {
        _listening = true;
        PaintingBinding.instance.systemFonts.addListener(_cache.clear);
      }
      unawaited(_work(_session));
    }
    return null;
  }

  /// Forgets everything, including work a finished test has left hanging.
  @visibleForTesting
  static void debugReset() {
    _session++;
    _running = false;
    _pausedUntil = null;
    _urgent.clear();
    _later.clear();
    _cache.clear();
  }

  /// Works through the queue one word at a time, so that a new song doesn't
  /// hold up a frame.
  static Future<void> _work(int session) async {
    // Asked for while painting: start after that.
    await null;
    while (session == _session && (_urgent.isNotEmpty || _later.isNotEmpty)) {
      final word = (_urgent.isNotEmpty ? _urgent : _later).first;
      GlyphPoints? points;
      try {
        points = await _sample(word);
      } catch (_) {
        // The GPU can be out of reach, as for an app in the background. Text
        // stays plain until a later try works out.
      }
      if (session != _session) return;
      if (points == null) {
        _pausedUntil = DateTime.now().add(const Duration(seconds: 2));
        _urgent.clear();
        _later.clear();
        break;
      }
      _urgent.remove(word);
      _later.remove(word);
      _cache[word] = points;
      if (_cache.length > _maxCached) _cache.remove(_cache.keys.first);
      revision.value++;
    }
    if (session == _session) _running = false;
  }

  static Future<GlyphPoints> _sample(_Word word) async {
    final painter = TextPainter(
      text: TextSpan(text: word.text, style: word.style),
      textDirection: word.direction,
      textScaler: TextScaler.noScaling,
    )..layout();
    final baseline = painter.computeDistanceToActualBaseline(
      TextBaseline.alphabetic,
    );
    const margin = 8;
    final width = painter.width.ceil() + margin * 2;
    final height = painter.height.ceil() + margin * 2;
    final recorder = ui.PictureRecorder();
    painter.paint(ui.Canvas(recorder), const Offset(margin + .0, margin + .0));
    painter.dispose();
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    picture.dispose();
    final data = await image.toByteData();
    image.dispose();
    if (data == null) throw StateError('no pixels');
    final alpha = Uint8List(width * height);
    for (var i = 0; i < alpha.length; i++) {
      alpha[i] = data.getUint8(i * 4 + 3);
    }
    final picked = spread(alpha, width, height);
    final x = Float32List(picked.length);
    final y = Float32List(picked.length);
    for (var i = 0; i < picked.length; i++) {
      x[i] = (picked[i] % width + .5 - margin) / _em;
      y[i] = (picked[i] ~/ width + .5 - margin - baseline) / _em;
    }
    return GlyphPoints._(x, y, coarseOf(picked, width));
  }

  /// How many of [picked] belong to the coarsest distance.
  @visibleForTesting
  static int coarseOf(List<int> picked, int width) {
    final limit = _spacing.first * _spacing.first;
    for (var i = 1; i < picked.length; i++) {
      for (var k = 0; k < i; k++) {
        final dx = picked[i] % width - picked[k] % width;
        final dy = picked[i] ~/ width - picked[k] ~/ width;
        if (dx * dx + dy * dy < limit) return i;
      }
    }
    return picked.length;
  }

  /// How far particles stay away from the edge of a stroke, in pixels: they
  /// are not points, and would make it thicker. The finest ones may come
  /// closer.
  static const int _inset = 2;

  /// Picks opaque pixels of [alpha] at ever smaller distances from each other;
  /// returns their indices.
  @visibleForTesting
  static List<int> spread(Uint8List alpha, int width, int height) {
    bool ink(int x, int y) =>
        x >= 0 &&
        y >= 0 &&
        x < width &&
        y < height &&
        alpha[y * width + x] > 150;
    final inside = <int>[];
    final rim = <int>[];
    final edge = <int>[];
    for (var i = 0; i < alpha.length; i++) {
      final x = i % width;
      final y = i ~/ width;
      if (!ink(x, y)) continue;
      bool deep(int by) =>
          ink(x - by, y) && ink(x + by, y) && ink(x, y - by) && ink(x, y + by);
      (deep(_inset)
              ? inside
              : deep(1)
              ? rim
              : edge)
          .add(i);
    }
    final random = math.Random(alpha.length);
    inside.shuffle(random);
    rim.shuffle(random);
    edge.shuffle(random);
    final picked = <int>[];
    final taken = Uint8List(alpha.length);
    for (final spacing in _spacing) {
      final reach = spacing.floor();
      final limit = spacing * spacing;
      void take(int pixel) {
        final px = pixel % width;
        final py = pixel ~/ width;
        for (var dy = -reach; dy <= reach; dy++) {
          final row = py + dy;
          if (row < 0 || row >= height) continue;
          for (var dx = -reach; dx <= reach; dx++) {
            final column = px + dx;
            if (column < 0 || column >= width) continue;
            if (dx * dx + dy * dy < limit) taken[row * width + column] = 1;
          }
        }
      }

      taken.fillRange(0, taken.length, 0);
      picked.forEach(take);
      void pick(int pixel) {
        if (taken[pixel] != 0) return;
        picked.add(pixel);
        take(pixel);
      }

      inside.forEach(pick);
      // Strokes too thin to have an inside, and tips.
      if (spacing >= 4) {
        rim.forEach(pick);
        edge.forEach(pick);
      } else if (spacing < 3) {
        rim.forEach(pick);
      }
    }
    return picked;
  }
}

/// A word in a style, brought to the size it is sampled at.
@immutable
class _Word {
  final String text;
  final TextStyle style;
  final TextDirection direction;

  _Word(this.text, TextStyle style, this.direction)
    : style = TextStyle(
        fontFamily: style.fontFamily,
        fontFamilyFallback: style.fontFamilyFallback,
        fontWeight: style.fontWeight,
        fontStyle: style.fontStyle,
        fontVariations: style.fontVariations,
        fontFeatures: style.fontFeatures,
        locale: style.locale,
        letterSpacing:
            (style.letterSpacing ?? 0) /
            (style.fontSize ?? 14) *
            GlyphPoints._em,
        fontSize: GlyphPoints._em,
        color: const Color(0xFFFFFFFF),
      );

  @override
  bool operator ==(Object other) =>
      other is _Word &&
      other.text == text &&
      other.direction == direction &&
      other.style == style;

  @override
  int get hashCode => Object.hash(text, direction, style);
}
