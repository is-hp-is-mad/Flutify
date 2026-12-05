// Windows 设置页的柔光玻璃预览卡：桌面原来跟着显示器每帧重截背景，默认材质又在 Skia 上全分辨率截图，
// 144 Hz 屏上每秒约 650 兆像素；被别的页面或弹窗盖住后也一直在截。
import 'package:flutify_app/core/theme/flutify_tokens.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/ui/screens/settings/widgets/hyper_glass_preview.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

final _nav = GlobalKey<NavigatorState>();

Widget _app() => MaterialApp(
  navigatorKey: _nav,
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
  home: const Scaffold(
    body: Padding(
      padding: EdgeInsets.all(16),
      child: Column(children: [SizedBox(width: 700, child: HyperGlassPreview())]),
    ),
  ),
);

/// 2400×1600、150% 缩放的桌面窗口
void _desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(2400, 1600);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);
}

/// 144 Hz 屏上跑一秒，返回这一秒里的截图次数和排进 GPU 的像素
Future<(int, double)> _second(WidgetTester tester) async {
  final c0 = HyperGlassRenderer.debugCaptureCount;
  final x0 = HyperGlassRenderer.debugPassPixels;
  for (var i = 0; i < 144; i++) {
    await tester.pump(const Duration(microseconds: 6944));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 2)));
  }
  return (HyperGlassRenderer.debugCaptureCount - c0, (HyperGlassRenderer.debugPassPixels - x0) / 1e6);
}

void main() {
  testWidgets('桌面上预览卡每秒约 24 次重截，不再跟着显示器每帧截', (tester) async {
    _desktop(tester);
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(_app());
    await _second(tester);
    final (captures, mpx) = await _second(tester);
    debugPrint('[cost] 预览卡 1 秒：$captures 次截图，${mpx.toStringAsFixed(1)} Mpx');
    // 上限才是要守的：原来跟着 144 Hz 每帧截。截图有回压，慢机器（CI 的软件渲染）会少截几次，下限只确认还在动
    expect(captures, inInclusiveRange(12, 26));
    // 原来 144 次截图、约 643 Mpx
    expect(mpx, lessThan(80));
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

  testWidgets('被别的页面或弹窗盖住时不再截图，回来后接着动', (tester) async {
    _desktop(tester);
    await tester.runAsync(HyperGlassRenderer.shared);
    await tester.pumpWidget(_app());
    await _second(tester);

    _nav.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('page'))));
    await _second(tester);
    expect((await _second(tester)).$1, 0, reason: '被页面盖住');
    _nav.currentState!.pop();
    await _second(tester);
    expect((await _second(tester)).$1, greaterThan(10), reason: '回到设置页');

    showDialog<void>(context: _nav.currentContext!, builder: (_) => const AlertDialog(content: Text('dialog')));
    await _second(tester);
    expect((await _second(tester)).$1, 0, reason: '被弹窗盖住');
    _nav.currentState!.pop();
    await _second(tester);
    expect((await _second(tester)).$1, greaterThan(10), reason: '弹窗关掉');
    await tester.pumpWidget(const SizedBox());
  }, variant: TargetPlatformVariant.only(TargetPlatform.windows));
}
