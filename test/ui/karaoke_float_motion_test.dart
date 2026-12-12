import 'dart:ui' as ui;

import 'package:flutify_app/core/theme/flutify_tokens.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/ui/screens/player/lyrics/apple_music_motion.dart';
import 'package:flutify_app/ui/screens/player/lyrics/karaoke_line_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

/// 逐字上浮：按播放时间缓缓浮起、在低密度屏上亚像素平滑移动、失去焦点后柔和落回。
void main() {
  group('AppleMusicMotion.floatProgress', () {
    test('开唱前不动，按 max(1s, 字时长) 的 ease-out 浮到顶', () {
      // 短字：时长不足 1s 时按 1s 算
      expect(AppleMusicMotion.floatProgress(0, 100, 200), 0);
      expect(AppleMusicMotion.floatProgress(100, 100, 200), 0);
      expect(
        AppleMusicMotion.floatProgress(600, 100, 200),
        closeTo(AppleMusicMotion.floatCurve.transform(0.5), 1e-9),
      );
      expect(AppleMusicMotion.floatProgress(1100, 100, 200), 1);
      // 长音：跟着字的时长慢慢浮
      expect(
        AppleMusicMotion.floatProgress(1100, 100, 4000),
        closeTo(AppleMusicMotion.floatCurve.transform(0.25), 1e-9),
      );
      expect(AppleMusicMotion.floatProgress(4100, 100, 4000), 1);

      // 单调递增、越接近顶端越慢（ease-out）
      var prev = 0.0;
      var prevStep = double.infinity;
      for (var ms = 100; ms <= 1100; ms += 100) {
        final v = AppleMusicMotion.floatProgress(ms, 100, 200);
        expect(v, greaterThanOrEqualTo(prev));
        final step = v - prev;
        if (ms > 200) expect(step, lessThanOrEqualTo(prevStep + 1e-9));
        prevStep = step;
        prev = v;
      }
    });
  });

  group('逐字上浮绘制', () {
    // 第一个词很短，扫光很快扫完，之后只剩上浮在变
    const line = LyricLine(
      startTimeMs: 0,
      endTimeMs: 3000,
      words: 'Hi there',
      wordTimings: [
        LyricWord(startTimeMs: 0, endTimeMs: 150, text: 'Hi'),
        LyricWord(
          startTimeMs: 150,
          endTimeMs: 200,
          text: ' ',
          isWhitespace: true,
        ),
        LyricWord(startTimeMs: 2800, endTimeMs: 3000, text: 'there'),
      ],
    );
    final boundaryKey = GlobalKey();

    Widget host(ValueNotifier<Duration> position, {required bool active}) =>
        MaterialApp(
          theme: ThemeData.dark().copyWith(
            extensions: [FlutifyTokens.fallback],
          ),
          home: Align(
            alignment: Alignment.topLeft,
            child: RepaintBoundary(
              key: boundaryKey,
              child: SizedBox(
                width: 400,
                child: KaraokeLineView(
                  line: line,
                  position: position,
                  isPlaying: false,
                  isActive: active,
                ),
              ),
            ),
          ),
        );

    /// 某一列范围（逻辑像素）里文字像素的纵向重心（物理像素）。
    /// 默认是「Hi」所在的左侧 40 逻辑像素。
    Future<double> wordCentroid(
      WidgetTester tester,
      double dpr, {
      double fromX = 0,
      double toX = 40,
    }) async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(boundaryKey),
      );
      final image = (await tester.runAsync(
        () => boundary.toImage(pixelRatio: dpr),
      ))!;
      final data = (await tester.runAsync(
        () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
      ))!;
      final w = image.width;
      final minX = (fromX * dpr).round();
      final maxX = (toX * dpr).round();
      final bytes = data.buffer.asUint8List();
      var sum = 0.0;
      var weight = 0.0;
      for (var i = 0; i < bytes.length; i += 4) {
        final px = i ~/ 4;
        final x = px % w;
        if (x < minX || x >= maxX) continue;
        final a = bytes[i + 3];
        sum += (px ~/ w) * a;
        weight += a;
      }
      image.dispose();
      expect(weight, greaterThan(0), reason: '这一列画出了字');
      return sum / weight;
    }

    for (final dpr in [1.0, 1.5]) {
      testWidgets('设备缩放 ${dpr}x 时一个字的上浮逐帧连续，不是一格一格跳', (tester) async {
        tester.view.devicePixelRatio = dpr;
        addTearDown(tester.view.reset);
        final position = ValueNotifier<Duration>(
          const Duration(milliseconds: -200),
        );
        addTearDown(position.dispose);
        await tester.pumpWidget(host(position, active: true));
        await tester.pump(const Duration(milliseconds: 700));
        final rest = await wordCentroid(tester, dpr);

        // 「Hi」从 0ms 开唱（扫光超前 100ms），上浮持续 1s
        final samples = <double>[];
        for (var ms = -100; ms <= 1000; ms += 25) {
          position.value = Duration(milliseconds: ms);
          await tester.pump();
          samples.add(await wordCentroid(tester, dpr));
        }
        final top = samples.last;
        final expectedLift = (2 * dpr).roundToDouble();
        // 浮到顶时正好是整数个物理像素（字形清晰），幅度约 2dp
        expect(rest - top, closeTo(expectedLift, 0.05));

        // 一路向上，相邻两次采样的位移都很小
        final distinct = <int>{};
        for (var i = 1; i < samples.length; i++) {
          final step = samples[i - 1] - samples[i];
          expect(step, greaterThanOrEqualTo(-0.02), reason: '只往上浮');
          expect(step, lessThan(0.5), reason: '没有整像素的跳变');
          distinct.add((samples[i] * 100).round());
        }
        // 直接按整像素画时只会出现 expectedLift + 1 个不同位置
        expect(distinct.length, greaterThan(expectedLift * 3));

        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('失去焦点后浮起的字在 600ms 内柔和落回', (tester) async {
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final position = ValueNotifier<Duration>(
        const Duration(milliseconds: -200),
      );
      addTearDown(position.dispose);

      // 失去焦点时整行也在缩小、变淡，所以拿同一行里没浮起的「there」当参照，
      // 只看「Hi」相对它的高度
      Future<double> lift() async =>
          await wordCentroid(tester, 1, fromX: 60, toX: 400) -
          await wordCentroid(tester, 1);

      await tester.pumpWidget(host(position, active: true));
      await tester.pump(const Duration(milliseconds: 700));
      final restLift = await lift();
      position.value = const Duration(milliseconds: 1200);
      await tester.pump();
      expect(await lift() - restLift, closeTo(2, 0.05));

      await tester.pumpWidget(host(position, active: false));
      final heights = <double>[];
      for (var i = 0; i < 45; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        heights.add(await lift() - restLift);
      }
      // 逐帧往下落，中途有小数位置，不会一帧掉到底
      for (var i = 1; i < heights.length; i++) {
        expect(heights[i], lessThanOrEqualTo(heights[i - 1] + 0.05));
        expect(heights[i - 1] - heights[i], lessThan(0.5));
      }
      expect(
        heights.where((h) => h > 0.1 && h < 1.9).length,
        greaterThan(10),
      );
      expect(heights.last, closeTo(0, 0.1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('暂停时停在当前高度，不再逐帧重绘', (tester) async {
      final position = ValueNotifier<Duration>(
        const Duration(milliseconds: 300),
      );
      addTearDown(position.dispose);
      await tester.pumpWidget(host(position, active: true));
      await tester.pump(const Duration(seconds: 2));
      expect(tester.binding.hasScheduledFrame, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
