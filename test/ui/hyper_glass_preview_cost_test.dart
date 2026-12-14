import 'dart:async';
// The soft glass preview card on the Windows settings page: the desktop
// used to recapture the background every display frame, and the default
// material captured at full resolution on Skia,
// about 650 megapixels per second on a 144 Hz display; it kept capturing
// even when covered by another page or dialog.
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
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
      child: Column(
        children: [SizedBox(width: 700, child: HyperGlassPreview())],
      ),
    ),
  ),
);

/// A 2400×1600 desktop window at 150% scale
void _desktop(WidgetTester tester) {
  tester.view.physicalSize = const Size(2400, 1600);
  tester.view.devicePixelRatio = 1.5;
  addTearDown(tester.view.reset);
}

/// Runs for one second on a 144 Hz display and returns the captures and
/// pixels queued to the GPU in that second
Future<(int, double)> _second(WidgetTester tester) async {
  final c0 = HyperGlassRenderer.debugCaptureCount;
  final x0 = HyperGlassRenderer.debugPassPixels;
  for (var i = 0; i < 144; i++) {
    await tester.pump(const Duration(microseconds: 6944));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 2)),
    );
  }
  return (
    HyperGlassRenderer.debugCaptureCount - c0,
    (HyperGlassRenderer.debugPassPixels - x0) / 1e6,
  );
}

void main() {
  testWidgets(
    '桌面上预览卡每秒约 24 次重截，不再跟着显示器每帧截',
    (tester) async {
      _desktop(tester);
      await tester.runAsync(HyperGlassRenderer.shared);
      await tester.pumpWidget(_app());
      await _second(tester);
      final (captures, mpx) = await _second(tester);
      debugPrint('[cost] 预览卡 1 秒：$captures 次截图，${mpx.toStringAsFixed(1)} Mpx');
      // The upper bound is what must hold: it used to capture every 144 Hz frame.
      // Captures have back-pressure, so slow machines (CI software rendering)
      // capture a few fewer times; the lower bound only confirms it still moves
      expect(captures, inInclusiveRange(12, 26));
      // Previously 144 captures, about 643 Mpx
      expect(mpx, lessThan(80));
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );

  testWidgets(
    '被别的页面或弹窗盖住时不再截图，回来后接着动',
    (tester) async {
      _desktop(tester);
      await tester.runAsync(HyperGlassRenderer.shared);
      await tester.pumpWidget(_app());
      await _second(tester);

      unawaited(
        _nav.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('page')),
          ),
        ),
      );
      await _second(tester);
      expect((await _second(tester)).$1, 0, reason: '被页面盖住');
      _nav.currentState!.pop();
      await _second(tester);
      expect((await _second(tester)).$1, greaterThan(10), reason: '回到设置页');

      unawaited(
        showDialog<void>(
          context: _nav.currentContext!,
          builder: (_) => const AlertDialog(content: Text('dialog')),
        ),
      );
      await _second(tester);
      expect((await _second(tester)).$1, 0, reason: '被弹窗盖住');
      _nav.currentState!.pop();
      await _second(tester);
      expect((await _second(tester)).$1, greaterThan(10), reason: '弹窗关掉');
      await tester.pumpWidget(const SizedBox());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.windows),
  );
}
