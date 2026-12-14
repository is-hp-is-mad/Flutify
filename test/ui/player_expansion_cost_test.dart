// Soft glass offscreen passes when tapping the bottom capsule to expand the
// player screen on Android. Verify runs this with
// `flutter test --enable-impeller`.
import 'dart:ui' as ui;

import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/android_player_scene.dart';
import 'package:flutify_app/ui/screens/player/player_expansion.dart';
import 'package:flutify_app/ui/widgets/liquid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

Widget glass(double w, double h) => LiquidGlass(
  borderRadius: BorderRadius.circular(h / 2),
  child: SizedBox(width: w, height: h),
);

/// Skia draws glass straight onto the canvas, so there are no offscreen
/// passes to count.
final _skia = !ui.ImageFilter.isShaderFilterSupported;

void main() {
  testWidgets(
    '点胶囊展开播放页：玻璃不再每帧各画一次',
    skip: _skia,
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      tester.view.physicalSize = const Size(1260, 2736);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.runAsync(HyperGlassRenderer.shared);
      final ctrl = AnimationController(vsync: const TestVSync());
      Widget reveal(
        Widget child, [
        double start = 0.14,
        double Function(double)? progress,
      ]) => PlayerExpansionReveal(
        animation: ctrl,
        start: start,
        progress: progress,
        child: child,
      );
      const pill = Rect.fromLTWH(16, 820, 388, 64);
      await tester.pumpWidget(
        MaterialApp(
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
          home: Material(
            child: PlayerExpansionTransition(
              animation: ctrl,
              origin: PlayerExpansionOrigin(
                bounds: pill,
                color: Colors.red,
                borderRadius: BorderRadius.circular(32),
                compactChild: const SizedBox(),
              ),
              child: AndroidPlayerScene(
                lyricsMode: false,
                queueMode: false,
                background: reveal(
                  const ColoredBox(color: Color(0xFF3040A0)),
                  0,
                  PlayerExpansionMotion.backdrop,
                ),
                lyricsBackground: const SizedBox.expand(),
                topBar: reveal(
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [glass(40, 40)],
                  ),
                  0.04,
                ),
                title: reveal(
                  Row(
                    children: [
                      glass(120, 36),
                      const Flexible(child: Text('Title')),
                    ],
                  ),
                ),
                controls: reveal(
                  SizedBox(
                    height: 100,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [glass(56, 56), glass(72, 72), glass(56, 56)],
                    ),
                  ),
                ),
                footer: reveal(
                  SizedBox(height: 48, child: Row(children: [glass(48, 48)])),
                ),
                artworkBuilder: (context, size, progress) =>
                    const ColoredBox(color: Colors.blue),
                lyrics: const SizedBox(),
                translation: glass(44, 44),
                queue: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));
      final sim = PlayerExpansionMotion.simulation(from: 0, to: 1);
      final p0 = HyperGlassRenderer.debugPassCount,
          c0 = HyperGlassRenderer.debugCaptureCount;
      for (var i = 0; i < 80; i++) {
        ctrl.value = sim.x(i * 0.008);
        await tester.pump(const Duration(milliseconds: 8));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 2)),
        );
      }
      final passes = HyperGlassRenderer.debugPassCount - p0;
      debugPrint(
        '[cost] 120Hz 点胶囊展开播放页 80 帧：$passes 次玻璃离屏渲染，截图 ${HyperGlassRenderer.debugCaptureCount - c0} 次',
      );
      // Previously the second half of the expansion drew each of the 6 glass panes
      // once per frame, 360 times in total; now it redraws at the capture cadence
      expect(passes, lessThan(150));
      await tester.pumpWidget(const SizedBox());
      ctrl.dispose();
    },
  );
}
