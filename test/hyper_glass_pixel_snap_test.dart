// Verify runs this with `flutter test --enable-impeller`: glass is aligned
// to physical pixels when drawn back to the screen.
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/widgets/liquid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

final _skia = !ui.ImageFilter.isShaderFilterSupported;

/// A 40dp round glass button on a solid background with its top-left corner
/// at [x] (logical pixels), on a 3x screen. Returns 132x132 pixels with the
/// origin at the physical pixel holding the button's top-left corner.
Future<Uint8List> _chip(WidgetTester tester, double x) async {
  const dpr = 3.0;
  tester.view.physicalSize = const Size(900, 900);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
  await tester.runAsync(HyperGlassRenderer.shared);
  await tester.pumpWidget(
    MaterialApp(
      key: ValueKey(x),
      theme: ThemeData(
        brightness: Brightness.dark,
        extensions: const [
          FlutifyTokens(
            accent: Color(0xff277af7),
            onAccent: Colors.white,
            glassSigma: 20,
            glassTint: 0.1,
            glassOpacity: 0.5,
            cornerScale: 1.0,
            squareCorners: false,
            hyperMaterial: true,
          ),
        ],
      ),
      home: HyperGlassScene(
        captureScale: 0.25,
        background: const ColoredBox(color: Color(0xFF4A3E48)),
        child: Stack(
          children: [
            Positioned(
              left: x,
              top: 100,
              child: LiquidGlass(
                borderRadius: BorderRadius.circular(20),
                child: const SizedBox(width: 40, height: 40),
              ),
            ),
          ],
        ),
      ),
    ),
  );
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  // ignore: invalid_use_of_protected_member
  final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final left = (x * dpr).roundToDouble() - 6;
  final bytes = await tester.runAsync(() async {
    final img = await layer.toImage(Rect.fromLTWH(left, 294, 132, 132));
    return (await img.toByteData())!.buffer.asUint8List();
  });
  return bytes!;
}

void main() {
  testWidgets(
    '玻璃钮落在半个像素上时整体挪到像素格上画，边缘的一像素亮环不被拆成两半',
    skip: _skia,
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      final whole = await _chip(tester, 100);
      // 100.5 * 3 = 301.5: without alignment each texel sits between two screen
      // pixels, and bilinear filtering splits the bright ring into two
      // half-bright lines
      final half = await _chip(tester, 100.5);
      var worst = 0;
      for (var i = 0; i < whole.length; i++) {
        final d = (whole[i] - half[i]).abs();
        if (d > worst) worst = d;
      }
      expect(worst, lessThan(6), reason: '挪到像素格上后应与整像素位置画出的一样');
    },
  );

  testWidgets('Skia：玻璃本体和描边一起挪到像素格上，描边不再和玻璃差半个像素', skip: !_skia, (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: HyperGlassScene(
          background: const ColoredBox(color: Color(0xFF4A3E48)),
          child: Stack(
            children: [
              // 100.5 * 3 = 301.5, 100.4 * 3 = 301.2: landing on half pixels
              const Positioned(
                left: 100.5,
                top: 100.4,
                child: HyperGlass(
                  borderRadius: 20,
                  bloom: BloomStroke(),
                  child: SizedBox(width: 40, height: 40),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final surface = tester.renderObject(
      find.descendant(
        of: find.byType(HyperGlass),
        matching: find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_GlassSurface',
        ),
      ),
    );
    final moves = <Offset>[];
    // The glass decides by frame time whether to reuse the previous image, so
    // recording must fit within one frame
    tester.binding.addPostFrameCallback((_) {
      expect(
        surface,
        paints..everything((method, args) {
          if (method == #translate) {
            moves.add(Offset(args[0] as double, args[1] as double));
          }
          return true;
        }),
      );
    });
    tester.binding.scheduleFrame();
    await tester.pump();
    // The first translation is the glass body, the second is the outline
    expect(moves, hasLength(2));
    expect(moves[0].dx, moreOrLessEquals(moves[1].dx));
    expect(moves[0].dy, moreOrLessEquals(moves[1].dy));
    expect(moves[0].dx, isNot(0), reason: '确实挪到了像素格上');
  });
}
