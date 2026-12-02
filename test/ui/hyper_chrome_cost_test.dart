// Android 上柔光玻璃界面「一直掉帧」的几处开销：浮动底栏的阴影和描边、顶栏的分段模糊、设置页的柔光玻璃预览。
// Verify 里另以 `flutter test --enable-impeller` 跑：Impeller 下阴影、描边、玻璃都要先离屏渲染，桌面的 Skia 直接画在画布上。
import 'dart:ui' as ui;

import 'package:flutify_app/core/theme/flutify_tokens.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/ui/screens/settings/widgets/hyper_glass_preview.dart';
import 'package:flutify_app/ui/widgets/hyper_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

/// Skia 把玻璃、阴影、描边直接画在画布上，没有离屏渲染可数。
final _skia = !ui.ImageFilter.isShaderFilterSupported;

/// 每帧都在变的内容（迷你播放器里的进度、跑马灯标题这类），和表面在同一图层里。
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
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: c,
    builder: (_, _) => SizedBox(
      width: 100 * c.value + 1,
      height: 4,
      child: const ColoredBox(color: Colors.red),
    ),
  );
}

Widget _app(Widget child) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  theme: ThemeData(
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
  home: Scaffold(body: child),
);

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(1236, 2700);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

List<BackdropFilterLayer> _backdrops(Layer? l, [List<BackdropFilterLayer>? out]) {
  out ??= [];
  if (l is BackdropFilterLayer) out.add(l);
  if (l is ContainerLayer) {
    var c = l.firstChild;
    while (c != null) {
      _backdrops(c, out);
      c = c.nextSibling;
    }
  }
  return out;
}

void main() {
  testWidgets('浮动底栏里的内容每帧变化时，阴影和描边不再每帧离屏重画', skip: _skia, (tester) async {
    _phone(tester);
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.runAsync(HyperGlass.init);
    await tester.pumpWidget(
      _app(
        Builder(
          builder: (context) => Align(
            alignment: Alignment.bottomCenter,
            child: SizedBox(
              width: 380,
              height: 64,
              child: HyperBlendSurface(
                material: HyperBlendSurface.bar(context),
                borderRadius: BorderRadius.circular(32),
                bloom: HyperBlendSurface.barBloom(context),
                shadow: true,
                child: const Center(child: _Ticking()),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 8));
    final before = HyperGlassRenderer.debugPassCount;
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 8));
    }
    final n = HyperGlassRenderer.debugPassCount - before;
    debugPrint('[cost] 浮动底栏 30 帧：$n 次离屏渲染（原来每帧阴影、描边各一次，共 60 次）');
    expect(n, 0);
  });

  testWidgets('顶栏的分段模糊共用一份背景', (tester) async {
    _phone(tester);
    await tester.pumpWidget(_app(const SizedBox(height: 120, child: HyperAppBarBackground())));
    // ignore: invalid_use_of_protected_member
    final layers = _backdrops(tester.binding.renderViews.first.debugLayer);
    expect(layers, hasLength(HyperAppBarBackground.bandRadii.length));
    // 同一个 BackdropKey：Impeller 只中断一次渲染、拷一次整屏画面，而不是每段一次
    expect(layers.map((l) => l.backdropKey).toSet(), hasLength(1));
    expect(layers.first.backdropKey, isNotNull);
  });

  testWidgets('设置页的柔光玻璃预览每帧排进 GPU 的像素不超过半块屏', skip: _skia, (tester) async {
    _phone(tester);
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(
      _app(const Padding(padding: EdgeInsets.all(16), child: Column(children: [HyperGlassPreview()]))),
    );
    Future<void> frame() async {
      await tester.pump(const Duration(milliseconds: 8));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    }

    for (var i = 0; i < 5; i++) {
      await frame();
    }
    final x0 = HyperGlassRenderer.debugPassPixels;
    const frames = 60;
    for (var i = 0; i < frames; i++) {
      await frame();
    }
    final perFrame = (HyperGlassRenderer.debugPassPixels - x0) / frames;
    final screen = tester.view.physicalSize.width * tester.view.physicalSize.height;
    debugPrint('[cost] 柔光玻璃预览每帧 ${(perFrame / 1e6).toStringAsFixed(2)} Mpx（屏幕 ${(screen / 1e6).toStringAsFixed(2)} Mpx）');
    // 原来每帧全分辨率截图 + 18 次离屏渲染，约 11 Mpx，是整块屏的 3 倍多
    expect(perFrame, lessThan(screen / 2));
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
