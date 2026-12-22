import 'dart:ui' as ui;

import 'package:flutify_app/services/audio/audio_rhythm.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_painter.dart';
import 'package:flutify_app/ui/widgets/rhythm_palette.dart';
import 'package:flutter/animation.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late ui.Image image;

  setUpAll(() async {
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawRect(
      const ui.Rect.fromLTWH(0, 0, 128, 128),
      ui.Paint()..color = const ui.Color(0xFFE0457B),
    );
    image = await recorder.endRecording().toImage(128, 128);
  });

  /// Draws into an image with the painter and returns the number of opaque
  /// pixels.
  Future<int> paintedPixels(Size size, {double fade = 1, ui.Image? art}) async {
    final painter = LiquidArtworkPainter(
      phase: ValueNotifier(0.25),
      fade: AlwaysStoppedAnimation(fade),
      image: art,
    );
    final recorder = ui.PictureRecorder();
    painter.paint(ui.Canvas(recorder), size);
    final result = await recorder.endRecording().toImage(
      size.width.toInt(),
      size.height.toInt(),
    );
    final bytes = (await result.toByteData())!;
    var opaque = 0;
    for (var i = 3; i < bytes.lengthInBytes; i += 4) {
      if (bytes.getUint8(i) > 0) opaque++;
    }
    return opaque;
  }

  test('paints blurred artwork across wide and tall layouts', () async {
    for (final size in const [Size(1600, 900), Size(390, 844)]) {
      expect(
        await paintedPixels(size, art: image),
        greaterThan(0),
        reason: '$size',
      );
    }
  });

  test(
    'paints nothing before the artwork loads or while fully faded out',
    () async {
      const size = Size(400, 300);
      expect(await paintedPixels(size), 0);
      expect(await paintedPixels(size, art: image, fade: 0), 0);
    },
  );

  /// Renders and takes the center pixel (r, g, b, a).
  Future<List<int>> centerPixel(
    Size size, {
    ui.Image? art,
    ui.Image? previous,
    double fade = 1,
    bool dark = true,
    double phase = 0,
  }) async {
    final painter = LiquidArtworkPainter(
      phase: ValueNotifier(phase),
      fade: AlwaysStoppedAnimation(fade),
      image: art,
      previous: previous,
      dark: dark,
    );
    final recorder = ui.PictureRecorder();
    painter.paint(ui.Canvas(recorder), size);
    final result = await recorder.endRecording().toImage(
      size.width.toInt(),
      size.height.toInt(),
    );
    final bytes = (await result.toByteData())!;
    final i = ((size.height ~/ 2) * size.width.toInt() + size.width ~/ 2) * 4;
    return [for (var k = 0; k < 4; k++) bytes.getUint8(i + k)];
  }

  void expectNear(
    List<int> actual,
    List<double> expected, {
    double tolerance = 4,
  }) {
    for (var k = 0; k < 3; k++) {
      expect(
        actual[k].toDouble(),
        closeTo(expected[k], tolerance),
        reason: 'channel $k of $actual',
      );
    }
  }

  // A solid cover (224, 69, 123) computed by hand through the same pipeline as
  // native Android:
  // saturation 2.5 (luminance 0.213/0.715/0.072) → (255, 13.6, 148.7),
  // dark: 50% black + 5% white → x * 0.5 * 0.95 + 12.75; light: 30% black +
  // 10% white → x * 0.7 * 0.9 + 25.5.
  test(
    'matches the native recipe numerically for dark and light themes',
    () async {
      const size = Size(390, 844);
      expectNear(await centerPixel(size, art: image), [133.9, 19.2, 83.4]);
      expectNear(await centerPixel(size, art: image, dark: false), [
        186.2,
        34.1,
        119.2,
      ]);
    },
  );

  test(
    'keeps the previous artwork underneath while the new one has not faded in',
    () async {
      const size = Size(390, 844);
      final onlyPrevious = await centerPixel(
        size,
        art: image,
        previous: image,
        fade: 0,
      );
      expectNear(onlyPrevious, [133.9, 19.2, 83.4]);
      expect(onlyPrevious[3], 255);
    },
  );

  test(
    'is a uniform blur: rotation phase does not change a solid cover',
    () async {
      const size = Size(390, 844);
      final a = await centerPixel(size, art: image, phase: 0);
      final b = await centerPixel(size, art: image, phase: 37.5);
      expectNear(b, [
        a[0].toDouble(),
        a[1].toDouble(),
        a[2].toDouble(),
      ], tolerance: 2);
    },
  );

  test(
    'reuses cached blurred artwork across animation frames without re-rasterizing',
    () {
      const size = Size(390, 844);
      // Warm up once first so the cache is ready
      final warmup = ui.PictureRecorder();
      LiquidArtworkPainter(
        phase: ValueNotifier(0),
        fade: const AlwaysStoppedAnimation(1),
        image: image,
      ).paint(ui.Canvas(warmup), size);
      warmup.endRecording().dispose();

      final before = LiquidArtworkPainter.debugRasterizeCount;
      for (var frame = 1; frame <= 60; frame++) {
        final recorder = ui.PictureRecorder();
        LiquidArtworkPainter(
          phase: ValueNotifier(frame * 0.033),
          fade: AlwaysStoppedAnimation(frame / 60),
          image: image,
          dark: frame.isEven,
        ).paint(ui.Canvas(recorder), size);
        recorder.endRecording().dispose();
      }
      expect(
        LiquidArtworkPainter.debugRasterizeCount,
        before,
        reason: '同一封面与尺寸在动画推进期间不应重复执行离屏模糊与 toImageSync',
      );
    },
  );

  group('rhythm', () {
    const size = Size(390, 844);

    /// Renders with [look] and returns (r + g + b) at fractions of the size.
    Future<double Function(double x, double y)> render(
      RhythmLook? look, {
      double fade = 1,
    }) async {
      final recorder = ui.PictureRecorder();
      LiquidArtworkPainter(
        phase: ValueNotifier(0),
        fade: AlwaysStoppedAnimation(fade),
        image: image,
        rhythm: look == null ? null : ValueNotifier(look),
        palette: ValueNotifier(RhythmPalette.neutral),
      ).paint(ui.Canvas(recorder), size);
      final result = await recorder.endRecording().toImage(390, 844);
      final bytes = (await result.toByteData())!;
      return (x, y) {
        final i =
            ((y * (size.height - 1)).round() * 390 +
                (x * (size.width - 1)).round()) *
            4;
        return (bytes.getUint8(i) +
                bytes.getUint8(i + 1) +
                bytes.getUint8(i + 2))
            .toDouble();
      };
    }

    test('without a beat it looks like the plain flow', () async {
      final plain = await render(null);
      const idle = RhythmLook(zoom: 0, swell: 0, lift: 0, lights: [0, 0, 0]);
      final mesh = await render(idle);
      for (final x in const [0.0, 0.3, 0.7, 1.0]) {
        for (final y in const [0.0, 0.25, 0.6, 1.0]) {
          expect(mesh(x, y), closeTo(plain(x, y), 5), reason: '$x, $y');
        }
      }
    });

    test('a beat lights up its own place and leaves the rest alone', () async {
      final plain = await render(null);
      final lit = await render(
        const RhythmLook(zoom: 0, swell: 0, lift: 0, lights: [1, 0, 0]),
      );
      final place = LiquidArtworkPainter.lightPlaces[0];
      expect(
        lit(place.dx, place.dy + 0.07),
        greaterThan(plain(place.dx, place.dy + 0.07) * 1.35),
      );
      expect(lit(0.9, 0.95), closeTo(plain(0.9, 0.95), 6));
    });

    test('the lights fade in with the first cover', () async {
      const look = RhythmLook(zoom: 0, swell: 0, lift: 0, lights: [1, 1, 1]);
      final hidden = await render(look, fade: 0);
      expect(hidden(0.3, 0.3), 0);
    });
  });
}
