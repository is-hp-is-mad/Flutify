// Verify 里另外以 `flutter test --enable-impeller` 跑一遍：Android 走 Impeller，桌面的 Skia 不会出这类问题。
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
}
