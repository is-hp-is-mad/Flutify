import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// One reading of the playing music's rhythm.
@immutable
class RhythmSample {
  /// Strongest beat heard since the previous reading: 0 for none, otherwise
  /// 0.45..1.
  final double beat;

  /// Loudness relative to the recent peak, 0..1.
  final double energy;

  /// Music is playing and being analysed right now.
  final bool live;

  const RhythmSample({
    required this.beat,
    required this.energy,
    required this.live,
  });

  static const RhythmSample silent = RhythmSample(
    beat: 0,
    energy: 0,
    live: false,
  );
}

/// Desktop source of [RhythmSample]s for the lyrics background (Windows).
///
/// DRM tracks play in WebView2, where protected media routed through WebAudio
/// comes out silent, so the page can't measure the music. The runner instead
/// records what Flutify itself plays (process loopback, Windows 10 2004 or
/// later; windows/runner/audio_rhythm.cpp) and runs the beat analysis there;
/// this class only reads the result about 30 times a second.
///
/// Android doesn't use it: the native lyrics background reads the decoded
/// audio of ExoPlayer directly (RhythmTap.kt), without a round trip through
/// Dart. Other platforms have no source and keep the random flow.
///
/// Capture runs only while someone holds it ([acquire] / [release]); the
/// backgrounds hold it only while the lyrics view is open, playing and the
/// setting is on.
class AudioRhythm {
  AudioRhythm._();

  static const MethodChannel _channel = MethodChannel(
    'com.flutify/audio_rhythm',
  );

  /// Whether this platform has a capture source.
  static bool get supported =>
      debugSupportedOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);

  /// For tests: pretend the platform does (or doesn't) have a source.
  @visibleForTesting
  static bool? debugSupportedOverride;

  static int _holders = 0;
  static bool _running = false;

  /// Cleared once the runner reports that capture can't start (older Windows,
  /// no audio service), so later calls don't retry every time.
  static bool _available = true;

  /// A start/stop exchange with the runner is in flight; [_sync] then
  /// re-checks the holder count when it finishes instead of racing it.
  static bool _syncing = false;

  /// Resets the state between tests.
  @visibleForTesting
  static void debugReset() {
    _holders = 0;
    _running = false;
    _available = true;
    _syncing = false;
  }

  /// Starts capture for one more holder.
  static void acquire() {
    if (!supported || !_available) return;
    _holders++;
    unawaited(_sync());
  }

  /// Releases one holder; capture stops when none is left.
  static void release() {
    if (!supported || _holders == 0) return;
    _holders--;
    unawaited(_sync());
  }

  static Future<void> _sync() async {
    if (_syncing) return;
    _syncing = true;
    try {
      while (true) {
        final want = _holders > 0 && _available;
        if (want == _running) return;
        if (want) {
          final ok = await _channel.invokeMethod<bool>('start') ?? false;
          _running = ok;
          if (!ok) _available = false;
        } else {
          _running = false;
          await _channel.invokeMethod<void>('stop');
        }
      }
    } on PlatformException {
      _running = false;
      _available = false;
    } on MissingPluginException {
      _running = false;
      _available = false;
    } finally {
      _syncing = false;
    }
  }

  /// The latest reading; [RhythmSample.silent] while capture isn't running.
  static Future<RhythmSample> sample() async {
    if (!_running) return RhythmSample.silent;
    try {
      final values = await _channel.invokeListMethod<Object?>('sample');
      if (values == null || values.length < 3) return RhythmSample.silent;
      double read(int i) => (values[i] as num?)?.toDouble() ?? 0;
      return RhythmSample(beat: read(0), energy: read(1), live: read(2) > 0.5);
    } on PlatformException {
      return RhythmSample.silent;
    } on MissingPluginException {
      return RhythmSample.silent;
    }
  }
}

/// Turns rhythm readings into the background's motion, frame by frame. The
/// same numbers as the native Android background (AppleMusicBackgroundPlugin),
/// so both platforms move alike:
///
/// - a beat raises [pulse] over ~70 ms and lets it fall over ~300 ms; the
///   background swells by [zoom] (3.5% on a full beat, plus up to 2% in loud
///   passages). Nothing jumps or flashes from one frame to the next: an
///   instant jump on every beat read as flicker on a phone;
/// - [advance] returns the flow speed: louder passages turn the covers
///   faster, quiet ones slower (0.6x at silence, about 2.4x on a loud beat);
/// - [liveMix] eases in and out over ~350 ms when music starts or pauses, so
///   switching between the beat and the plain random flow never jumps.
class RhythmFollower {
  double _target = 0;
  double _pulse = 0;
  double _energy = 0;
  double _liveMix = 0;

  /// The beat pulse as drawn (already weighted by [liveMix]), 0..1.
  double get pulse => _pulse * _liveMix;

  /// How much the rhythm drives the motion right now, 0..1.
  double get liveMix => _liveMix;

  /// Extra zoom of the background (0 = none).
  double get zoom => _liveMix * (0.035 * _pulse + 0.02 * _energy);

  /// Advances by [dt] with the latest [reading] and returns the flow speed
  /// (1 = the plain random flow).
  double advance(Duration dt, RhythmSample reading) {
    final ms = dt.inMicroseconds / 1000;
    _target *= math.exp(-ms / 300);
    if (reading.live) _target = math.max(_target, reading.beat);
    final rise = _target > _pulse ? math.min(1.0, ms / 70) : 1.0;
    _pulse += (_target - _pulse) * rise;
    final level = reading.live ? reading.energy : 0.0;
    _energy += (level - _energy) * math.min(1, ms / 300);
    final target = reading.live ? 1.0 : 0.0;
    _liveMix += (target - _liveMix) * math.min(1, ms / 350);
    return 1.0 + _liveMix * (-0.4 + 2.0 * _energy + 0.8 * _pulse);
  }

  void reset() {
    _target = 0;
    _pulse = 0;
    _energy = 0;
    _liveMix = 0;
  }
}
