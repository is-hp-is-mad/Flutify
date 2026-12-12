// 歌词 / 队列控制卡片「长按钉住、点一下取消」的开销。
// Verify 里另以 `flutter test --enable-impeller` 跑，量柔光玻璃的离屏渲染次数。
import 'dart:ui' as ui;

import 'package:flutify_app/core/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/android_player_scene.dart';
import 'package:flutify_app/ui/widgets/liquid_glass.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

class _Cost {
  int glass = 0,
      glassFrames = 0,
      captures = 0,
      frames = 0,
      sceneBuilds = 0,
      cardPaints = 0,
      blurLayers = 0;
  @override
  String toString() =>
      'frames=$frames glassPasses=$glass glassFrames=$glassFrames captures=$captures sceneBuilds=$sceneBuilds cardPaints=$cardPaints blurLayers=$blurLayers';
}

void _walk(Layer? l, _Cost c) {
  if (l == null) return;
  if (l is ImageFilterLayer) c.blurLayers++;
  if (l is ContainerLayer) {
    var child = l.firstChild;
    while (child != null) {
      _walk(child, c);
      child = child.nextSibling;
    }
  }
}

int _sceneBuilds = 0;
int _cardPaints = 0;

/// 记一次卡片底色被重画（卡片所在的图层被重新录制）。
class _CountingPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) => _cardPaints++;
  @override
  bool shouldRepaint(_CountingPainter oldDelegate) => false;
}

/// 每帧都在动的歌词行（逐字歌词扫光一直在重画）。
class _Karaoke extends StatefulWidget {
  const _Karaoke();
  @override
  State<_Karaoke> createState() => _KaraokeState();
}

class _KaraokeState extends State<_Karaoke>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _c,
    builder: (context, _) => Opacity(
      opacity: 0.5 + 0.5 * _c.value,
      child: Text('Lyric line ' * 3, style: const TextStyle(fontSize: 26)),
    ),
  );
}

Future<_Cost> _measure(
  WidgetTester tester,
  int frames, {
  Duration frame = const Duration(milliseconds: 8),
}) async {
  final c = _Cost();
  final b0 = _sceneBuilds,
      p0 = _cardPaints,
      k0 = HyperGlassRenderer.debugCaptureCount;
  for (var i = 0; i < frames; i++) {
    final before = HyperGlassRenderer.debugPassCount;
    await tester.pump(frame);
    final passes = HyperGlassRenderer.debugPassCount - before;
    c.glass += passes;
    if (passes > 0) c.glassFrames++;
    // ignore: invalid_use_of_protected_member
    _walk(tester.binding.renderViews.first.debugLayer, c);
    c.frames++;
  }
  c.sceneBuilds = _sceneBuilds - b0;
  c.cardPaints = _cardPaints - p0;
  c.captures = HyperGlassRenderer.debugCaptureCount - k0;
  return c;
}

Widget _glass(double w, double h) => LiquidGlass(
  borderRadius: BorderRadius.circular(h / 2),
  child: SizedBox(width: w, height: h),
);

final _skia = !ui.ImageFilter.isShaderFilterSupported;

void main() {
  late ValueNotifier<bool> pinned;

  Future<void> pumpScene(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1260, 2736);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(HyperGlassRenderer.shared);
    pinned = ValueNotifier(false);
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
            valueListenable: pinned,
            builder: (context, p, _) => AndroidPlayerScene(
              lyricsMode: true,
              queueMode: false,
              pinned: p,
              onPinnedChanged: (v) => pinned.value = v,
              background: const ColoredBox(color: Color(0xFF3040A0)),
              lyricsBackground: const SizedBox.expand(),
              topBar: const SizedBox(height: 48),
              titleBuilder: (context, progress) {
                _sceneBuilds++;
                return Row(
                  children: [
                    _glass(120, 36),
                    const Flexible(child: Text('Title')),
                    Expanded(child: CustomPaint(painter: _CountingPainter())),
                  ],
                );
              },
              controls: SizedBox(
                height: 100,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                  children: [_glass(56, 56), _glass(72, 72), _glass(56, 56)],
                ),
              ),
              footer: SizedBox(
                height: 48,
                child: Row(children: [_glass(48, 48)]),
              ),
              artworkBuilder: (context, size, progress) =>
                  const ColoredBox(color: Colors.blue),
              lyrics: ClipRect(
                child: OverflowBox(
                  alignment: Alignment.topCenter,
                  maxHeight: double.infinity,
                  child: Column(
                    children: [
                      const RepaintBoundary(child: _Karaoke()),
                      for (var i = 0; i < 12; i++)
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
              translation: _glass(44, 44),
              queue: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    );
    // 歌词视图展开到位
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> tearDownScene(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
    pinned.dispose();
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Offset blankOnCard(WidgetTester tester) =>
      tester
          .getRect(find.byKey(const ValueKey('lyrics-control-card')))
          .topRight +
      const Offset(-20, 10);

  testWidgets(
    '钉住 / 取消钉住的动画不逐帧重建整个播放页',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      await pumpScene(tester);
      final blank = blankOnCard(tester);
      await tester.longPressAt(blank);
      final pin = await _measure(tester, 120);
      debugPrint('[cost] 120Hz 长按钉住后 120 帧：$pin');
      expect(pinned.value, isTrue);
      await settle(tester);

      await tester.tapAt(blank);
      // 先是 340ms 的松开动画（亮边熄灭、卡片浮起），之后卡片照常收起
      final unpin = await _measure(tester, 40);
      debugPrint('[cost] 120Hz 点一下取消后 40 帧（松开动画）：$unpin');
      final fold = await _measure(tester, 60);
      debugPrint('[cost] 120Hz 随后收起卡片 60 帧：$fold');
      expect(pinned.value, isFalse);

      // 动画只改变换和描边：标题、控制区不跟着逐帧重建
      expect(pin.sceneBuilds, lessThan(4));
      expect(unpin.sceneBuilds, lessThan(4));
      expect(pin.blurLayers, 0, reason: '亮边不用模糊滤镜');
      await tearDownScene(tester);
    },
  );

  testWidgets(
    '钉住后静止：歌词一直在动，播放页也不跟着重建',
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      await pumpScene(tester);
      await tester.longPressAt(blankOnCard(tester));
      await settle(tester);
      expect(pinned.value, isTrue);
      final idle = await _measure(tester, 60);
      debugPrint('[cost] 120Hz 钉住静止 60 帧：$idle');
      expect(idle.sceneBuilds, 0);
      await tearDownScene(tester);
    },
  );

  testWidgets(
    '钉住动画中移动的玻璃不再每帧各画一次',
    skip: _skia,
    variant: TargetPlatformVariant.only(TargetPlatform.android),
    (tester) async {
      await pumpScene(tester);
      final before = await _measure(tester, 60);
      debugPrint('[cost] 120Hz 未钉住静止 60 帧：$before');
      await tester.longPressAt(blankOnCard(tester));
      final pin = await _measure(tester, 120);
      debugPrint('[cost] 120Hz 钉住动画 120 帧：$pin');
      // 玻璃场景在钉住动画里暂停截图，移动的玻璃沿用几帧前画好的，和卡片收放过渡一样每 50ms 才重画一次
      expect(pin.glassFrames, lessThan(pin.frames ~/ 4));
      expect(pin.captures, lessThan(4), reason: '动画里不再每 42ms 整屏截一次背景');
      await tearDownScene(tester);
    },
  );
}
