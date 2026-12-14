// Cost of two frame drops on the Android player screen: tapping "⋯" to open
// the menu, and going back from lyrics to the cover. Measured in offscreen
// layers queued to the GPU per frame.
// Verify also runs this with `flutter test --enable-impeller` to count soft
// glass offscreen passes.
import 'dart:ui' as ui;

import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/android_player_scene.dart';
import 'package:flutify_app/ui/widgets/liquid_glass.dart';
import 'package:flutify_app/ui/widgets/menu/apple_more_menu_route.dart';
import 'package:flutify_app/ui/widgets/menu/mobile_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

class Cost {
  final per = <int>[];
  int glass = 0,
      opacity = 0,
      imageFilter = 0,
      backdrop = 0,
      frames = 0,
      pictures = 0;
  @override
  String toString() =>
      'frames=$frames glassPasses=$glass per=$per opacityLayers=$opacity imageFilter=$imageFilter backdrop=$backdrop pictures=$pictures';
}

void _walk(Layer? l, Cost c) {
  if (l == null) return;
  if (l is OpacityLayer && (l.alpha ?? 255) != 255 && (l.alpha ?? 0) != 0) {
    c.opacity++;
  }
  if (l is ImageFilterLayer) c.imageFilter++;
  if (l is BackdropFilterLayer) c.backdrop++;
  if (l is PictureLayer) c.pictures++;
  if (l is ContainerLayer) {
    var child = l.firstChild;
    while (child != null) {
      _walk(child, c);
      child = child.nextSibling;
    }
  }
}

Future<Cost> measure(
  WidgetTester tester,
  int frames, {
  Duration frame = const Duration(milliseconds: 16),
}) async {
  final c = Cost();
  for (var i = 0; i < frames; i++) {
    final before = HyperGlassRenderer.debugPassCount;
    await tester.pump(frame);
    c.glass += HyperGlassRenderer.debugPassCount - before;
    c.per.add(HyperGlassRenderer.debugPassCount - before);
    // ignore: invalid_use_of_protected_member
    _walk(tester.binding.renderViews.first.debugLayer, c);
    c.frames++;
  }
  return c;
}

Widget glass(double w, double h) => LiquidGlass(
  borderRadius: BorderRadius.circular(h / 2),
  child: SizedBox(width: w, height: h),
);

int artBuilds = 0;

/// Skia draws glass straight onto the canvas, so there are no offscreen
/// passes to count.
final _skia = !ui.ImageFilter.isShaderFilterSupported;
void main() {
  late ValueNotifier<bool> lyrics;
  Future<void> pumpScene(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1260, 2736);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(HyperGlassRenderer.shared);
    lyrics = ValueNotifier(false);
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
          child: ValueListenableBuilder<bool>(
            valueListenable: lyrics,
            builder: (context, l, _) => AndroidPlayerScene(
              lyricsMode: l,
              queueMode: false,
              background: const ColoredBox(color: Color(0xFF3040A0)),
              lyricsBackground: const SizedBox.expand(),
              topBar: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AppleMoreMenuSource(
                    child: Builder(
                      builder: (b) => IconButton(
                        key: const ValueKey('more'),
                        icon: const Icon(Icons.more_vert),
                        onPressed: () => AppleMoreMenu.show<String>(b, [
                          for (var i = 0; i < 8; i++)
                            MobileMenu.item('i$i', Icons.add, 'Item $i'),
                        ]),
                      ),
                    ),
                  ),
                ],
              ),
              title: Row(
                children: [
                  glass(120, 36),
                  const Flexible(child: Text('Title')),
                ],
              ),
              controls: SizedBox(
                height: 100,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [glass(56, 56), glass(72, 72), glass(56, 56)],
                ),
              ),
              footer: SizedBox(
                height: 48,
                child: Row(children: [glass(48, 48)]),
              ),
              artworkBuilder: (context, size, progress) {
                artBuilds++;
                return const ColoredBox(color: Colors.blue);
              },
              lyrics: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  maxHeight: double.infinity,
                  child: Column(
                    children: [
                      for (var i = 0; i < 15; i++)
                        RepaintBoundary(
                          child: Text(
                            'Lyric line $i ' * 3,
                            style: const TextStyle(fontSize: 26),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              translation: glass(44, 44),
              queue: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets(
    '点「⋯」：播放页不跟着重建，菜单内容不逐帧模糊',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      await pumpScene(tester);
      await tester.tap(find.byKey(const ValueKey('more')));
      final b0 = artBuilds;
      final c = await measure(tester, 30);
      debugPrint('[cost] 菜单展开 30 帧：$c，播放页重建 ${artBuilds - b0} 次');
      expect(
        find.byKey(const ValueKey('apple-more-menu-shell')),
        findsOneWidget,
      );
      expect(artBuilds - b0, 0, reason: '只有玻璃场景读「上面是否盖着弹出层」，整页不重建');
      expect(c.imageFilter, 0, reason: '手机上菜单内容只淡入缩放，不再每帧做离屏模糊');
      expect(c.backdrop, greaterThan(0), reason: '外壳的背景模糊保留');
      Navigator.of(
        tester.element(find.byKey(const ValueKey('more'))),
        rootNavigator: true,
      ).pop();
      final b1 = artBuilds;
      await measure(tester, 30);
      expect(artBuilds - b1, 0);
      lyrics.dispose();
    },
  );

  testWidgets(
    '歌词页返回：移动中的玻璃不再每帧各画一次',
    skip: _skia,
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      await pumpScene(tester);
      lyrics.value = true;
      await tester.pump();
      await tester.pump(const Duration(seconds: 2));
      lyrics.value = false;
      // 120Hz: 8ms per frame; measure the whole back transition
      final c = await measure(
        tester,
        80,
        frame: const Duration(milliseconds: 8),
      );
      debugPrint('[cost] 120Hz 歌词页返回 80 帧：$c');
      // Previously 7~9 per frame (once for each of 6 glass panes, plus once more
      // for each scaling outline), around 600 in total
      expect(c.glass, lessThan(200));
      await tester.pump(const Duration(seconds: 3));
      lyrics.dispose();
    },
  );

  testWidgets(
    '控制卡片到位后从平面材质淡成完整柔光表面，收回时先淡回平面材质，不再一下子跳变',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      await pumpScene(tester);
      final glass = find.byKey(const ValueKey('lyrics-control-card-glass'));
      final flat = find.byKey(const ValueKey('lyrics-control-card-flat'));
      double glassOpacity() => tester.widget<Opacity>(glass).opacity;
      double flatOpacity() =>
          // ignore: avoid_dynamic_calls
          (tester
                          .widget<CustomPaint>(
                            find.descendant(
                              of: flat,
                              matching: find.byType(CustomPaint),
                            ),
                          )
                          .painter
                      as dynamic)
                  .opacity
              as double;

      lyrics.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(glass, findsNothing, reason: '收放途中只画平面材质，不开离屏层');
      expect(flat, findsOneWidget);
      // The frame where it lands: the full surface has just been laid underneath
      // and the flat material is still almost full, so no jump is visible
      var settled = false;
      for (var i = 0; i < 40 && !settled; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        if (glass.evaluate().isNotEmpty) {
          settled = true;
          expect(flatOpacity(), greaterThan(0.85));
          expect(
            glassOpacity() + flatOpacity(),
            moreOrLessEquals(1, epsilon: 1e-6),
          );
        }
      }
      expect(settled, isTrue);
      await tester.pump(const Duration(milliseconds: 300));
      expect(flat, findsNothing);
      expect(glassOpacity(), 1);

      lyrics.value = false;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(glass, findsOneWidget, reason: '开始收回时完整表面不是一下子消失');
      await tester.pump(const Duration(milliseconds: 48));
      expect(glass, findsOneWidget);
      expect(flat, findsOneWidget);
      expect(glassOpacity(), inExclusiveRange(0, 1));
      await tester.pump(const Duration(milliseconds: 200));
      expect(glass, findsNothing);
      expect(flat, findsOneWidget);
      await tester.pump(const Duration(seconds: 2));
      lyrics.dispose();
    },
  );
}
