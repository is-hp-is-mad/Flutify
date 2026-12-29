import 'package:flutter/foundation.dart';

/// Splits the time from picking a track to its first sound into steps, as one
/// line in the diagnostic log:
/// `` `[起播] 1830 ms：出口检测 +0，曲目信息 +610，…` ``.
///
/// Steps are only taken from the track being started, so the background
/// prefetch of the next one doesn't show up here.
class PlaybackStartTrace {
  PlaybackStartTrace._(this._trackId);

  static PlaybackStartTrace? _current;

  final String _trackId;
  final Stopwatch _watch = Stopwatch()..start();
  final List<String> _steps = [];
  int _last = 0;

  /// Starts over for [trackId]. A pick that went through the Connect server
  /// first keeps its start: the wait for the answer is part of the time.
  static void begin(String trackId) {
    if (_current?._trackId == trackId) {
      mark(trackId, '开始加载');
      return;
    }
    _current = PlaybackStartTrace._(trackId);
  }

  static void mark(String trackId, String step) {
    final trace = _current;
    if (trace == null || trace._trackId != trackId) return;
    final now = trace._watch.elapsedMilliseconds;
    trace._steps.add('$step +${now - trace._last}');
    trace._last = now;
  }

  /// The track is heard ([step] says how that was noticed), or gave up.
  static void end(String trackId, String step) {
    if (_current?._trackId != trackId) return;
    mark(trackId, step);
    final trace = _current!;
    _current = null;
    debugPrint('[起播] ${trace._last} ms：${trace._steps.join('，')}');
  }
}
