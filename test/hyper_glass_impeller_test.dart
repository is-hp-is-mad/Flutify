// Verify also runs this with `flutter test --enable-impeller`: Android uses
// Impeller, and desktop Skia does not have this kind of problem.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

Future<ui.Image> _solid(Color color, int w, int h) {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(
    Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
    Paint()..color = color,
  );
  return rec.endRecording().toImage(w, h);
}

Future<List<int>> _pixel(ui.Image image, int x, int y) async {
  final bytes = (await image.toByteData())!;
  final o = (y * image.width + x) * 4;
  return [for (var i = 0; i < 4; i++) bytes.getUint8(o + i)];
}

void main() {
  testWidgets('柔光玻璃在蓝色背景上画出不透明的蓝色卡片（采样器没有错位）', (tester) async {
    await tester.runAsync(() async {
      final r = await HyperGlassRenderer.load();
      final src = await _solid(const Color(0xFF2060E0), 600, 400);
      final g = GlassTokens.commonLargeRegular;
      final tex = r.refractTexture(src, g.blurScaled(1));
      final glass = r.drawGlass(g, tex, const Offset(100, 80), 400, 240, 60);
      // With misaligned samplers the middle of the card is transparent and both
      // edges are dark yellow (the refraction texture is read as an SDF)
      for (final (x, y) in [(200, 120), (12, 120), (388, 120), (200, 12)]) {
        final [red, green, blue, alpha] = await _pixel(glass, x, y);
        expect(alpha, 255, reason: '($x, $y) 应不透明');
        expect(
          blue,
          greaterThan(red + 40),
          reason: '($x, $y) 应保持背景的蓝色：$red/$green/$blue',
        );
        expect(
          blue,
          greaterThan(green),
          reason: '($x, $y) 应保持背景的蓝色：$red/$green/$blue',
        );
      }
    });
  });

  // The downscaled capture and fused shader only change cost; the glass drawn
  // should look almost the same as the original full-resolution refraction
  // chain.
  testWidgets('半分辨率折射链、融合 shader 与全分辨率折射链画出的玻璃几乎一样', (tester) async {
    await tester.runAsync(() async {
      final r = await HyperGlassRenderer.load();
      for (final g in [
        const GlassFilter(),
        GlassTokens.commonLargeRegular,
        GlassTokens.tintPurple,
      ]) {
        final full = await _bytes(_chain(r, await _scene(1), g, 1));
        final half = await _bytes(_chain(r, await _scene(0.5), g, 0.5));
        expect(
          _meanDiff(full, half),
          lessThan(3),
          reason: '${g.hashCode} 半分辨率',
        );
        if (r.canFuse(g)) {
          final fused = r.drawFusedGlass(
            g,
            await _scene(1),
            const Offset(120, 180),
            960,
            480,
            84,
          )!;
          expect(
            _meanDiff(full, await _bytes(fused)),
            lessThan(1.5),
            reason: '融合 shader',
          );
        }
      }
    });
  });

  testWidgets(
    '描边缓存：尺寸动画不进缓存，静止的第二次画就命中，按像素总量淘汰，内存吃紧时清空',
    skip: !ui.ImageFilter.isShaderFilterSupported,
    (tester) async {
      final r = (await tester.runAsync(HyperGlassRenderer.shared))!;
      r.clearCaches();
      void paint(double w, double h) {
        final rec = ui.PictureRecorder();
        r.paintBloom(Canvas(rec), Size(w, h), const BloomStroke(), 20, 3);
        rec.endRecording().dispose();
      }

      // Menu expanding, card scaling: a new size every frame, none enter the
      // cache, and only a few candidates are kept
      for (var i = 0; i < 40; i++) {
        paint(200.0 + i * 3, 100.0 + i * 2);
      }
      expect(r.debugBloomCacheLength, 0);
      expect(r.debugBloomTrialLength, lessThanOrEqualTo(3));

      // A static surface: drawn into the candidates the first time, hit from the
      // second time on, drawn only once
      final p0 = HyperGlassRenderer.debugPassCount;
      for (var i = 0; i < 4; i++) {
        paint(240, 120);
      }
      expect(HyperGlassRenderer.debugPassCount - p0, 1);
      expect(r.debugBloomCacheLength, 1);

      // Large ones (dialogs, menus) are evicted by total pixel count: 1200x900
      // pixels each, so 12 are no longer all kept
      for (var i = 0; i < 10; i++) {
        paint(400.0 + i, 300);
        paint(400.0 + i, 300);
      }
      expect(r.debugBloomPixels, lessThanOrEqualTo(6 << 20));
      expect(r.debugBloomCacheLength, lessThan(12));

      tester.binding.handleMemoryPressure();
      expect(r.debugBloomCacheLength, 0);
      expect(r.debugBloomTrialLength, 0);
      expect(r.debugBloomPixels, 0);
      await tester.pump();
      await tester.pump();
    },
  );
}

/// A background with gradient blobs and text, drawn at [s] times the
/// physical resolution (1200x900 physical pixels).
Future<ui.Image> _scene(double s) {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)..scale(s * 3);
  const size = Size(400, 300);
  canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF203040));
  for (var i = 0; i < 6; i++) {
    final c = Offset(
      size.width * (0.1 + 0.16 * i),
      size.height * (0.3 + 0.1 * (i % 3)),
    );
    final color = HSVColor.fromAHSV(1, 60.0 * i, 0.8, 1).toColor();
    canvas.drawCircle(
      c,
      60,
      Paint()
        ..shader = RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ).createShader(Rect.fromCircle(center: c, radius: 60)),
    );
  }
  final tp = TextPainter(
    text: const TextSpan(
      text: 'Lyrics 歌词',
      style: TextStyle(fontSize: 30, color: Colors.white),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, const Offset(60, 120));
  return rec.endRecording().toImage((1200 * s).round(), (900 * s).round());
}

/// Runs the refraction chain at [s] times the resolution (blur radius scaled
/// down to match); the glass is still drawn at 960x480 physical pixels.
ui.Image _chain(
  HyperGlassRenderer r,
  ui.Image backdrop,
  GlassFilter g,
  double s,
) {
  final k = g.blurScaled(1);
  final tex = r.refractTexture(
    backdrop,
    k.copyWith(baseBlur: k.baseBlur * s, refractBlur: k.refractBlur * s),
  );
  return r.drawGlass(
    g,
    tex,
    const Offset(120, 180),
    960,
    480,
    84,
    backdropScale: s,
  );
}

Future<Uint8List> _bytes(ui.Image image) async =>
    (await image.toByteData())!.buffer.asUint8List();

/// Mean RGB difference of opaque pixels (0–255).
double _meanDiff(Uint8List a, Uint8List b) {
  var sum = 0, n = 0;
  for (var i = 0; i < a.length; i += 4) {
    if (a[i + 3] < 250) continue;
    for (var k = 0; k < 3; k++) {
      sum += (a[i + k] - b[i + k]).abs();
      n++;
    }
  }
  return sum / n;
}
