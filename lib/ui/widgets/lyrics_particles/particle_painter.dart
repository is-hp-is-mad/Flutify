import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../../../models/lyrics_particles.dart';
import 'glyph_points.dart';
import 'particle_pace.dart';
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

  /// How far the sweep has come, from where the word starts to be read; its
  /// soft end lies behind it. Negative before the word, and larger than
  /// [width] once the soft end is leaving it.
  double front = 0;

  /// How far the text is currently moved down (negative: up).
  double lift = 0;

  /// Set while the letters are drawn one by one; positions count from [left].
  List<ParticleLetter>? letters;

  GlyphPoints? _points;

  /// How long before the voice the particles come where the word starts, and
  /// where it ends.
  double _leadIn = 0;
  double _leadOut = 0;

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

/// How the particles of one kind look and arrive. Distances are in em.
class _Look {
  /// Radius of the shapes of the kind; between them is fine dust.
  final double size;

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

  const _Look({
    required this.size,
    this.dust = .6,
    this.tint = const Color(0xFFFFFFFF),
    this.shapeTint = 0,
    this.dustTint = 0,
    this.from = Offset.zero,
    this.spread = const Offset(.7, .6),
  });

  static const Map<LyricsParticleKind, _Look> of = {
    LyricsParticleKind.specks: _Look(size: .085, dust: 1),
    LyricsParticleKind.snow: _Look(
      size: .18,
      tint: Color(0xFFD9EEFF),
      shapeTint: .35,
      dustTint: .5,
      from: Offset(.05, -.5),
      spread: Offset(.5, .4),
    ),
    LyricsParticleKind.stars: _Look(
      size: .21,
      tint: Color(0xFFFFEBB0),
      shapeTint: .7,
      dustTint: .25,
    ),
    LyricsParticleKind.petals: _Look(
      size: .185,
      tint: Color(0xFFFFA9C6),
      shapeTint: .8,
      dustTint: .4,
      from: Offset(.4, -.35),
      spread: Offset(.4, .4),
    ),
    LyricsParticleKind.bubbles: _Look(
      size: .185,
      tint: Color(0xFFBDEBFF),
      shapeTint: .45,
      dustTint: .35,
      from: Offset(0, .45),
      spread: Offset(.4, .3),
    ),
    LyricsParticleKind.embers: _Look(
      size: .31,
      tint: Color(0xFFFFA24D),
      shapeTint: .6,
      dustTint: .45,
      from: Offset(0, .45),
      spread: Offset(.5, .3),
    ),
  };
}

/// Builds words out of particles where they are being sung: they gather in the
/// strokes of a letter as the sweep reaches it, and give way to the text as
/// that becomes solid behind the sweep. Text that has been sung has none.
///
/// Every particle is a function of the playback position alone. Nothing is
/// simulated or kept between frames, so the particles hang still while
/// paused, follow a seek, and look the same on every display.
abstract final class LyricsParticlePainter {
  /// Most particles drawn at a time.
  static const int maxPerLine = 5000;

  /// A word gives up its particles this long after its end even where the
  /// sweep waits in it for the next one.
  static const int _coolMs = ParticlePace.lagMs;
  static const int _fadeMs = 180;

  /// Smallest radius of a shape that can be told apart, in device pixels.
  static const double _minShape = 6.4;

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

  /// The pace of a line of [words], and with it how early their particles come.
  static ParticlePace pace(List<ParticleWord> words, double fontSize) {
    final pace = ParticlePace([
      for (final word in words)
        (
          startMs: word.startMs,
          endMs: word.endMs,
          width: word.width / fontSize,
        ),
    ]);
    for (final word in words) {
      word
        .._leadIn = pace.leadMs(word.startMs)
        .._leadOut = pace.leadMs(word.endMs);
    }
    return pace;
  }

  /// Particles for each point of [GlyphPoints], 0 to 1.
  static double _share(double density, double pixelsPerEm) =>
      math.pow(density / LyricsParticles.maxDensity, 1.15) *
      // Closer together than about 2.6 pixels they would merge.
      (pixelsPerEm * pixelsPerEm / 6000).clamp(.04, 1.0);

  /// Draws the particles of [words], all of which have to be [ready] and to
  /// have their [pace].
  ///
  /// The text becomes solid over a width of [edge] behind the front of each
  /// word, and the particles disappear with that. Returns how many were drawn.
  static int paint(
    Canvas canvas, {
    required List<ParticleWord> words,
    required int ms,
    required LyricsParticles particles,
    required double fontSize,
    required double deviceScale,
    required Color color,
    required double edge,
    double opacity = 1,
  }) {
    final sprites = ParticleSprites.instance;
    if (sprites == null ||
        !particles.visible ||
        opacity <= 0 ||
        edge <= 0 ||
        fontSize <= 0) {
      return 0;
    }
    final look = _Look.of[particles.kind]!;
    final pixels = fontSize * deviceScale;
    final share = _share(particles.density.toDouble(), pixels);
    final spacing = _closest / math.sqrt(share);
    // Towards the top of the scale they also grow into each other.
    final fill = .95 + .35 * math.pow(share, 2);
    final dustRadius =
        fontSize * math.max(math.min(spacing * fill, .046), 1.3 / pixels);
    final shapeRadius = fontSize * math.max(look.size, _minShape / pixels);

    final dustRow = ParticleSprites.rowFor(dustRadius * deviceScale * 2.4);
    // Larger than needed: the shapes grow, and small ones stay sharper.
    final shapeRow = ParticleSprites.rowFor(shapeRadius * deviceScale * 3.4);
    final dustSquare = ParticleSprites.square(null, dustRow);
    final shapeSquare = ParticleSprites.square(particles.kind, shapeRow);
    final dustScale = ParticleSprites.scaleFor(dustRadius, dustRow);
    final shapeScale = ParticleSprites.scaleFor(shapeRadius, shapeRow);
    int rgb(double tint) =>
        Color.lerp(color, look.tint, tint)!.toARGB32() & 0xFFFFFF;
    final dustColor = rgb(look.dustTint);
    final shapeColor = rgb(look.shapeTint);

    final clock = ms / 1000;
    // Fewer of the shapes, too, but never so few that the kind is lost.
    final shapeShare = .3 + .7 * particles.density / LyricsParticles.maxDensity;
    var n = 0;
    for (final word in words) {
      final glyph = word._points;
      if (glyph == null ||
          ms <= word.startMs - word._leadIn ||
          word.front >= word.width + edge) {
        continue;
      }
      final cooled = (ms - word.endMs - _coolMs) / _fadeMs;
      if (cooled >= 1) continue;
      final warmth = cooled <= 0 ? opacity : opacity * (1 - cooled);
      final xs = glyph.x;
      final ys = glyph.y;
      final count = math.min(glyph.length, (glyph.length * share).ceil());
      final shapes = math.min(count, (glyph.coarse * shapeShare).ceil());
      final duration = math.max(1, word.endMs - word.startMs);
      final perEm = word.width <= 0 ? 0.0 : fontSize / word.width;
      final letters = word.letters;
      final seed = word.startMs * 31 + word.text.length * 7;
      // The first points are the ones spread widest: the shapes go there, on
      // top of the dust.
      for (var i = count - 1; i >= 0 && n < maxPerLine; i--) {
        final r = seed + i * 5;
        final r1 = _random[r & _tableMask];
        final across = (xs[i] * perEm).clamp(0.0, 1.0);
        final along = word.rtl ? 1 - across : across;
        // How solid the text is here. The last part belongs to it alone.
        final solid = (word.front - along * word.width) / edge;
        if (solid >= .92) continue;
        final lead = word._leadIn + (word._leadOut - word._leadIn) * along;
        final age =
            ms - word.startMs - along * duration + lead * (.6 + .4 * r1);
        if (age <= 0) continue;
        final r2 = _random[(r + 1) & _tableMask];
        final r3 = _random[(r + 2) & _tableMask];
        final r4 = _random[(r + 3) & _tableMask];

        final isShape = i < shapes;
        var alpha = .82 + .18 * _sin(clock * (.22 + .2 * r4) + r3);
        var scale = .78 + .44 * r1;
        var angle = 0.0;
        double dx;
        double dy;
        if (isShape) {
          (alpha, scale, angle, dx, dy) = _move(
            particles.kind,
            clock,
            r2,
            r3,
            r4,
          );
        } else {
          alpha *= look.dust;
          dx = .013 * _sin(clock * (.13 + .12 * r2) + r4);
          dy = .013 * _sin(clock * (.13 + .12 * r3) + r1);
        }
        if (solid > .45) alpha *= (.92 - solid) / .47;
        final flight = age / (lead * (.87 + .47 * r2));
        if (flight < 1) {
          final left = (1 - flight) * (1 - flight) * (1 - flight);
          dx += left * (look.from.dx + look.spread.dx * (r3 - .5));
          dy += left * (look.from.dy + look.spread.dy * (r4 - .5));
          // Faint until it is close to its place.
          final near = 1 - left;
          alpha *= near * near;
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

        final square = isShape ? shapeSquare : dustSquare;
        scale *= isShape ? shapeScale : dustScale;
        var cos = scale;
        var sin = 0.0;
        if (angle != 0) {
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
            ((alpha * warmth * 255).round().clamp(0, 255) << 24) |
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

  /// How a shape moves at [clock] seconds: brightness, size, angle in turns and
  /// the distance from its place in em. Everything repeats, as a held word can
  /// take any time.
  static (double, double, double, double, double) _move(
    LyricsParticleKind kind,
    double clock,
    double r2,
    double r3,
    double r4,
  ) {
    // From 0 to 1 over and over, faint at both ends.
    double round(double seconds) => (clock / seconds + r3) % 1;
    double ends(double t) => math.min(1, 5 * math.min(t, 1 - t));
    switch (kind) {
      case LyricsParticleKind.specks:
        return (
          .8 + .2 * _sin(clock * (.5 + .3 * r4) + r3),
          .8 + .4 * r2,
          0,
          .02 * _sin(clock * .4 + r4),
          .02 * _sin(clock * .3 + r2),
        );
      case LyricsParticleKind.snow:
        // Sinks, swaying and slowly turning.
        final t = round(1.5 + .5 * r2);
        return (
          ends(t),
          .85 + .3 * r4,
          r4 + clock * .16 * (r2 < .5 ? 1 : -1),
          .05 * _sin(t + r2),
          .34 * (t - .5),
        );
      case LyricsParticleKind.stars:
        // Stays, and flashes up.
        final t = round(.8 + .5 * r2);
        final flash = _sin(t / 2);
        return (.4 + .6 * flash, .5 + .65 * flash, 0, 0, 0);
      case LyricsParticleKind.petals:
        // Rocks from side to side on its way down.
        final t = round(1.4 + .5 * r2);
        final rock = _sin(2 * t + r4);
        return (
          ends(t),
          .85 + .3 * r2,
          .1 + .3 * (r4 - .5) + .11 * rock,
          -.26 * (t - .5) + .05 * rock,
          .24 * (t - .5) - .025 * _sin(4 * t + 2 * r4),
        );
      case LyricsParticleKind.bubbles:
        // Rises, growing, and bursts.
        final t = round(1.1 + .5 * r2);
        final burst = math.max(0.0, (t - .88) / .12);
        return (
          math.min(1, 6 * t) * (1 - burst),
          (.55 + .55 * t + .25 * burst) * (.8 + .4 * r4),
          0,
          .045 * _sin(1.5 * t + r2),
          -.36 * (t - .5),
        );
      case LyricsParticleKind.embers:
        // Shoots up and flickers.
        final t = round(.55 + .3 * r2);
        final aside = r4 - .5;
        return (
          ends(t) * (.85 + .15 * _sin(clock * 5 + r2)),
          (1.15 - .4 * t) * (.8 + .4 * r2),
          .12 * aside,
          .22 * aside * (t - .5),
          -.56 * (t - .5),
        );
    }
  }
}
