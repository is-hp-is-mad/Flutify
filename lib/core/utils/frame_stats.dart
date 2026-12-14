import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';

/// Logs per-frame timings for a short while after an action (tapping the
/// capsule to open the player screen, tapping "⋯").
///
/// Dropped frames cannot be measured on test machines: only a real device
/// knows the true cost of each offscreen pass and background blur Impeller
/// does on a phone GPU. Once a user reproduces it on their phone and exports
/// the log, it shows whether build (Dart) is slow, raster (GPU thread) is
/// slow, or neither timed out but a vsync was missed.
class FrameStats {
  FrameStats._();

  static final _windows = <_Window>[];
  static bool _listening = false;

  /// Records frames within [window] starting from the next frame, then writes
  /// a one-line summary to the log.
  static void watch(
    String name, {
    Duration window = const Duration(milliseconds: 1500),
  }) {
    final start =
        SchedulerBinding.instance.currentSystemFrameTimeStamp.inMicroseconds;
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

  /// For tests: computes the summary from the given frames.
  @visibleForTesting
  static String summarize(
    String name,
    List<ui.FrameTiming> timings, {
    double? refreshRate,
  }) {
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
    // More than one vsync between two frames means frames were dropped in
    // between (can happen even when neither build nor raster timed out)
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
