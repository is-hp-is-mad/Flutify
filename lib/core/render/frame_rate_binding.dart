import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'ui_scale.dart';

/// The app's binding: a window-wide frame rate cap (settings "Frame rate cap"),
/// and the interface size through [UiScaleBinding].
///
/// Every repaint ends up asking the engine for a vsync via [scheduleFrame];
/// this delays the request according to the cap: when less than one interval
/// has passed since the last frame, a timer waits until "interval - half a
/// display frame" before requesting, so the following vsync lands near the
/// interval on average. Animations and scrolling advance by frame timestamps,
/// so their speed is unchanged and only fewer frames are produced; when the
/// cap is at or above the display refresh rate it does not intervene at all.
class FrameRateBinding extends WidgetsFlutterBinding with UiScaleBinding {
  static FrameRateBinding ensureInitialized() {
    if (_instance == null) FrameRateBinding();
    return _instance!;
  }

  static FrameRateBinding? _instance;

  /// Returns null when the binding is not this class (e.g. in tests).
  static FrameRateBinding? get maybeInstance => _instance;

  @override
  void initInstances() {
    super.initInstances();
    _instance = this;
  }

  @override
  BinaryMessenger createBinaryMessenger() =>
      UiScaleMessenger(super.createBinaryMessenger());

  final Stopwatch _clock = Stopwatch()..start();
  Duration _lastFrameAt = Duration.zero;
  Timer? _deferred;
  int _limit = 0;

  /// Frame rate cap (fps); 0 = follow the display.
  int get frameRateLimit => _limit;
  set frameRateLimit(int value) {
    if (value == _limit) return;
    _limit = value;
    // On a setting change, release any pending request right away; the new
    // interval applies from the next frame
    if (_deferred != null) {
      _deferred!.cancel();
      _deferred = null;
      super.scheduleFrame();
    }
  }

  /// Display refresh rate; treated as 60 on platforms that report 0.
  double get _displayHz {
    final displays = platformDispatcher.displays;
    final hz = displays.isEmpty ? 0.0 : displays.first.refreshRate;
    return hz > 1 ? hz : 60;
  }

  /// Effective minimum frame interval; null when uncapped or when the cap is
  /// at or above the display refresh rate.
  Duration? get _interval {
    if (_limit <= 0 || _limit >= _displayHz - 0.5) return null;
    return Duration(microseconds: 1000000 ~/ _limit);
  }

  @override
  void handleBeginFrame(Duration? rawTimeStamp) {
    _lastFrameAt = _clock.elapsed;
    super.handleBeginFrame(rawTimeStamp);
  }

  @override
  void scheduleFrame() {
    final interval = _interval;
    if (interval == null || hasScheduledFrame || !framesEnabled) {
      super.scheduleFrame();
      return;
    }
    if (_deferred != null) return;
    final vsyncLead = Duration(microseconds: 500000 ~/ _displayHz);
    final wait = interval - (_clock.elapsed - _lastFrameAt) - vsyncLead;
    if (wait <= Duration.zero) {
      super.scheduleFrame();
      return;
    }
    _deferred = Timer(wait, () {
      _deferred = null;
      super.scheduleFrame();
    });
  }
}
