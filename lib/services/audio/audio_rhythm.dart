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
/// this class reads the result about 60 times a second, once for everyone:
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
      // Twice per background frame, so a beat waits less for the next one.
      _poller = Timer.periodic(
        const Duration(microseconds: 16667),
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

/// What one frame of the lyrics background looks like with the rhythm; the
/// painter turns it into motion and light.
@immutable
class RhythmLook {
  /// Extra zoom of the whole background (0 = none).
  final double zoom;

  /// How much the two overlaid covers grow around their own centers.
  final double swell;

  /// How much the dimming layer lifts; slightly negative between beats, so
  /// that the next one stands out.
  final double lift;

  /// Brightness of each of the [RhythmFollower.lightCount] lights, 0..1.
  final List<double> lights;

  const RhythmLook({
    required this.zoom,
    required this.swell,
    required this.lift,
    required this.lights,
  });

  /// The plain flow.
  static const RhythmLook still = RhythmLook(
    zoom: 0,
    swell: 0,
    lift: 0,
    lights: [0, 0, 0],
  );
}

/// Turns rhythm readings into the background's motion, frame by frame. The
/// same numbers as the native Android background (AppleMusicBackgroundPlugin),
/// so both platforms move alike.
///
/// The background is blurred so much that zooming and turning alone hardly
/// show, and brightening all of it at once looks like flicker long before it
/// looks like a beat. So each beat lights up one place: a glow in the cover's
/// colors ([RhythmLook.lights]), at the next of three places every time. The
/// rest moves along with it: the covers swell and swirl ahead, the dimming
/// lifts a little. All of it stays gentle: on a phone, about twice these
/// amounts still read as flicker, even though they were on the beat.
///
/// A beat rises over [_rise] (four frames, never a jump) and falls slowly.
/// The readings run about that much ahead of the sound ([beatLead]), so the
/// brightest moment falls on the beat instead of after it.
class RhythmFollower {
  static const int lightCount = 3;

  /// How far ahead of the sound beats are handed out: the rise plus the way
  /// through the frame pipeline, about.
  static const Duration beatLead = Duration(milliseconds: 100);

  static const double _rise = 120;
  static const double _fall = 300;
  static const double _lightFall = 450;

  /// Readings closer together than this are one beat (the second one makes it
  /// stronger).
  static const double _sameBeat = 200;

  final _Envelope _beat = _Envelope(_fall);
  final List<_Envelope> _lights = [
    for (var i = 0; i < lightCount; i++) _Envelope(_lightFall),
  ];
  int _light = lightCount - 1;
  double _sinceBeat = double.infinity;
  double _energy = 0;
  double _liveMix = 0;

  /// The beat pulse as drawn (already weighted by [liveMix]), 0..1.
  double get pulse => _beat.value * _liveMix;

  /// How much the rhythm drives the motion right now, 0..1. Eases over
  /// ~350 ms when music starts or pauses, so nothing jumps.
  double get liveMix => _liveMix;

  RhythmLook get look => RhythmLook(
    zoom: _liveMix * 0.03 * _beat.value,
    swell: _liveMix * 0.06 * _beat.value,
    lift: _liveMix * (-0.02 + 0.10 * _beat.value),
    lights: [
      for (final light in _lights)
        _liveMix * math.min(1, light.value + 0.10 * _energy),
    ],
  );

  /// Advances by [dt] with the latest [reading] and returns the flow speed
  /// (1 = the plain random flow).
  double advance(Duration dt, RhythmSample reading) {
    final ms = dt.inMicroseconds / 1000;
    _sinceBeat += ms;
    if (reading.live && reading.beat > 0) {
      if (_sinceBeat > _sameBeat) {
        _light = (_light + 1) % lightCount;
        _sinceBeat = 0;
      }
      // Weak beats are beats too: 0.45..1 becomes 0.64..1.
      final strength = 0.35 + 0.65 * reading.beat;
      _beat.hit(strength);
      _lights[_light].hit(strength);
    }
    _beat.advance(ms, _rise);
    for (final light in _lights) {
      light.advance(ms, _rise);
    }
    final level = reading.live ? reading.energy : 0.0;
    _energy += (level - _energy) * math.min(1, ms / 300);
    final target = reading.live ? 1.0 : 0.0;
    _liveMix += (target - _liveMix) * math.min(1, ms / 350);
    return 1.0 + _liveMix * (-0.4 + 1.6 * _energy + 2.5 * _beat.value);
  }

  void reset() {
    _beat.reset();
    for (final light in _lights) {
      light.reset();
    }
    _light = lightCount - 1;
    _sinceBeat = double.infinity;
    _energy = 0;
    _liveMix = 0;
  }
}

/// Rises steadily to the strength of a hit, then falls off exponentially.
class _Envelope {
  final double fall;
  double value = 0;
  double _target = 0;

  _Envelope(this.fall);

  void hit(double strength) {
    if (strength > value) _target = math.max(_target, strength);
  }

  void advance(double ms, double rise) {
    if (_target > value) {
      value = math.min(_target, value + ms / rise);
      if (value >= _target) _target = 0;
    } else {
      _target = 0;
      value *= math.exp(-ms / fall);
    }
  }

  void reset() {
    value = 0;
    _target = 0;
  }
}
