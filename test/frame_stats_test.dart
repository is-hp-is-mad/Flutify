import 'dart:ui' as ui;

import 'package:flutify_app/core/utils/frame_stats.dart';
import 'package:flutter_test/flutter_test.dart';

ui.FrameTiming _frame(int vsync, {int build = 2000, int raster = 3000}) =>
    ui.FrameTiming(
      vsyncStart: vsync,
      buildStart: vsync + 100,
      buildFinish: vsync + 100 + build,
      rasterStart: vsync + 200 + build,
      rasterFinish: vsync + 200 + build + raster,
      rasterFinishWallTime: vsync + 200 + build + raster,
    );

void main() {
  test('汇总构建、光栅耗时和漏掉的垂直同步', () {
    // 120 Hz: about 8.3 ms per frame; the third frame rasterizes in 20 ms, and
    // the next frame comes two vsyncs later
    final frames = [
      _frame(0),
      _frame(8333),
      _frame(16667, raster: 20000),
      _frame(41667),
      _frame(50000, build: 12000),
    ];
    final s = FrameStats.summarize('测试', frames, refreshRate: 120);
    expect(s, contains('5 帧'));
    expect(s, contains('120 Hz'));
    expect(s, contains('光栅 平均'));
    expect(s, contains('超时 1 帧；光栅'));
    expect(s, contains('最长 20.0 ms，超时 1 帧'));
    expect(s, contains('漏掉 2 个垂直同步'));
  });
}
