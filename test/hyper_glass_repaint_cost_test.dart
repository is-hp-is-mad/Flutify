// 柔光玻璃每帧排进 GPU 的离屏渲染次数。Verify 里也以 `flutter test --enable-impeller` 跑：
// Android 走 Impeller，每块玻璃每次绘制都是一次离屏渲染，桌面的 Skia 走融合 shader。
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

const _bloom = BloomStroke();

/// Skia 把玻璃直接画在画布上，没有离屏渲染可数；这几条只在 Impeller 下有意义。
final _skia = !ui.ImageFilter.isShaderFilterSupported;
const _surfaces = 3;

/// 每帧都重绘的旁邻组件（点按水波纹、按钮淡入淡出、歌词滚动都是这样），和玻璃在同一图层里。
class _Ticking extends StatefulWidget {
  const _Ticking();
  @override
  State<_Ticking> createState() => _TickingState();
}

class _TickingState extends State<_Ticking> with SingleTickerProviderStateMixin {
  late final c = AnimationController(vsync: this, duration: const Duration(seconds: 1))..repeat();
  @override
  void dispose() {
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CustomPaint(size: const Size(40, 40), painter: _Dot(c));
}

class _Dot extends CustomPainter {
  _Dot(this.t) : super(repaint: t);
  final Animation<double> t;
  @override
  void paint(Canvas canvas, Size size) =>
      canvas.drawCircle(size.center(Offset.zero), 4 + 10 * t.value, Paint()..color = Colors.white);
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
    // 暂停时补的那张整屏截图
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 16));
    // 120Hz：每帧 8ms
    const frame = Duration(milliseconds: 8);
    final n = await _passes(tester, () async {
      for (var i = 1; i <= 30; i++) {
        await tester.pumpWidget(_scene(animate: true, paused: true, dx: i * 6.0), duration: frame);
      }
    });
    debugPrint('[cost] 120Hz 移动 30 帧：$n 次离屏渲染（原来每帧每块玻璃一次，共 ${30 * _surfaces} 次）');
    // 冻结的背景是大模糊过的截图：玻璃每 50ms 按当前位置重画一次，中间几帧沿用上一张画到新位置；
    // 描边不随位置变，折射纹理不再反复重算
    expect(n, greaterThan(0));
    expect(n, lessThanOrEqualTo(6 * _surfaces));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('过渡中玻璃缩放时，几帧内的小幅缩放沿用上一张，过了 50ms 或差得多就重画', skip: _skia, (tester) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    Widget scaled(double s) => _scene(animate: true, paused: true, scale: s);
    await tester.pumpWidget(scaled(1));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 16));
    const frame = Duration(milliseconds: 8);
    final slow = await _passes(tester, () async {
      for (var i = 1; i <= 5; i++) {
        await tester.pumpWidget(scaled(1 - i * 0.005), duration: frame);
      }
    });
    // 40ms 内缩了 2.5%：至多开头按新尺寸重画一次（玻璃 + 描边），之后几帧都沿用
    expect(slow, lessThanOrEqualTo(2 * _surfaces));
    final jump = await _passes(tester, () => tester.pumpWidget(scaled(0.8), duration: frame));
    // 一下缩了两成：每块玻璃都按新尺寸重画（玻璃 + 描边）
    expect(jump, greaterThanOrEqualTo(2 * _surfaces));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('过渡结束后玻璃按落点重新画准', skip: _skia, (tester) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(_scene(animate: true, paused: true));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pumpWidget(_scene(animate: true, paused: true, dx: 6), duration: const Duration(milliseconds: 8));
    // 过渡结束：不再冻结，下一次截图落地后每块玻璃都按当前位置重画
    final n = await _passes(tester, () async {
      await tester.pumpWidget(_scene(animate: true, dx: 6), duration: const Duration(milliseconds: 8));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pump(const Duration(milliseconds: 16));
    });
    expect(n, greaterThanOrEqualTo(_surfaces));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('上面弹出菜单（animate 关掉）时不补截图、不重算玻璃', (tester) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    // 播放页的背景按间隔截图；这里把间隔拉长，确保量的只是弹出菜单这一下
    const interval = Duration(seconds: 10);
    await tester.pumpWidget(_scene(animate: true, interval: interval));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 16));
    final n = await _passes(tester, () async {
      await tester.pumpWidget(_scene(animate: false, interval: interval));
      for (var i = 0; i < 4; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump(const Duration(milliseconds: 16));
      }
    });
    debugPrint('[cost] 弹出菜单那一下：$n 次离屏渲染');
    expect(n, 0);
    await tester.pumpWidget(const SizedBox());
  });

  /// 稳定截图若干次（每帧都让截图落地），返回每次截图平均的离屏渲染次数和写入的像素。
  Future<(double, double)> perCapture(WidgetTester tester, Widget scene) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(scene);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    }
    final p0 = HyperGlassRenderer.debugPassCount, x0 = HyperGlassRenderer.debugPassPixels;
    final c0 = HyperGlassRenderer.debugCaptureCount;
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 8));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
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
    // Skia 一直把这种玻璃直接画在画布上；Impeller 每块一次离屏渲染，不再每次截图先算 5 张以上全尺寸折射纹理
    expect(passes, _surfaces);
  });

  testWidgets('Impeller 也按 captureScale 降低截图分辨率，折射链跟着变小', skip: _skia, (tester) async {
    final (_, full) = await perCapture(tester, _scene(animate: true, filter: GlassTokens.commonLargeRegular));
    final (_, half) = await perCapture(
      tester,
      _scene(animate: true, filter: GlassTokens.commonLargeRegular, captureScale: 0.5),
    );
    debugPrint('[cost] 折射链每次截图：全分辨率 ${(full / 1e6).toStringAsFixed(2)} Mpx，半分辨率 ${(half / 1e6).toStringAsFixed(2)} Mpx');
    // 玻璃本身仍按屏幕分辨率画，截图和折射链缩到四分之一
    expect(half, lessThan(full * 0.45));
  });

  testWidgets('折射玻璃截图最低半分辨率：再低小圆钮的边缘会一块一块的', skip: _skia, (tester) async {
    final (_, half) = await perCapture(tester, _scene(animate: true, captureScale: 0.5));
    final (_, quarter) = await perCapture(tester, _scene(animate: true, captureScale: 0.25));
    expect(quarter, half);
  });
}
