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
/// this class reads the result about 30 times a second, once for everyone:
/// each background reads through its own [AudioRhythmReader], so two visible
/// backgrounds both see every beat instead of splitting them.
///
/// Android doesn't use it: the native lyrics background reads the decoded
/// audio of ExoPlayer directly (RhythmTap.kt), without a round trip through
/// Dart. Other platforms have no capture source and use Spotify's beat
/// analysis instead (track_rhythm.dart).
///
/// Capture runs only while someone holds it ([acquire] / [release]); the
/// backgrounds hold it only while the lyrics view is open and visible, a track
/// plays and the setting is on. Releasing stops it after [stopDelay], so a
/// pause or the gap between two tracks doesn't restart the capture.
class AudioRhythm {
  AudioRhythm._();

  static const MethodChannel _channel = MethodChannel(
    'com.flutify/audio_rhythm',
  );

  /// Whether this platform has a capture source.
  static bool get supported =>
      debugSupportedOverride ??
      (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows);

  /// Whether capture can still be tried: supported, and the runner hasn't
  /// reported that it can't start (older Windows, no audio service).
  static bool get available => supported && _available;

  /// For tests: pretend the platform does (or doesn't) have a source.
  @visibleForTesting
  static bool? debugSupportedOverride;

  /// How long capture keeps running after the last holder let go.
  @visibleForTesting
  static Duration stopDelay = const Duration(seconds: 3);

  static int _holders = 0;
  static bool _running = false;
  static bool _available = true;

  /// A start/stop exchange with the runner is in flight; [_sync] then
  /// re-checks the holder count when it finishes instead of racing it.
  static bool _syncing = false;
  static Timer? _stopTimer;

  static Timer? _poller;
  static bool _polling = false;
  static double _energy = 0;
  static bool _live = false;
  static double _beat = 0;

  /// Incremented for every reading that carried a beat.
  static int _beatSerial = 0;

  /// Resets the state between tests.
  @visibleForTesting
  static void debugReset() {
    _holders = 0;
    _running = false;
    _available = true;
    _syncing = false;
    _stopTimer?.cancel();
    _stopTimer = null;
    _poller?.cancel();
    _poller = null;
    _polling = false;
    _energy = 0;
    _live = false;
    _beat = 0;
    _beatSerial = 0;
    stopDelay = const Duration(seconds: 3);
  }

  /// Starts capture for one more holder.
  static void acquire() {
    if (!available) return;
    _holders++;
    _stopTimer?.cancel();
    _stopTimer = null;
    unawaited(_sync());
  }

  /// Releases one holder; capture stops [stopDelay] after the last one.
  static void release() {
    if (!supported || _holders == 0) return;
    _holders--;
    if (_holders > 0) return;
    _stopTimer?.cancel();
    if (stopDelay == Duration.zero) {
      unawaited(_sync());
    } else {
      _stopTimer = Timer(stopDelay, () {
        _stopTimer = null;
        unawaited(_sync());
      });
    }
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
        _syncPoller();
      }
    } on PlatformException {
      _running = false;
      _available = false;
    } on MissingPluginException {
      _running = false;
      _available = false;
    } finally {
      _syncing = false;
      _syncPoller();
    }
  }

  static void _syncPoller() {
    if (_running == (_poller != null)) return;
    _poller?.cancel();
    _poller = null;
    _live = false;
    _energy = 0;
    if (_running) {
      _poller = Timer.periodic(
        const Duration(microseconds: 33333),
        (_) => unawaited(_poll()),
      );
    }
  }

  static Future<void> _poll() async {
    if (_polling) return;
    _polling = true;
    try {
      final values = await _channel.invokeListMethod<Object?>('sample');
      if (!_running || values == null || values.length < 3) return;
      double read(int i) => (values[i] as num?)?.toDouble() ?? 0;
      final beat = read(0);
      if (beat > 0) {
        _beat = beat;
        _beatSerial++;
      }
      _energy = read(1);
      _live = read(2) > 0.5;
    } on PlatformException {
      _live = false;
    } on MissingPluginException {
      _live = false;
    } finally {
      _polling = false;
    }
  }
}

/// One background's view of [AudioRhythm]: every beat once per reader.
class AudioRhythmReader {
  int _seen = AudioRhythm._beatSerial;

  /// The latest reading; [RhythmSample.silent] while capture isn't running.
  RhythmSample read() {
    if (!AudioRhythm._running) return RhythmSample.silent;
    final serial = AudioRhythm._beatSerial;
    final beat = serial != _seen ? AudioRhythm._beat : 0.0;
    _seen = serial;
    return RhythmSample(
      beat: beat,
      energy: AudioRhythm._energy,
      live: AudioRhythm._live,
    );
  }
}

/// Turns rhythm readings into the background's motion, frame by frame. The
/// same numbers as the native Android background (AppleMusicBackgroundPlugin),
/// so both platforms move alike:
///
/// - a beat raises [pulse] over ~90 ms and lets it fall over ~320 ms. On a
///   beat the background swells by [zoom] (8% on a full beat, plus up to 3%
///   in loud passages), lights up by [glow] (the dimming layer lifts by up
///   to a quarter on a full beat, and a little more in loud passages), and
///   the covers swirl ahead ([advance] returns up to about 7x the plain
///   speed on a loud beat, 0.5x at silence). All three rise over a few
///   frames and fall slowly: nothing jumps from one frame to the next, since
///   an instant jump on every beat read as flicker on a phone;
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
  double get zoom => _liveMix * (0.08 * _pulse + 0.03 * _energy);

  /// How much the dimming layer lifts (0 = as usual, 0.37 at most).
  double get glow => _liveMix * (0.25 * _pulse + 0.12 * _energy);

  /// Advances by [dt] with the latest [reading] and returns the flow speed
  /// (1 = the plain random flow).
  double advance(Duration dt, RhythmSample reading) {
    final ms = dt.inMicroseconds / 1000;
    _target *= math.exp(-ms / 320);
    if (reading.live) _target = math.max(_target, reading.beat);
    final rise = _target > _pulse ? math.min(1.0, ms / 90) : 1.0;
    _pulse += (_target - _pulse) * rise;
    final level = reading.live ? reading.energy : 0.0;
    _energy += (level - _energy) * math.min(1, ms / 300);
    final target = reading.live ? 1.0 : 0.0;
    _liveMix += (target - _liveMix) * math.min(1, ms / 350);
    return 1.0 + _liveMix * (-0.5 + 2.2 * _energy + 5.0 * _pulse);
  }

  void reset() {
    _target = 0;
    _pulse = 0;
    _energy = 0;
    _liveMix = 0;
  }
}
