// Verify 里另外以 `flutter test --enable-impeller` 跑一遍：Android 走 Impeller，桌面的 Skia 不会出这类问题。
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

Future<ui.Image> _solid(Color color, int w, int h) {
  final rec = ui.PictureRecorder();
  Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = color);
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
      // 采样器错位时卡片中间是透明的，两侧边缘是暗黄色（折射纹理被当成 SDF 读）
      for (final (x, y) in [(200, 120), (12, 120), (388, 120), (200, 12)]) {
        final [red, green, blue, alpha] = await _pixel(glass, x, y);
        expect(alpha, 255, reason: '($x, $y) 应不透明');
        expect(blue, greaterThan(red + 40), reason: '($x, $y) 应保持背景的蓝色：$red/$green/$blue');
        expect(blue, greaterThan(green), reason: '($x, $y) 应保持背景的蓝色：$red/$green/$blue');
      }
    });
  });

  // 降分辨率截图和融合 shader 只改开销，画出来的玻璃应与原来的全分辨率折射链几乎一样。
  testWidgets('半分辨率折射链、融合 shader 与全分辨率折射链画出的玻璃几乎一样', (tester) async {
    await tester.runAsync(() async {
      final r = await HyperGlassRenderer.load();
      for (final g in [const GlassFilter(), GlassTokens.commonLargeRegular, GlassTokens.tintPurple]) {
        final full = await _bytes(_chain(r, await _scene(1), g, 1));
        final half = await _bytes(_chain(r, await _scene(0.5), g, 0.5));
        expect(_meanDiff(full, half), lessThan(3), reason: '${g.hashCode} 半分辨率');
        if (r.canFuse(g)) {
          final fused = r.drawFusedGlass(g, await _scene(1), const Offset(120, 180), 960, 480, 84)!;
          expect(_meanDiff(full, await _bytes(fused)), lessThan(1.5), reason: '融合 shader');
        }
      }
    });
  });
}

/// 有渐变光斑和文字的背景，按 [s] 倍的物理分辨率（1200x900 物理像素）画出。
Future<ui.Image> _scene(double s) {
  final rec = ui.PictureRecorder();
  final canvas = Canvas(rec)..scale(s * 3);
  const size = Size(400, 300);
  canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF203040));
  for (var i = 0; i < 6; i++) {
    final c = Offset(size.width * (0.1 + 0.16 * i), size.height * (0.3 + 0.1 * (i % 3)));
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
    text: const TextSpan(text: 'Lyrics 歌词', style: TextStyle(fontSize: 30, color: Colors.white)),
    textDirection: TextDirection.ltr,
  )..layout();
  tp.paint(canvas, const Offset(60, 120));
  return rec.endRecording().toImage((1200 * s).round(), (900 * s).round());
}

/// 折射链按 [s] 倍分辨率跑（模糊半径同比缩小），玻璃仍画成 960x480 物理像素。
ui.Image _chain(HyperGlassRenderer r, ui.Image backdrop, GlassFilter g, double s) {
  final k = g.blurScaled(1);
  final tex = r.refractTexture(backdrop, k.copyWith(baseBlur: k.baseBlur * s, refractBlur: k.refractBlur * s));
  return r.drawGlass(g, tex, const Offset(120, 180), 960, 480, 84, backdropScale: s);
}

Future<Uint8List> _bytes(ui.Image image) async => (await image.toByteData())!.buffer.asUint8List();

/// 不透明像素 RGB 的平均差（0–255）。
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
