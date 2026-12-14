// Offscreen render passes queued to the GPU per frame by soft glass. Verify
// also runs this with `flutter test --enable-impeller`:
// on Android (Impeller) every draw of every glass is an offscreen pass,
// while desktop Skia uses the fused shader.
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

const _bloom = BloomStroke();

/// Skia draws glass straight onto the canvas, so there are no offscreen
/// passes to count; these tests only matter under Impeller.
final _skia = !ui.ImageFilter.isShaderFilterSupported;
const _surfaces = 3;

/// A neighbor that repaints every frame (tap ripples, button fades and
/// lyric scrolling all do), in the same layer as the glass.
class _Ticking extends StatefulWidget {
  const _Ticking();
  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking>
    with SingleTickerProviderStateMixin {
  late final c = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: const Size(40, 40), painter: _Dot(c));
}

class _Dot extends CustomPainter {
  _Dot(this.t) : super(repaint: t);
  final Animation<double> t;
  @override
  void paint(Canvas canvas, Size size) => canvas.drawCircle(
    size.center(Offset.zero),
    4 + 10 * t.value,
    Paint()..color = Colors.white,
  );
  @override
  bool shouldRepaint(_Dot old) => false;
}

Widget _scene({
  required bool animate,
  bool paused = false,
  double captureScale = 1,
  GlassFilter filter = const GlassFilter(),
  double dx = 0,
  double scale = 1,
  bool ticking = false,
  Duration interval = Duration.zero,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: HyperGlassScene(
    animate: animate,
    paused: paused,
    minCaptureInterval: interval,
    captureScale: captureScale,
    background: const ColoredBox(color: Color(0xFF2060E0)),
    child: Stack(
      children: [
        for (var i = 0; i < _surfaces; i++)
          Positioned(
            left: 40 + dx,
            top: 60 + 140.0 * i,
            child: Transform.scale(
              scale: scale,
              child: HyperGlass(
                filter: filter,
                borderRadius: 24,
                bloom: _bloom,
                child: const SizedBox(width: 220, height: 96),
              ),
            ),
          ),
        if (ticking) const Positioned(right: 20, top: 20, child: _Ticking()),
      ],
    ),
  ),
);

Future<int> _passes(WidgetTester tester, Future<void> Function() frames) async {
  final before = HyperGlassRenderer.debugPassCount;
  await frames();
  return HyperGlassRenderer.debugPassCount - before;
}

void main() {
  testWidgets('旁边每帧重绘时，没变的玻璃不再每帧重新渲染', (tester) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(_scene(animate: false, ticking: true));
    await tester.pump(const Duration(milliseconds: 16));
    final n = await _passes(tester, () async {
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
    debugPrint('[cost] 旁邻重绘 30 帧：$n 次离屏渲染');
    expect(n, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('过渡中玻璃移动时，折射纹理只在开头算一次，玻璃本身也不再每帧重画', skip: _skia, (tester) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(_scene(animate: true, paused: true));
    // The full-screen capture taken on pause
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 16));
    // 120Hz: 8ms per frame
    const frame = Duration(milliseconds: 8);
    final n = await _passes(tester, () async {
      for (var i = 1; i <= 30; i++) {
        await tester.pumpWidget(
          _scene(animate: true, paused: true, dx: i * 6.0),
          duration: frame,
        );
      }
    });
    debugPrint(
      '[cost] 120Hz 移动 30 帧：$n 次离屏渲染（原来每帧每块玻璃一次，共 ${30 * _surfaces} 次）',
    );
    // The frozen background is a heavily blurred capture: the glass redraws at
    // its current position every 50ms, and frames in between move the previous
    // image to the new position;
    // the outline does not change with position, and the refraction texture is
    // no longer recomputed repeatedly
    expect(n, greaterThan(0));
    expect(n, lessThanOrEqualTo(6 * _surfaces));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('过渡中玻璃缩放时，几帧内的小幅缩放沿用上一张，过了 50ms 或差得多就重画', skip: _skia, (
    tester,
  ) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    Widget scaled(double s) => _scene(animate: true, paused: true, scale: s);
    await tester.pumpWidget(scaled(1));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 16));
    const frame = Duration(milliseconds: 8);
    final slow = await _passes(tester, () async {
      for (var i = 1; i <= 5; i++) {
        await tester.pumpWidget(scaled(1 - i * 0.005), duration: frame);
      }
    });
    // Shrunk by 2.5% within 40ms: at most one redraw at the new size at the
    // start (glass + outline), then the following frames reuse it
    expect(slow, lessThanOrEqualTo(2 * _surfaces));
    final jump = await _passes(
      tester,
      () => tester.pumpWidget(scaled(0.8), duration: frame),
    );
    // Shrunk by 20% at once: every glass redraws at the new size (glass +
    // outline)
    expect(jump, greaterThanOrEqualTo(2 * _surfaces));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('过渡结束后玻璃按落点重新画准', skip: _skia, (tester) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(_scene(animate: true, paused: true));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pumpWidget(
      _scene(animate: true, paused: true, dx: 6),
      duration: const Duration(milliseconds: 8),
    );
    // Transition over: no longer frozen; once the next capture lands, every
    // glass redraws at its current position
    final n = await _passes(tester, () async {
      await tester.pumpWidget(
        _scene(animate: true, dx: 6),
        duration: const Duration(milliseconds: 8),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    });
    expect(n, greaterThanOrEqualTo(_surfaces));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('上面弹出菜单（animate 关掉）时不补截图、不重算玻璃', (tester) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    // The player screen's background is captured at an interval; stretch the
    // interval here so only the popup menu is measured
    const interval = Duration(seconds: 10);
    await tester.pumpWidget(_scene(animate: true, interval: interval));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 200)),
    );
    await tester.pump(const Duration(milliseconds: 16));
    final n = await _passes(tester, () async {
      await tester.pumpWidget(_scene(animate: false, interval: interval));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
    debugPrint('[cost] 弹出菜单那一下：$n 次离屏渲染');
    expect(n, 0);
    await tester.pumpWidget(const SizedBox());
  });

  /// Captures stably several times (letting each capture land every frame)
  /// and returns the average offscreen passes per capture and pixels written.
  Future<(double, double)> perCapture(WidgetTester tester, Widget scene) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(scene);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
    }
    final p0 = HyperGlassRenderer.debugPassCount,
        x0 = HyperGlassRenderer.debugPassPixels;
    final c0 = HyperGlassRenderer.debugCaptureCount;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
    }
    final captures = HyperGlassRenderer.debugCaptureCount - c0;
    expect(captures, greaterThan(0));
    final passes = (HyperGlassRenderer.debugPassCount - p0) / captures;
    final pixels = (HyperGlassRenderer.debugPassPixels - x0) / captures;
    await tester.pumpWidget(const SizedBox());
    return (passes, pixels);
  }

  testWidgets('默认玻璃（播放页）每次截图只画每块玻璃一次，不跑折射链', skip: _skia, (tester) async {
    final (passes, _) = await perCapture(tester, _scene(animate: true));
    debugPrint('[cost] 默认玻璃每次截图：$passes 次离屏渲染');
    // Skia always draws this kind of glass straight onto the canvas; Impeller
    // does one offscreen pass per glass and no longer computes 5+ full-size
    // refraction textures before every capture
    expect(passes, _surfaces);
  });

  testWidgets('Impeller 也按 captureScale 降低截图分辨率，折射链跟着变小', skip: _skia, (
    tester,
  ) async {
    final (_, full) = await perCapture(
      tester,
      _scene(animate: true, filter: GlassTokens.commonLargeRegular),
    );
    final (_, half) = await perCapture(
      tester,
      _scene(
        animate: true,
        filter: GlassTokens.commonLargeRegular,
        captureScale: 0.5,
      ),
    );
    debugPrint(
      '[cost] 折射链每次截图：全分辨率 ${(full / 1e6).toStringAsFixed(2)} Mpx，半分辨率 ${(half / 1e6).toStringAsFixed(2)} Mpx',
    );
    // The glass itself is still drawn at screen resolution, while the capture
    // and refraction chain are scaled down to a quarter
    expect(half, lessThan(full * 0.45));
  });

  testWidgets('折射玻璃截图最低半分辨率：再低小圆钮的边缘会一块一块的', skip: _skia, (tester) async {
    final (_, half) = await perCapture(
      tester,
      _scene(animate: true, captureScale: 0.5),
    );
    final (_, quarter) = await perCapture(
      tester,
      _scene(animate: true, captureScale: 0.25),
    );
    expect(quarter, half);
  });
}
