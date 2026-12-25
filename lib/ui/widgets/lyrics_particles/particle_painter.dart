import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../../../models/lyrics_particles.dart';
import 'glyph_points.dart';
import 'particle_sprites.dart';

/// A letter of a held word that is drawn larger and shifted for a moment.
typedef ParticleLetter = ({double end, double center, double scale, double dx});

/// A timed word, or a part of one, and where it sits.
class ParticleWord {
  final String text;
  final int startMs;
  final int endMs;

  /// Where the text starts, and the line it stands on.
  final double left;
  final double baseline;
  final double width;
  final bool rtl;

  /// How far the text is currently moved down (negative: up).
  double lift = 0;

  /// Set while the letters are drawn one by one; positions count from [left].
  List<ParticleLetter>? letters;

  GlyphPoints? _points;

  ParticleWord({
    required this.text,
    required this.startMs,
    required this.endMs,
    required this.left,
    required this.baseline,
    required this.width,
    this.rtl = false,
  });
}

/// How the particles of one kind arrive and move. Distances are in em.
class _Look {
  /// Share of the particles drawn as the shape of the kind; the others are
  /// the fine dust between them.
  final double shapes;
  final double shapeSize;

  /// Brightness of the dust, so that the shapes stand out from it.
  final double dust;

  /// Color mixed into the text color, and how much of it.
  final Color tint;
  final double shapeTint;
  final double dustTint;

  /// The middle of where particles come from, and how far they are spread
  /// around it.
  final Offset from;
  final Offset spread;

  /// Turns per second, at most, of a shape; negative values never turn.
  final double turn;

  /// Whether shapes may start at any angle.
  final bool anyAngle;

  const _Look({
    this.shapes = .1,
    this.shapeSize = .08,
    this.dust = 1,
    this.tint = const Color(0xFFFFFFFF),
    this.shapeTint = 0,
    this.dustTint = 0,
    this.from = Offset.zero,
    this.spread = const Offset(.9, .8),
    this.turn = 0,
    this.anyAngle = false,
  });

  static const Map<LyricsParticleKind, _Look> of = {
    LyricsParticleKind.specks: _Look(shapes: .06, shapeSize: .066),
    LyricsParticleKind.snow: _Look(
      shapes: .1,
      shapeSize: .078,
      dust: .72,
      tint: Color(0xFFD9EEFF),
      shapeTint: .35,
      dustTint: .5,
      from: Offset(.05, -.5),
      spread: Offset(.5, .5),
      turn: .1,
      anyAngle: true,
    ),
    LyricsParticleKind.stars: _Look(
      shapes: .075,
      shapeSize: .095,
      dust: .75,
      tint: Color(0xFFFFEBB0),
      shapeTint: .7,
      dustTint: .25,
      spread: Offset(1.1, 1),
    ),
    LyricsParticleKind.petals: _Look(
      shapes: .12,
      shapeSize: .072,
      dust: .75,
      tint: Color(0xFFFFA9C6),
      shapeTint: .8,
      dustTint: .4,
      from: Offset(.35, -.35),
      spread: Offset(.5, .5),
      turn: .12,
      anyAngle: true,
    ),
    LyricsParticleKind.bubbles: _Look(
      shapes: .11,
      shapeSize: .068,
      dust: .7,
      tint: Color(0xFFBDEBFF),
      shapeTint: .45,
      dustTint: .35,
      from: Offset(0, .45),
      spread: Offset(.4, .4),
    ),
    LyricsParticleKind.embers: _Look(
      shapes: .13,
      shapeSize: .075,
      dust: .85,
      tint: Color(0xFFFF9A4A),
      shapeTint: .75,
      dustTint: .45,
      from: Offset(0, .4),
      spread: Offset(.7, .5),
    ),
  };
}

/// Builds sung words out of particles: they gather in the strokes of a letter
/// as the sweep reaches it and stay there.
///
/// Every particle is a function of the playback position alone. Nothing is
/// simulated or kept between frames, so the particles hang still while
/// paused, follow a seek, and look the same on every display.
abstract final class LyricsParticlePainter {
  /// How long after the last word particles keep stirring. Lines stop being
  /// repainted every frame some time after that.
  static const int _restMs = 1400;

  /// Most particles of one line; a long line at a high density gets fewer per
  /// letter instead.
  static const int maxPerLine = 5000;

  /// How long before the sweep reaches its place a particle appears.
  static const double _leadMs = 280;

  /// Distance between neighbours when all of [GlyphPoints] are used, in em.
  static const double _closest = .032;

  static const int _tableMask = 4095;
  static final Float32List _random = () {
    final random = math.Random(7);
    return Float32List.fromList([
      for (var i = 0; i <= _tableMask; i++) random.nextDouble(),
    ]);
  }();
  static final Float32List _sine = Float32List.fromList([
    for (var i = 0; i <= _tableMask; i++)
      math.sin(i * 2 * math.pi / (_tableMask + 1)),
  ]);

  /// Sine of [turns] full turns.
  static double _sin(double turns) =>
      _sine[(turns * (_tableMask + 1)).toInt() & _tableMask];

  static final Float32List _transforms = Float32List(maxPerLine * 4);
  static final Float32List _squares = Float32List(maxPerLine * 4);
  static final Int32List _colors = Int32List(maxPerLine);

  /// Whether the particles of every word are known; asks for the missing ones
  /// otherwise. Until then the text is to be drawn without particles.
  static bool ready(
    List<ParticleWord> words,
    TextStyle style, {
    bool urgent = true,
  }) {
    var ready = ParticleSprites.instance != null;
    for (final word in words) {
      final points = word._points ??= GlyphPoints.of(
        word.text,
        style,
        direction: word.rtl ? TextDirection.rtl : TextDirection.ltr,
        urgent: urgent,
      );
      if (points == null) ready = false;
    }
    return ready;
  }

  /// Opacity of the plain text under the particles: enough of it to read the
  /// words, little enough for the particles to stand out.
  static double bodyAlpha(LyricsParticles particles) {
    if (!particles.visible) return 1;
    final free = 1 - particles.density / LyricsParticles.maxDensity;
    return .34 + .5 * math.pow(free, 1.6);
  }

  /// Particles for each point of [GlyphPoints], 0 to 1.
  static double _share(double density, double pixelsPerEm, int points) =>
      math.min(
        math.pow(density / LyricsParticles.maxDensity, 1.15) *
            // Closer together than about 2.6 pixels they would merge.
            (pixelsPerEm * pixelsPerEm / 6000).clamp(.2, 1.0),
        maxPerLine / math.max(1, points + 64),
      );

  /// Draws the particles of [words], all of which have to be [ready].
  ///
  /// [opacity] falls to 0 as a line is left, and lets its words drift apart.
  /// Returns the number of particles drawn.
  static int paint(
    Canvas canvas, {
    required List<ParticleWord> words,
    required int ms,
    required LyricsParticles particles,
    required double fontSize,
    required double deviceScale,
    required Color color,
    double opacity = 1,
  }) {
    final sprites = ParticleSprites.instance;
    if (sprites == null ||
        !particles.visible ||
        opacity <= 0 ||
        fontSize <= 0) {
      return 0;
    }
    final look = _Look.of[particles.kind]!;
    var points = 0;
    var restMs = 0;
    for (final word in words) {
      points += word._points?.length ?? 0;
      restMs = math.max(restMs, word.endMs + _restMs);
    }
    final pixels = fontSize * deviceScale;
    final share = _share(particles.density.toDouble(), pixels, points);
    final spacing = _closest / math.sqrt(share);
    // Towards the top of the scale they also grow into each other.
    final fill = .95 + .35 * math.pow(share, 2);
    final dustRadius =
        fontSize * math.max(math.min(spacing * fill, .046), 1.3 / pixels);
    final shapeRadius = fontSize * math.max(look.shapeSize, 2.4 / pixels);

    final dustRow = ParticleSprites.rowFor(dustRadius * deviceScale * 2.4);
    final shapeRow = ParticleSprites.rowFor(shapeRadius * deviceScale * 2.4);
    final dustSquare = ParticleSprites.square(null, dustRow);
    final shapeSquare = ParticleSprites.square(particles.kind, shapeRow);
    final dustScale = ParticleSprites.scaleFor(dustRadius, dustRow);
    final shapeScale = ParticleSprites.scaleFor(shapeRadius, shapeRow);
    int rgb(double tint) =>
        Color.lerp(color, look.tint, tint)!.toARGB32() & 0xFFFFFF;
    final dustColor = rgb(look.dustTint);
    final shapeColor = rgb(look.shapeTint);

    final clock = math.min(ms, restMs) / 1000;
    final apart = (1 - opacity) * (1 - opacity) * .5;
    var n = 0;
    for (final word in words) {
      final glyph = word._points;
      if (glyph == null || ms <= word.startMs - _leadMs) continue;
      final xs = glyph.x;
      final ys = glyph.y;
      final count = math.min(glyph.length, (glyph.length * share).ceil());
      final shapes = (count * look.shapes).ceil();
      final duration = math.max(1, word.endMs - word.startMs);
      final perEm = word.width <= 0 ? 0.0 : fontSize / word.width;
      final letters = word.letters;
      final seed = word.startMs * 31 + word.text.length * 7;
      // The first points are the ones spread widest: the shapes go there, on
      // top of the dust.
      for (var i = count - 1; i >= 0 && n < maxPerLine; i--) {
        final r = seed + i * 5;
        final r1 = _random[r & _tableMask];
        final along = (xs[i] * perEm).clamp(0.0, 1.0);
        final age =
            ms -
            word.startMs -
            (word.rtl ? 1 - along : along) * duration +
            _leadMs * (.55 + .45 * r1);
        if (age <= 0) continue;
        final r2 = _random[(r + 1) & _tableMask];
        final r3 = _random[(r + 2) & _tableMask];
        final r4 = _random[(r + 3) & _tableMask];

        var alpha = .82 + .18 * _sin(clock * (.22 + .2 * r4) + r3);
        var dx = .013 * _sin(clock * (.13 + .12 * r2) + r4);
        var dy = .013 * _sin(clock * (.13 + .12 * r3) + r1);
        final flight = age / (420 + 320 * r2);
        if (flight < 1) {
          final left = (1 - flight) * (1 - flight) * (1 - flight);
          dx += left * (look.from.dx + look.spread.dx * (r3 - .5));
          dy += left * (look.from.dy + look.spread.dy * (r4 - .5));
          // Faint until it is close to its place.
          final near = 1 - left;
          alpha *= near * near;
        }
        if (apart > 0) {
          dx += apart * (r2 - .5);
          dy += apart * (r3 - .6);
        }

        var x = xs[i] * fontSize;
        var y = ys[i] * fontSize;
        if (letters != null) {
          var k = 0;
          while (k < letters.length - 1 && x > letters[k].end) {
            k++;
          }
          final letter = letters[k];
          x = letter.center + (x - letter.center) * letter.scale + letter.dx;
          y *= letter.scale;
        }
        x += word.left + dx * fontSize;
        y += word.baseline + word.lift + dy * fontSize;

        final isShape = i < shapes;
        if (!isShape) alpha *= look.dust;
        final square = isShape ? shapeSquare : dustSquare;
        final scale = (isShape ? shapeScale : dustScale) * (.78 + .44 * r1);
        var cos = scale;
        var sin = 0.0;
        if (isShape && look.anyAngle) {
          final angle = r4 + clock * look.turn * (r2 - .5) * 2;
          cos = scale * _sin(angle + .25);
          sin = scale * _sin(angle);
        }
        final half = square.width / 2;
        final at = n * 4;
        _transforms[at] = cos;
        _transforms[at + 1] = sin;
        _transforms[at + 2] = x - (cos - sin) * half;
        _transforms[at + 3] = y - (sin + cos) * half;
        _squares[at] = square.left;
        _squares[at + 1] = square.top;
        _squares[at + 2] = square.right;
        _squares[at + 3] = square.bottom;
        _colors[n] =
            ((alpha * opacity * 255).round().clamp(0, 255) << 24) |
            (isShape ? shapeColor : dustColor);
        n++;
      }
    }
    if (n == 0) return 0;
    canvas.drawRawAtlas(
      sprites.image,
      Float32List.sublistView(_transforms, 0, n * 4),
      Float32List.sublistView(_squares, 0, n * 4),
      Int32List.sublistView(_colors, 0, n),
      BlendMode.modulate,
      null,
      Paint()..filterQuality = FilterQuality.low,
    );
    return n;
  }
}
