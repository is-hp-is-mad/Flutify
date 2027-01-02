import 'dart:async';
import 'dart:ui' show FrameTiming;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'tv_mode.dart';

/// What the system says about a TV or TV box.
@immutable
class TvHardware {
  /// Android's own verdict on devices with very little memory.
  final bool lowRam;

  /// All of its memory, in MB; 0 when unknown.
  final int memoryMb;
  final int cores;

  /// Runs 64-bit apps. Many boxes have a 64-bit chip and a 32-bit system.
  final bool is64Bit;

  const TvHardware({
    this.lowRam = false,
    this.memoryMb = 0,
    this.cores = 0,
    this.is64Bit = true,
  });

  factory TvHardware.fromMap(Map<Object?, Object?> map) => TvHardware(
    lowRam: map['lowRam'] == true,
    memoryMb: map['memoryMb'] is int ? map['memoryMb']! as int : 0,
    cores: map['cores'] is int ? map['cores']! as int : 0,
    is64Bit: map['is64Bit'] != false,
  );

  /// Too slow for everything at once. A device sold with 2 GB reports about
  /// 1900 MB, one with 1.5 GB about 1400.
  bool get isWeak =>
      lowRam ||
      (memoryMb > 0 && memoryMb < 1700) ||
      (cores > 0 && cores < 4) ||
      (!is64Bit && memoryMb < 2600);
}

/// Decides by itself whether a TV needs the low performance mode: by what is
/// in it, and, where that looks fine, by how long frames really take.
///
/// It only ever turns the mode on, and remembers that it did: the interface
/// doesn't go back and forth while it is used.
abstract final class TvPerformance {
  static final ValueNotifier<bool> _weak = ValueNotifier(false);

  /// The verdict. What is in use also depends on the setting, see [isLow].
  static ValueListenable<bool> get weak => _weak;

  /// Whether the low performance mode is on. Kept up to date by
  /// `AppearanceProvider`.
  static bool isLow = false;

  /// Called when the frames turned out to be too slow.
  static VoidCallback? onTooSlow;
  static bool _started = false;

  /// [knownSlow]: it was found to be too slow before.
  static Future<void> detect({required bool knownSlow}) async {
    if (_started || !TvMode.isActive) return;
    _started = true;
    if (knownSlow) {
      _weak.value = true;
      return;
    }
    try {
      final map = await const MethodChannel('flutify/tv')
          .invokeMethod<Map<Object?, Object?>>('hardware')
          .timeout(const Duration(seconds: 2));
      if (map != null) {
        final hardware = TvHardware.fromMap(map);
        debugPrint(
          '[TV] 内存 ${hardware.memoryMb} MB，${hardware.cores} 核，'
          '${hardware.is64Bit ? '64' : '32'} 位，'
          '低内存设备 ${hardware.lowRam}，低性能模式 ${hardware.isWeak}',
        );
        if (hardware.isWeak) {
          _weak.value = true;
          return;
        }
      }
    } catch (e) {
      debugPrint('[TV] 没问到硬件信息: $e');
    }
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  static final FrameJudge _judge = FrameJudge();

  static void _onTimings(List<FrameTiming> timings) {
    // Debug builds are slow anywhere
    if (kDebugMode || isLow) return;
    for (final timing in timings) {
      if (!_judge.add(timing.buildDuration, timing.rasterDuration)) continue;
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
      if (_judge.tooSlow) {
        debugPrint('[TV] 画面跟不上，打开低性能模式');
        _weak.value = true;
        onTooSlow?.call();
      }
      return;
    }
  }

  @visibleForTesting
  static void debugReset({bool weak = false}) {
    _started = false;
    isLow = false;
    onTooSlow = null;
    _weak.value = weak;
  }
}

/// Looks at how long frames take, over a longer stretch of real use: the
/// first ones after starting and single slow ones say nothing.
@visibleForTesting
class FrameJudge {
  static const int _skip = 90;
  static const int _count = 400;
  static const Duration _slow = Duration(milliseconds: 34);

  int _seen = 0;
  int _slowOnes = 0;

  /// Returns whether there is a verdict now.
  bool add(Duration build, Duration raster) {
    _seen++;
    if (_seen <= _skip) return false;
    // Building and drawing run side by side: the slower one counts
    if (build > _slow || raster > _slow) _slowOnes++;
    return _seen >= _skip + _count;
  }

  /// A third of the frames came at less than 30 per second.
  bool get tooSlow => _slowOnes * 3 > _count;
}
