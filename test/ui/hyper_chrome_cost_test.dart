// Costs behind the "constant frame drops" of the soft glass UI on Android:
// the floating bottom bar's shadow and outline, the top bar's segmented
// blur, and the settings page's soft glass preview.
// Verify also runs this with `flutter test --enable-impeller`: under
// Impeller shadows, outlines and glass all render offscreen first, while
// desktop Skia draws them straight onto the canvas.
import 'dart:ui' as ui;

import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/settings/widgets/hyper_glass_preview.dart';
import 'package:flutify_app/ui/widgets/hyper_surface.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

/// Skia draws glass, shadows and outlines straight onto the canvas, so
/// there are no offscreen passes to count.
final _skia = !ui.ImageFilter.isShaderFilterSupported;

/// Content that changes every frame (such as the mini player's progress or
/// a marquee title), in the same layer as the surface.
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

List<BackdropFilterLayer> _backdrops(
  Layer? l, [
  List<BackdropFilterLayer>? out,
]) {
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
    await tester.pumpWidget(
      _app(const SizedBox(height: 120, child: HyperAppBarBackground())),
    );
    // ignore: invalid_use_of_protected_member
    final layers = _backdrops(tester.binding.renderViews.first.debugLayer);
    expect(layers, hasLength(HyperAppBarBackground.bandRadii.length));
    // One shared BackdropKey: Impeller breaks the render pass and copies the
    // full screen only once, not once per segment
    expect(layers.map((l) => l.backdropKey).toSet(), hasLength(1));
    expect(layers.first.backdropKey, isNotNull);
  });

  testWidgets(
    '设置页的柔光玻璃预览每帧排进 GPU 的像素不超过半块屏',
    skip: _skia,
    (tester) async {
      _phone(tester);
      await tester.runAsync(HyperGlassRenderer.shared);
      await tester.pumpWidget(
        _app(
          const Padding(
            padding: EdgeInsets.all(16),
            child: Column(children: [HyperGlassPreview()]),
          ),
        ),
      );
      Future<void> frame() async {
        await tester.pump(const Duration(milliseconds: 8));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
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
      final screen =
          tester.view.physicalSize.width * tester.view.physicalSize.height;
      debugPrint(
        '[cost] 柔光玻璃预览每帧 ${(perFrame / 1e6).toStringAsFixed(2)} Mpx（屏幕 ${(screen / 1e6).toStringAsFixed(2)} Mpx）',
      );
      // Previously a full-resolution capture + 18 offscreen passes per frame,
      // about 11 Mpx, over 3x the whole screen
      expect(perFrame, lessThan(screen / 2));
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
