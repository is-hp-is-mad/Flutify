import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../../services/audio/audio_rhythm.dart';
import 'rhythm_palette.dart';

/// Painter for the flowing cover background. The recipe matches the native
/// Android background (AppleMusicBackgroundPlugin.kt), so both sides show the
/// same blur:
///
/// - Composited on an offscreen canvas at 1/[downscale] resolution and 1.3x the
///   screen size: black base + three copies of the cover (side length 1.3x the
///   canvas's long side, each rotating with a period of -120s / 90s / 70s, the
///   last two with fixed offsets), cover saturation [saturation];
/// - Then a fixed dimming/brightening layer (dark: 50% black + 5% white; light:
///   30% black + 10% white);
/// - The blur radius corresponds to Android RenderScript's radius 25 (σ≈10.6
///   small pixels), with clamped edges;
/// - Scaled up to 1.3x the screen and center-cropped (-15% offset), drawn the
///   same way as natively.
///
/// Low-resolution compositing + bilinear upscaling is about 1/64 of the pixel
/// work at screen resolution.
class LiquidArtworkPainter extends CustomPainter {
  static const double downscale = 8;

  /// RenderScript `ScriptIntrinsicBlur` uses σ = 0.4 * radius + 0.6, with
  /// radius at its maximum of 25.
  static const double blurSigma = 0.4 * 25 + 0.6;
  static const double saturation = 2.5;

  /// Rotation period of each cover copy (milliseconds); negative means
  /// counterclockwise. Same as native.
  static const List<double> periodsMs = [-120000, 90000, 70000];

  /// The same luma weights as native (Android ColorMatrix.setSaturation).
  static const List<double> _luma = [0.213, 0.715, 0.072];

  /// Visible for tests: counts how many times the offscreen blur is actually
  /// rasterized (shouldn't keep growing on phase-advance frames).
  @visibleForTesting
  static int debugRasterizeCount = 0;

  static final List<_BakedArtwork> _cache = [];
  static const int _maxCacheEntries = 2;

  /// Phase = seconds flowed so far (not wrapped; the painter converts it into
  /// angles per period).
  final ValueListenable<double> phase;
  final Animation<double> fade;
  final ui.Image? image;

  /// The previous cover kept underneath during a track change fade-in, frozen
  /// at the moment of the change via [previousPhase].
  final ui.Image? previous;
  final double previousPhase;
  final bool dark;

  /// The lyrics background's rhythm for this frame. Null or
  /// [RhythmLook.still] draws exactly the plain flow.
  final ValueListenable<RhythmLook>? rhythm;

  /// Colors of the lights that beats switch on.
  final ValueListenable<RhythmPalette>? palette;

  LiquidArtworkPainter({
    required this.phase,
    required this.fade,
    required this.image,
    this.previous,
    this.previousPhase = 0,
    this.dark = true,
    this.rhythm,
    this.palette,
  }) : super(repaint: Listenable.merge([phase, fade, rhythm]));

  RhythmLook get _look => rhythm?.value ?? RhythmLook.still;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final look = _look;
    final still = identical(look, RhythmLook.still);
    final extra = look.zoom.clamp(0.0, 0.2);
    canvas.save();
    if (extra > 0) {
      final center = size.center(Offset.zero);
      canvas
        ..clipRect(Offset.zero & size)
        ..translate(center.dx, center.dy)
        ..scale(1 + extra)
        ..translate(-center.dx, -center.dy);
    }
    final previous = this.previous;
    if (previous != null) {
      _paintBackground(canvas, size, previous, previousPhase, 1);
    }
    final image = this.image;
    final alpha = fade.value.clamp(0.0, 1.0);
    if (image != null && alpha > 0) {
      _paintBackground(canvas, size, image, phase.value, alpha);
    }
    canvas.restore();
    if (!still) {
      final shown = previous != null ? 1.0 : (image != null ? alpha : 0.0);
      if (shown > 0) _paintLight(canvas, size, look, shown);
    }
  }

  /// Where each light sits, as fractions of the background; they wander
  /// slowly around these places.
  static const List<Offset> lightPlaces = [
    Offset(0.24, 0.22),
    Offset(0.80, 0.48),
    Offset(0.28, 0.80),
  ];

  static const int _gridColumns = 18;
  static const int _gridRows = 24;

  /// The dimming layer with the lights in it: a coarse grid of colors, since
  /// everything here is as soft as the background. Under a light the dimming
  /// thins out, so the cover itself lights up in its own colors, and a little
  /// of the light's color comes on top, which is what shows on dark covers.
  /// Two plain draws, whatever the number of lights.
  void _paintLight(Canvas canvas, Size size, RhythmLook look, double shown) {
    final light = palette?.value ?? RhythmPalette.neutral;
    final seconds = phase.value;
    final scale = math.sqrt(size.width * size.height);
    final base = dark ? 0x80 / 255 : 0x4D / 255;
    // Bright covers get less of the lift too.
    final dim = base * (1 - (look.lift * light.strength).clamp(-0.2, 0.4));
    const columns = _gridColumns + 1;
    const rows = _gridRows + 1;
    final positions = Float32List(columns * rows * 2);
    final shades = Int32List(columns * rows);
    final tints = Int32List(columns * rows);
    for (var row = 0; row < rows; row++) {
      for (var column = 0; column < columns; column++) {
        final at = row * columns + column;
        final x = size.width * column / _gridColumns;
        final y = size.height * row / _gridRows;
        positions[at * 2] = x;
        positions[at * 2 + 1] = y;
        var gain = 1.0;
        var red = 0.0, green = 0.0, blue = 0.0;
        for (var i = 0; i < lightPlaces.length; i++) {
          final level = look.lights[i];
          if (level <= 0) continue;
          final place = lightPlaces[i];
          final dx =
              x -
              size.width * (place.dx + 0.10 * math.sin(seconds * 0.21 + i * 2));
          final dy =
              y -
              size.height *
                  (place.dy + 0.07 * math.cos(seconds * 0.17 + i * 1.7));
          final reach = scale * (0.42 + 0.12 * level);
          final near = 1 - math.sqrt(dx * dx + dy * dy) / reach;
          if (near <= 0) continue;
          final amount = near * near * (3 - 2 * near) * level * light.strength;
          gain *= 1 + 0.55 * amount;
          red += 0.18 * amount * light.colors[i].r;
          green += 0.18 * amount * light.colors[i].g;
          blue += 0.18 * amount * light.colors[i].b;
        }
        final shade = (1 - (1 - dim) * gain).clamp(0.0, 1.0) * shown;
        shades[at] = (shade * 255).round() << 24;
        final white = dark ? 0x0D / 255 : 0x1A / 255;
        int channel(double tint) =>
            ((white + tint).clamp(0.0, 1.0) * shown * 255).round();
        tints[at] =
            0xFF000000 |
            channel(red) << 16 |
            channel(green) << 8 |
            channel(blue);
      }
    }
    void draw(Int32List colors, BlendMode mode) {
      final mesh = ui.Vertices.raw(
        ui.VertexMode.triangles,
        positions,
        colors: colors,
        indices: _gridIndices,
      );
      canvas.drawVertices(mesh, BlendMode.dst, Paint()..blendMode = mode);
      mesh.dispose();
    }

    draw(shades, BlendMode.srcOver);
    draw(tints, BlendMode.screen);
  }

  static final Uint16List _gridIndices = _buildGridIndices();

  static Uint16List _buildGridIndices() {
    final indices = Uint16List(_gridColumns * _gridRows * 6);
    var at = 0;
    for (var row = 0; row < _gridRows; row++) {
      for (var column = 0; column < _gridColumns; column++) {
        final corner = row * (_gridColumns + 1) + column;
        final below = corner + _gridColumns + 1;
        for (final index in [
          corner,
          corner + 1,
          below,
          corner + 1,
          below + 1,
          below,
        ]) {
          indices[at++] = index;
        }
      }
    }
    return indices;
  }

  /// Rotates and composites the cached low-resolution blurred covers at the
  /// current phase, then paints the result onto [canvas] at [alpha].
  ///
  /// A 2D isotropic Gaussian blur is invariant under rotation and translation:
  /// "saturation boost + Gaussian blur" is pre-baked into a `ui.Image` at low
  /// resolution (only once per cover or size change), and each frame only draws
  /// it with 3 matrix transforms, saving the per-frame
  /// `PictureRecorder + saveLayer(ImageFilter.blur) + toImageSync`.
  void _paintBackground(
    Canvas canvas,
    Size size,
    ui.Image image,
    double elapsedSeconds,
    double alpha,
  ) {
    // The offscreen canvas covers 1.3x the screen (logical pixels), scaled down
    // internally by 1/downscale.
    final bufW = size.width * 1.3;
    final bufH = size.height * 1.3;
    final w = math.max(1, (bufW / downscale).round());
    final h = math.max(1, (bufH / downscale).round());
    final smallSide = math.max(1, (math.max(w, h) * 1.3).round());
    final baked = _obtainBaked(image, smallSide);

    final screenRect = Offset.zero & size;
    canvas
      ..save()
      ..clipRect(screenRect);
    if (alpha < 1.0) {
      canvas.saveLayer(
        screenRect,
        Paint()..color = Color.fromRGBO(0, 0, 0, alpha),
      );
    }
    canvas.translate(-size.width * 0.15, -size.height * 0.15);
    _compose(canvas, bufW, bufH, baked, elapsedSeconds);
    if (alpha < 1.0) {
      canvas.restore();
    }
    canvas.restore();
  }

  static _BakedArtwork _obtainBaked(ui.Image image, int smallSide) {
    for (var i = 0; i < _cache.length; i++) {
      final entry = _cache[i];
      if (identical(entry.source, image) && entry.smallSide == smallSide) {
        if (i != 0) {
          _cache
            ..removeAt(i)
            ..insert(0, entry);
        }
        return entry;
      }
    }
    debugRasterizeCount++;
    final created = _BakedArtwork.rasterize(
      image: image,
      smallSide: smallSide,
      blurSigma: blurSigma,
      saturationMatrix: _saturationMatrix(saturation),
    );
    _cache.insert(0, created);
    while (_cache.length > _maxCacheEntries) {
      _cache.removeLast().dispose();
    }
    return created;
  }

  /// Black base + three rotating pre-blurred covers + a fixed dimming layer, in
  /// logical pixel coordinates of [w]x[h].
  void _compose(
    Canvas canvas,
    double w,
    double h,
    _BakedArtwork baked,
    double elapsedSeconds,
  ) {
    canvas.drawRect(
      Rect.fromLTWH(0, 0, w, h),
      Paint()..color = const Color(0xFF000000),
    );
    final side = math.max(w, h) * 1.3;
    final paint = Paint()..filterQuality = FilterQuality.low;
    final clampedSrc = Rect.fromLTWH(
      0,
      0,
      baked.clamped.width.toDouble(),
      baked.clamped.height.toDouble(),
    );
    final clampedDst = Rect.fromLTWH(0, 0, side, side);
    final padInBuf = side * (baked.pad / baked.smallSide);
    final featheredSrc = Rect.fromLTWH(
      0,
      0,
      baked.feathered.width.toDouble(),
      baked.feathered.height.toDouble(),
    );
    final featheredDst = Rect.fromLTWH(
      -padInBuf,
      -padInBuf,
      side + padInBuf * 2,
      side + padInBuf * 2,
    );
    for (var i = 0; i < 3; i++) {
      final angle =
          (elapsedSeconds * 1000 / periodsMs[i]).remainder(1.0) * 2 * math.pi;
      canvas
        ..save()
        ..transform(_layerMatrix(i, angle, w, h, side).storage);
      if (i == 0) {
        canvas.drawImageRect(baked.clamped, clampedSrc, clampedDst, paint);
      } else {
        canvas.drawImageRect(
          baked.feathered,
          featheredSrc,
          featheredDst,
          paint,
        );
      }
      canvas.restore();
    }
    // With the rhythm on, [_paintLight] dims (and lights) everything at the
    // end instead.
    if (!identical(_look, RhythmLook.still)) return;
    // Dim + slight brighten (same order and values as native).
    canvas
      ..drawRect(
        Rect.fromLTWH(0, 0, w, h),
        Paint()..color = Color(dark ? 0x80000000 : 0x4D000000),
      )
      ..drawRect(
        Rect.fromLTWH(0, 0, w, h),
        Paint()..color = Color(dark ? 0x0DFFFFFF : 0x1AFFFFFF),
      );
  }

  /// Native `Matrix`: rotate around the center of side x side → center on the
  /// canvas; the 2nd copy is then translated by (-.95w, -.7h), the 3rd by
  /// (-.5w, .7h) and rotated once more around the canvas center.
  Matrix4 _layerMatrix(
    int index,
    double angle,
    double w,
    double h,
    double side,
  ) {
    Matrix4 about(double cx, double cy) =>
        Matrix4.translationValues(cx, cy, 0) *
        Matrix4.rotationZ(angle) *
        Matrix4.translationValues(-cx, -cy, 0);

    var m = about(side / 2, side / 2);
    final swell = _look.swell;
    if (index > 0 && swell > 0) {
      m =
          Matrix4.translationValues(side / 2, side / 2, 0) *
          Matrix4.diagonal3Values(1 + swell, 1 + swell, 1) *
          Matrix4.translationValues(-side / 2, -side / 2, 0) *
          m;
    }
    m = Matrix4.translationValues((w - side) / 2, (h - side) / 2, 0) * m;
    if (index == 1) {
      m = Matrix4.translationValues(-0.95 * w, -0.7 * h, 0) * m;
    }
    if (index == 2) {
      m = Matrix4.translationValues(-0.5 * w, 0.7 * h, 0) * m;
      m = about(w / 2, h / 2) * m;
    }
    return m;
  }

  /// The 4x5 matrix of Android `ColorMatrix.setSaturation`.
  static List<double> _saturationMatrix(double s) {
    final inv = 1 - s;
    final r = _luma[0] * inv, g = _luma[1] * inv, b = _luma[2] * inv;
    return [
      r + s, g, b, 0, 0, //
      r, g + s, b, 0, 0,
      r, g, b + s, 0, 0,
      0, 0, 0, 1, 0,
    ];
  }

  @override
  bool shouldRepaint(LiquidArtworkPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.previous != previous ||
      oldDelegate.previousPhase != previousPhase ||
      oldDelegate.dark != dark ||
      oldDelegate.phase != phase ||
      oldDelegate.fade != fade ||
      oldDelegate.rhythm != rhythm ||
      oldDelegate.palette != palette;
}

class _BakedArtwork {
  final ui.Image source;
  final int smallSide;
  final int pad;
  final ui.Image clamped;
  final ui.Image feathered;

  const _BakedArtwork({
    required this.source,
    required this.smallSide,
    required this.pad,
    required this.clamped,
    required this.feathered,
  });

  factory _BakedArtwork.rasterize({
    required ui.Image image,
    required int smallSide,
    required double blurSigma,
    required List<double> saturationMatrix,
  }) {
    final srcBounds = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final imagePaint = Paint()
      ..filterQuality = FilterQuality.medium
      ..colorFilter = ColorFilter.matrix(saturationMatrix);

    // Bottom layer (1st cover copy): fills the whole offscreen area, with
    // clamped edges to stay opaque.
    final clampedRecorder = ui.PictureRecorder();
    final clampedCanvas = Canvas(clampedRecorder);
    final clampedRect = Rect.fromLTWH(
      0,
      0,
      smallSide.toDouble(),
      smallSide.toDouble(),
    );
    clampedCanvas.saveLayer(
      clampedRect,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: blurSigma,
          tileMode: TileMode.clamp,
        ),
    );
    clampedCanvas.drawImageRect(image, srcBounds, clampedRect, imagePaint);
    clampedCanvas.restore();
    final clampedPic = clampedRecorder.endRecording();
    final clamped = clampedPic.toImageSync(smallSide, smallSide);
    clampedPic.dispose();

    // Overlays (2nd and 3rd offset copies): leave a 3σ transparent margin
    // around them, so the edges feather naturally like a Gaussian when rotated
    // and stacked.
    final pad = (blurSigma * 3).ceil();
    final paddedSide = smallSide + pad * 2;
    final featheredRecorder = ui.PictureRecorder();
    final featheredCanvas = Canvas(featheredRecorder);
    final outerRect = Rect.fromLTWH(
      0,
      0,
      paddedSide.toDouble(),
      paddedSide.toDouble(),
    );
    final innerRect = Rect.fromLTWH(
      pad.toDouble(),
      pad.toDouble(),
      smallSide.toDouble(),
      smallSide.toDouble(),
    );
    featheredCanvas.saveLayer(
      outerRect,
      Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: blurSigma,
          tileMode: TileMode.decal,
        ),
    );
    featheredCanvas.drawImageRect(image, srcBounds, innerRect, imagePaint);
    featheredCanvas.restore();
    final featheredPic = featheredRecorder.endRecording();
    final feathered = featheredPic.toImageSync(paddedSide, paddedSide);
    featheredPic.dispose();

    return _BakedArtwork(
      source: image,
      smallSide: smallSide,
      pad: pad,
      clamped: clamped,
      feathered: feathered,
    );
  }

  void dispose() {
    clamped.dispose();
    feathered.dispose();
  }
}
