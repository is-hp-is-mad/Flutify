import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../models/lyrics_particles.dart';

/// A timed word and where it sits; [boxes] has more than one entry when the
/// word is wrapped over several lines.
@immutable
class ParticleWord {
  final int startMs;
  final int endMs;
  final List<ui.TextBox> boxes;

  const ParticleWord({
    required this.startMs,
    required this.endMs,
    required this.boxes,
  });

  /// The point of the text sung at [t] (0 to 1), at the top of its line, and
  /// the height of that line. Null for a word without any box.
  ({double x, double top, double height, bool rtl})? _at(double t) {
    if (boxes.isEmpty) return null;
    var left = boxes.fold(0.0, (sum, b) => sum + b.right - b.left) * t;
    for (final (i, box) in boxes.indexed) {
      final width = box.right - box.left;
      if (left > width && i < boxes.length - 1) {
        left -= width;
        continue;
      }
      final rtl = box.direction == TextDirection.rtl;
      final along = math.min(left, width);
      return (
        x: rtl ? box.right - along : box.left + along,
        top: box.top,
        height: box.bottom - box.top,
        rtl: rtl,
      );
    }
    return null;
  }
}

/// Soft light specks that leave the edge of the word-by-word sweep, drift up
/// and fade out.
///
/// Every speck is a function of the playback position alone. Nothing is
/// simulated or kept between frames, so the specks hang still while paused,
/// follow a seek, and look the same on every display. They are drawn as small
/// gradient squares: no offscreen layer and no image.
abstract final class LyricsParticlePainter {
  /// The longest a speck lives, counted from the moment it appears.
  static const int maxLifeMs = 1500;

  /// Drawn radius relative to the bright core, leaving room for the halo.
  static const double _halo = 3.6;

  static Color? _shaderColor;
  static ui.Shader? _shader;

  /// Unit circle: a bright core with a wide, faint halo.
  static ui.Shader _speck(Color color) {
    if (_shader == null || _shaderColor != color) {
      _shaderColor = color;
      _shader = ui.Gradient.radial(
        Offset.zero,
        1,
        [
          for (final alpha in const [1.0, .9, .3, .1, .0])
            color.withValues(alpha: alpha),
        ],
        const [0, .2, .36, .62, 1],
      );
    }
    return _shader!;
  }

  /// Fixed pseudo-random number in `[0, 1)` for one property of one speck.
  static double _random(int word, int index, int property) {
    final v =
        math.sin(word * 12.9898 + index * 78.233 + property * 37.719) *
        43758.5453;
    return v - v.floorToDouble();
  }

  /// Calls [draw] for every speck visible at [ms]; `radius` is that of the
  /// bright core. [fontSize] scales the paths and the sizes.
  static void visit({
    required List<ParticleWord> words,
    required int ms,
    required LyricsParticles amount,
    required double fontSize,
    required void Function(double x, double y, double radius, double alpha)
    draw,
  }) {
    if (amount == LyricsParticles.off || fontSize <= 0) return;
    // Larger text gets larger specks, but not in proportion: on a super screen
    // they would turn into blobs.
    final size = 1.55 * math.pow(fontSize / 30, .75);
    for (final word in words) {
      final start = word.startMs;
      final duration = math.max(1, word.endMs - start);
      if (ms <= start || ms >= start + duration + maxLifeMs) continue;
      // A held note glows more and carries its specks a little higher.
      final held = ((duration - 600) / 1400).clamp(0.0, 1.0);
      final expected = duration * amount.perSecond * (1 + .5 * held) / 1000;
      // Round up or down at random, so that a run of very short words still
      // gets the right number altogether.
      final count = (expected + _random(start, 0, 0)).floor();
      for (var i = 0; i < count; i++) {
        final born =
            duration * (i + .1 + .8 * _random(start, i, 1)) / count + start;
        final age = ms - born;
        // Specks appear in order.
        if (age <= 0) break;
        final life = 850 + 550 * _random(start, i, 2) + 100 * held;
        if (age >= life) continue;
        final at = word._at((born - start) / duration);
        if (at == null) break;

        final u = age / life;
        final eased = 1 - (1 - u) * (1 - u);
        final rise = fontSize * (.55 + .7 * _random(start, i, 3));
        final side = fontSize * .9 * (_random(start, i, 4) - .4);
        final sway =
            fontSize *
            .06 *
            math.sin(2 * math.pi * (.8 * u + _random(start, i, 5)));
        final forward = side * eased + sway * u;
        final depth = _random(start, i, 6);
        final appear = math.min(1.0, age / 140);
        draw(
          at.x + (at.rtl ? -forward : forward),
          at.top +
              at.height * (.14 + .38 * _random(start, i, 7)) -
              rise * eased * (1 + .25 * held),
          size * (.7 + .9 * depth * depth) * (1 - .35 * u),
          appear *
              appear *
              (3 - 2 * appear) *
              math.pow(1 - u, .9) *
              (.7 + .3 * depth),
        );
      }
    }
  }

  static void paint(
    Canvas canvas, {
    required List<ParticleWord> words,
    required int ms,
    required LyricsParticles amount,
    required double fontSize,
    required Color color,
    double opacity = 1,
  }) {
    if (opacity <= 0) return;
    final paint = Paint()
      ..isAntiAlias = false
      ..shader = _speck(color.withValues(alpha: 1));
    visit(
      words: words,
      ms: ms,
      amount: amount,
      fontSize: fontSize,
      draw: (x, y, radius, alpha) {
        paint.color = Colors.black.withValues(alpha: alpha * opacity);
        canvas
          ..save()
          ..translate(x, y)
          ..scale(radius * _halo)
          ..drawRect(const Rect.fromLTRB(-1, -1, 1, 1), paint)
          ..restore();
      },
    );
  }
}
