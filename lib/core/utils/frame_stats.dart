import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// 一段操作（点胶囊打开播放页、点「⋯」）之后一小段时间里每帧的耗时，写进日志。
///
/// 掉帧在测试机上量不出来：Impeller 在手机 GPU 上每次离屏、每次背景模糊的真实开销只有真机知道。
/// 用户在手机上重现一次、导出日志，就能看出是构建（Dart）慢、光栅（GPU 线程）慢，还是两边都没超时却漏了垂直同步。
class FrameStats {
  FrameStats._();

  static final _windows = <_Window>[];
  static bool _listening = false;

  /// 从下一帧起记录 [window] 内的帧，结束后写一行汇总进日志。
  static void watch(String name, {Duration window = const Duration(milliseconds: 1500)}) {
    final start = SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
    _windows.add(_Window(name, start, start + window.inMicroseconds));
    if (!_listening) {
      _listening = true;
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
    }
  }

  static void _onTimings(List<ui.FrameTiming> timings) {
    for (final t in timings) {
      final vsync = t.timestampInMicroseconds(ui.FramePhase.vsyncStart);
      for (final w in _windows) {
        if (vsync > w.start && vsync <= w.end) w.add(t);
      }
      final done = _windows.where((w) => vsync > w.end).toList();
      for (final w in done) {
        _windows.remove(w);
        debugPrint(w.summary());
      }
    }
    if (_windows.isEmpty) {
      _listening = false;
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    }
  }

  /// 测试用：按给定的帧算汇总。
  @visibleForTesting
  static String summarize(String name, List<ui.FrameTiming> timings, {double? refreshRate}) {
    final w = _Window(name, 0, 0, refreshRate: refreshRate);
    timings.forEach(w.add);
    return w.summary();
  }
}

class _Window {
  _Window(this.name, this.start, this.end, {double? refreshRate})
    : hz = refreshRate ?? _refreshRate();

  final String name;
  final int start, end;
  final double hz;
  final _build = <int>[], _raster = <int>[], _total = <int>[], _vsync = <int>[];

  static double _refreshRate() {
    final displays = ui.PlatformDispatcher.instance.displays;
    final r = displays.isEmpty ? 60.0 : displays.first.refreshRate;
    return r > 0 ? r : 60;
  }

  void add(ui.FrameTiming t) {
    _build.add(t.buildDuration.inMicroseconds);
    _raster.add(t.rasterDuration.inMicroseconds);
    _total.add(t.totalSpan.inMicroseconds);
    _vsync.add(t.timestampInMicroseconds(ui.FramePhase.vsyncStart));
  }

  static String _ms(num us) => (us / 1000).toStringAsFixed(1);

  String summary() {
    final budget = 1e6 / hz;
    if (_build.isEmpty) return '[帧] $name：没有帧';
    double avg(List<int> v) => v.reduce((a, b) => a + b) / v.length;
    int max(List<int> v) => v.reduce(math.max);
    // 两帧之间隔了一个以上的垂直同步，就是这期间少画了帧（构建、光栅都没超时也会发生）
    var missed = 0;
    final vsync = [..._vsync]..sort();
    for (var i = 1; i < vsync.length; i++) {
      missed += math.max(0, ((vsync[i] - vsync[i - 1]) / budget).round() - 1);
    }
    final slowBuild = _build.where((v) => v > budget).length;
    final slowRaster = _raster.where((v) => v > budget).length;
    return '[帧] $name：${_build.length} 帧，${hz.round()} Hz（每帧 ${_ms(budget)} ms），'
        '构建 平均 ${_ms(avg(_build))} / 最长 ${_ms(max(_build))} ms，超时 $slowBuild 帧；'
        '光栅 平均 ${_ms(avg(_raster))} / 最长 ${_ms(max(_raster))} ms，超时 $slowRaster 帧；'
        '整帧最长 ${_ms(max(_total))} ms；漏掉 $missed 个垂直同步';
  }
}
