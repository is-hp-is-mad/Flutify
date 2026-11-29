// 柔光玻璃每帧排进 GPU 的离屏渲染次数。Verify 里也以 `flutter test --enable-impeller` 跑：
// Android 走 Impeller，每块玻璃每次绘制都是一次离屏渲染，桌面的 Skia 走融合 shader。
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

const _bloom = BloomStroke();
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
  double dx = 0,
  bool ticking = false,
  Duration interval = Duration.zero,
}) => Directionality(
  textDirection: TextDirection.ltr,
  child: HyperGlassScene(
    animate: animate,
    paused: paused,
    minCaptureInterval: interval,
    background: const ColoredBox(color: Color(0xFF2060E0)),
    child: Stack(
      children: [
        for (var i = 0; i < _surfaces; i++)
          Positioned(
            left: 40 + dx,
            top: 60 + 140.0 * i,
            child: const HyperGlass(borderRadius: 24, bloom: _bloom, child: SizedBox(width: 220, height: 96)),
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

  testWidgets('过渡中玻璃移动时，折射纹理只在开头算一次', (tester) async {
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(_scene(animate: true, paused: true));
    // 暂停时补的那张整屏截图
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 16));
    final n = await _passes(tester, () async {
      for (var i = 1; i <= 30; i++) {
        await tester.pumpWidget(_scene(animate: true, paused: true, dx: i * 6.0));
      }
    });
    debugPrint('[cost] 移动 30 帧：$n 次离屏渲染（玻璃本身 ${30 * _surfaces} 次）');
    // 每帧每块玻璃一次是移动本身要的；描边不随位置变，折射纹理不再反复重算
    expect(n, lessThanOrEqualTo(30 * _surfaces + 12));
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
}
