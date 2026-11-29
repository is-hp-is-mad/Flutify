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
        HyperGlassScene.captureDelay(interval: interval, sinceLastCapture: since, paused: paused);

    test('距上次截图不足间隔时等到间隔满', () {
      expect(delay(const Duration(milliseconds: 10)), const Duration(milliseconds: 32));
      expect(delay(interval), Duration.zero);
      expect(delay(const Duration(milliseconds: 100)), Duration.zero);
    });

    test('第一次截图和暂停时的整屏截图不等待', () {
      expect(delay(null), Duration.zero);
      expect(delay(const Duration(milliseconds: 1), paused: true), Duration.zero);
    });

    testWidgets('设了间隔就不再每帧驱动重绘', (tester) async {
      await tester.pumpWidget(_scene(Duration.zero));
      expect(tester.binding.transientCallbackCount, greaterThan(0), reason: '不限速时由 ticker 每帧截图');
      await tester.pumpWidget(_scene(interval));
      expect(tester.binding.transientCallbackCount, 0, reason: '限速后改由定时器按间隔截图');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
