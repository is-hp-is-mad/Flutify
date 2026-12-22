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
  /// How much the two overlaid covers grow around their own centers.
  final double swell;

  /// How open each of the [RhythmFollower.lightCount] lights is, 0..1.
  final List<double> lights;

  const RhythmLook({required this.swell, required this.lights});

  /// The plain flow.
  static const RhythmLook still = RhythmLook(swell: 0, lights: [0, 0, 0]);
}

/// Turns rhythm readings into the background's motion, frame by frame. The
/// same numbers as the native Android background (AppleMusicBackgroundPlugin),
/// so both platforms move alike.
///
/// What makes a beat look like flicker is the whole picture getting brighter
/// and darker again. So here nothing goes on and off: a soft glow in one of
/// the cover's colors ([RhythmLook.lights]) moves on to the next of three
/// places with every beat. The next place opens while the last one closes, so
/// each place changes clearly and the picture as a whole keeps its brightness.
///
/// - A place opens over [_rise], slow at both ends. The readings run ahead of
///   the sound ([beatLead]), so it stands open right on the beat.
/// - It stays open until the next beat, and closes over most of a beat then:
///   slow songs move slowly, fast ones never pile up.
/// - Strong beats and loud passages open further than weak and quiet ones,
///   and very fast songs a little less.
/// - With no beat for a while the last glow sinks to a rest.
class RhythmFollower {
  static const int lightCount = 3;

  /// How far ahead of the sound beats are handed out: most of the rise plus
  /// the way through the frame pipeline.
  static const Duration beatLead = Duration(milliseconds: 140);

  static const double _rise = 200;

  /// Readings closer together than this are one beat (the second one makes it
  /// stronger).
  static const double _sameBeat = 200;

  final List<_Glow> _lights = [for (var i = 0; i < lightCount; i++) _Glow()];
  int _light = lightCount - 1;
  double _sinceBeat = double.infinity;
  bool _resting = true;

  /// Usual time between beats, in milliseconds.
  double _period = 600;

  /// The push a beat gives the covers.
  double _pulse = 0;
  double _energy = 0;
  double _liveMix = 0;

  /// How much the rhythm drives the motion right now, 0..1. Eases in and out
  /// when music starts or pauses, so nothing jumps.
  double get liveMix => _liveMix;

  RhythmLook get look => RhythmLook(
    swell: _liveMix * 0.04 * _pulse,
    lights: [for (final light in _lights) _liveMix * light.value],
  );

  /// Advances by [dt] with the latest [reading] and returns the flow speed
  /// (1 = the plain random flow).
  double advance(Duration dt, RhythmSample reading) {
    final ms = dt.inMicroseconds / 1000;
    _sinceBeat += ms;
    final level = reading.live ? reading.energy : 0.0;
    _energy += (level - _energy) * math.min(1, ms / 600);
    if (reading.live && reading.beat > 0) {
      _hit(reading.beat);
    } else if (!_resting && _sinceBeat > 2 * _period) {
      _resting = true;
      _lights[_light].glide(0.4 * _lights[_light].target, 1200);
    }
    for (final light in _lights) {
      light.advance(ms);
    }
    final push =
        _lights[_light].value * math.exp(-_sinceBeat / (0.5 * _period));
    _pulse += (push - _pulse) * math.min(1, ms / 70);
    final target = reading.live ? 1.0 : 0.0;
    _liveMix += (target - _liveMix) * math.min(1, ms / 450);
    return 1.0 + _liveMix * (-0.4 + 1.2 * _energy + 2.0 * _pulse);
  }

  void _hit(double beat) {
    final next = _sinceBeat > _sameBeat;
    if (next) {
      // A longer gap is a break in the music, not its tempo.
      if (_sinceBeat < 1500) _period += (_sinceBeat - _period) * 0.35;
      _sinceBeat = 0;
      _light = (_light + 1) % lightCount;
      _resting = false;
    }
    final amount =
        (0.22 + 0.88 * beat) *
        (0.55 + 0.45 * _energy) *
        (0.78 + 0.22 * _Glow.ease((_period - 300) / 300));
    if (next || amount > _lights[_light].target) {
      final rise = math.min(_rise, 0.42 * _period);
      _lights[_light].glide(
        math.min(1, amount),
        math.max(80, rise - _sinceBeat),
      );
    }
    if (!next) return;
    for (var i = 0; i < lightCount; i++) {
      if (i != _light) _lights[i].glide(0.12 * amount, 0.7 * _period);
    }
  }

  void reset() {
    for (final light in _lights) {
      light.reset();
    }
    _light = lightCount - 1;
    _sinceBeat = double.infinity;
    _resting = true;
    _period = 600;
    _pulse = 0;
    _energy = 0;
    _liveMix = 0;
  }
}

/// One light: glides from where it is to [target], slow at both ends.
class _Glow {
  double value = 0;
  double target = 0;
  double _from = 0;
  double _time = 0;
  double _duration = 1;

  void glide(double to, double duration) {
    _from = value;
    target = to;
    _time = 0;
    _duration = duration;
  }

  void advance(double ms) {
    _time += ms;
    value = _from + (target - _from) * ease(_time / _duration);
  }

  void reset() => value = target = _from = 0;

  static double ease(double x) {
    final t = x.clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }
}
