import 'dart:math';

import '../audio/audio_engine.dart';
import '../protocol/audio_normalization.dart';
import '../storage/playback_prefs_store.dart';

/// Controller for player volume, mute memory, overall gain, loudness
/// normalization (ReplayGain) and square-curve fades.
class PlaybackVolumeController {
  static const int maxFadeSeconds = 12;

  /// Range of the overall gain in dB. The players can't go above their full
  /// volume, so the gain only attenuates.
  static const int minGainDb = -30;
  static const int maxGainDb = 0;

  final AudioEngine _audio;
  final PlaybackPrefsStore _storage;

  double _volume;
  double _volumeBeforeMute;
  bool _normalize;
  int _fadeSeconds;
  bool _gainEnabled;
  int _gainDb;
  AudioNormalization? _normalization;
  double _fadeFactor = 1.0;
  double _appliedVolume = -1.0;

  PlaybackVolumeController(this._audio, this._storage)
    : _volume = _storage.volume,
      _volumeBeforeMute = _storage.volume > 0 ? _storage.volume : 0.8,
      _normalize = _storage.normalizeVolume,
      _fadeSeconds = _storage.fadeSeconds.clamp(0, maxFadeSeconds),
      _gainEnabled = _storage.volumeGainEnabled,
      _gainDb = _storage.volumeGainDb.clamp(minGainDb, maxGainDb);

  double get volume => _volume;
  bool get normalizeVolume => _normalize;
  int get fadeSeconds => _fadeSeconds;
  bool get gainEnabled => _gainEnabled;
  int get gainDb => _gainDb;

  /// Multiplier for [gainDb] (0 dB = 1); 1 while the gain is switched off.
  double get gainFactor =>
      _gainEnabled ? pow(10, _gainDb / 20).toDouble() : 1.0;

  void setNormalization(AudioNormalization? normalization) {
    _normalization = normalization;
  }

  void resetTrackGain() {
    _normalization = null;
    _fadeFactor = 1.0;
    apply();
  }

  void setVolume(double value, {bool persist = false}) {
    _volume = value.clamp(0.0, 1.0);
    if (_volume > 0) _volumeBeforeMute = _volume;
    apply();
    if (persist) _storage.setVolume(_volume);
  }

  bool setNormalizeVolume(bool value) {
    if (value == _normalize) return false;
    _normalize = value;
    _storage.setNormalizeVolume(value);
    apply();
    return true;
  }

  bool setGainEnabled(bool value) {
    if (value == _gainEnabled) return false;
    _gainEnabled = value;
    _storage.setVolumeGainEnabled(value);
    apply();
    return true;
  }

  /// [persist] is false while the slider is being dragged. Returns whether the
  /// gain changed.
  bool setGainDb(int value, {bool persist = true}) {
    final next = value.clamp(minGainDb, maxGainDb);
    if (persist) _storage.setVolumeGainDb(next);
    if (next == _gainDb) return false;
    _gainDb = next;
    apply();
    return true;
  }

  bool setFadeSeconds(
    int value, {
    required Duration position,
    required Duration duration,
  }) {
    final next = value.clamp(0, maxFadeSeconds);
    if (next == _fadeSeconds) return false;
    _fadeSeconds = next;
    _storage.setFadeSeconds(next);
    updateFade(position, duration);
    return true;
  }

  double mutedOrRestoredVolume() => _volume > 0 ? 0.0 : _volumeBeforeMute;

  void apply() {
    final gain = _normalize ? (_normalization?.volumeFactor ?? 1.0) : 1.0;
    final overall = gainFactor;
    final effective = (_volume * gain * overall * _fadeFactor).clamp(0.0, 1.0);
    if (effective == _appliedVolume) return;
    // Skip inaudible steps. The threshold shrinks with the gain, and silence
    // is always sent: with a low gain the whole range is only a few hundredths
    // wide, and muting must not be mistaken for a tiny step.
    if (effective > 0 &&
        (effective - _appliedVolume).abs() < 0.002 * overall) {
      return;
    }
    _appliedVolume = effective;
    _audio.setVolume(effective);
  }

  void updateFade(Duration position, Duration duration) {
    var factor = 1.0;
    if (_fadeSeconds > 0) {
      final fadeMs = _fadeSeconds * 1000;
      final posMs = position.inMilliseconds;
      final durMs = duration.inMilliseconds;
      final fadeInMs = (fadeMs / 2).clamp(500.0, 3000.0);
      if (posMs < fadeInMs) factor = posMs / fadeInMs;
      if (durMs > fadeMs * 2) factor = min(factor, (durMs - posMs) / fadeMs);
      factor = factor.clamp(0.0, 1.0);
      factor *= factor;
    }
    if (factor == _fadeFactor) return;
    _fadeFactor = factor;
    apply();
  }
}
