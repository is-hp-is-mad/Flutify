import 'key_value_store.dart';

/// Player behavior preferences (volume, gain, volume normalization, crossfade,
/// pause after failure, autoplay, smart previous).
class PlaybackPrefsStore {
  static const String _keyVolume = 'sp_volume';
  static const String _keyPauseAfterFailures = 'play_pause_after_failures';
  static const String _keyAutoplay = 'play_autoplay';
  static const String _keyNormalize = 'play_normalize';
  static const String _keyGainEnabled = 'play_gain_enabled';
  static const String _keyGainDb = 'play_gain_db';
  static const String _keyFadeSeconds = 'play_fade_seconds';
  static const String _keySmartPrevious = 'play_smart_previous';

  final KeyValueStore _prefs;

  PlaybackPrefsStore(this._prefs);

  double get volume => _prefs.getDouble(_keyVolume) ?? 0.8;
  Future<bool> setVolume(double value) => _prefs.setDouble(_keyVolume, value);

  bool get pauseAfterFailures => _prefs.getBool(_keyPauseAfterFailures) ?? true;
  Future<bool> setPauseAfterFailures(bool value) =>
      _prefs.setBool(_keyPauseAfterFailures, value);

  bool get autoplay => _prefs.getBool(_keyAutoplay) ?? true;
  Future<bool> setAutoplay(bool value) => _prefs.setBool(_keyAutoplay, value);

  bool get normalizeVolume => _prefs.getBool(_keyNormalize) ?? false;
  Future<bool> setNormalizeVolume(bool value) =>
      _prefs.setBool(_keyNormalize, value);

  bool get volumeGainEnabled => _prefs.getBool(_keyGainEnabled) ?? false;
  Future<bool> setVolumeGainEnabled(bool value) =>
      _prefs.setBool(_keyGainEnabled, value);

  /// Overall output gain in dB (0 = unchanged, negative = quieter). Applies
  /// only while [volumeGainEnabled]. Starts below 0 so that switching it on is
  /// heard right away.
  int get volumeGainDb => _prefs.getInt(_keyGainDb) ?? -10;
  Future<bool> setVolumeGainDb(int value) => _prefs.setInt(_keyGainDb, value);

  int get fadeSeconds => _prefs.getInt(_keyFadeSeconds) ?? 0;
  Future<bool> setFadeSeconds(int value) =>
      _prefs.setInt(_keyFadeSeconds, value);

  bool get smartPrevious => _prefs.getBool(_keySmartPrevious) ?? false;
  Future<bool> setSmartPrevious(bool value) =>
      _prefs.setBool(_keySmartPrevious, value);
}
