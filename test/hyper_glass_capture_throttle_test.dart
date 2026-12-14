import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hyper_glass/hyper_glass.dart';

Widget _scene(Duration interval) => Directionality(
  textDirection: TextDirection.ltr,
  child: HyperGlassScene(
    minCaptureInterval: interval,
    background: const ColoredBox(color: Colors.blue),
    child: const SizedBox.expand(),
  ),
);

void main() {
  group('HyperGlassScene.minCaptureInterval', () {
    const interval = Duration(milliseconds: 42);
    // ignore: invalid_use_of_visible_for_testing_member
    Duration delay(Duration? since, {bool paused = false}) =>
        HyperGlassScene.captureDelay(
          interval: interval,
          sinceLastCapture: since,
          paused: paused,
        );

    test('距上次截图不足间隔时等到间隔满', () {
      expect(
        delay(const Duration(milliseconds: 10)),
        const Duration(milliseconds: 32),
      );
      expect(delay(interval), Duration.zero);
      expect(delay(const Duration(milliseconds: 100)), Duration.zero);
    });

    test('第一次截图和暂停时的整屏截图不等待', () {
      expect(delay(null), Duration.zero);
      expect(
        delay(const Duration(milliseconds: 1), paused: true),
        Duration.zero,
      );
    });

    testWidgets('盖住 / 切走（TickerMode 关）时不再按间隔截图、不再要帧，露出来后恢复', (tester) async {
      await tester.runAsync(HyperGlassRenderer.shared);
      final shown = ValueNotifier(true);
      await tester.pumpWidget(
        ValueListenableBuilder<bool>(
          valueListenable: shown,
          builder: (_, s, _) => TickerMode(
            enabled: s,
            child: Directionality(
              textDirection: TextDirection.ltr,
              child: HyperGlassScene(
                minCaptureInterval: interval,
                background: const ColoredBox(color: Colors.blue),
                child: const Center(
                  child: HyperGlass(child: SizedBox(width: 120, height: 60)),
                ),
              ),
            ),
          ),
        ),
      );
      // One frame every 50ms, letting the async capture land
      Future<int> captures() async {
        final c0 = HyperGlassRenderer.debugCaptureCount;
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        return HyperGlassRenderer.debugCaptureCount - c0;
      }

      expect(await captures(), greaterThanOrEqualTo(2), reason: '看得见时按间隔截图');
      shown.value = false;
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(await captures(), 0, reason: '看不见时不截图');
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '也不再自己要帧');
      shown.value = true;
      await tester.pump();
      expect(await captures(), greaterThanOrEqualTo(2), reason: '露出来后恢复');
      await tester.pumpWidget(const SizedBox());
      shown.dispose();
    });

    testWidgets('切到别的 Tab（IndexedStack 藏起来，TickerMode 仍开着）时也不再截图、不再要帧', (
      tester,
    ) async {
      await tester.runAsync(HyperGlassRenderer.shared);
      final index = ValueNotifier(0);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ValueListenableBuilder<int>(
            valueListenable: index,
            builder: (_, i, _) => IndexedStack(
              index: i,
              children: [
                HyperGlassScene(
                  minCaptureInterval: interval,
                  background: const ColoredBox(color: Colors.blue),
                  child: const Center(
                    child: HyperGlass(child: SizedBox(width: 120, height: 60)),
                  ),
                ),
                const ColoredBox(color: Colors.red),
              ],
            ),
          ),
        ),
      );
      Future<int> captures() async {
        final c0 = HyperGlassRenderer.debugCaptureCount;
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 50));
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
        }
        return HyperGlassRenderer.debugCaptureCount - c0;
      }

      expect(await captures(), greaterThanOrEqualTo(2));
      index.value = 1;
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 30)),
      );
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 50));
      expect(await captures(), 0, reason: '看不见时不截图');
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '也不再自己要帧');
      index.value = 0;
      await tester.pump();
      expect(await captures(), greaterThanOrEqualTo(2), reason: '切回来后恢复');
      await tester.pumpWidget(const SizedBox());
      index.dispose();
    });

    testWidgets('设了间隔就不再每帧驱动重绘', (tester) async {
      await tester.pumpWidget(_scene(Duration.zero));
      expect(
        tester.binding.transientCallbackCount,
        greaterThan(0),
        reason: '不限速时由 ticker 每帧截图',
      );
      await tester.pumpWidget(_scene(interval));
      expect(tester.binding.transientCallbackCount, 0, reason: '限速后改由定时器按间隔截图');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
