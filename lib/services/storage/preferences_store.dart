import 'key_value_store.dart';

/// Persists UI appearance, interaction preferences, window state, and the
/// proxy password.
class PreferencesStore {
  static const String _keyProxyPassword = 'sp_proxy_password';
  static const String _keyImmersiveScreen = 'ui_immersive_screen';
  static const String _keyImmersivePinned = 'ui_immersive_pinned';
  static const String _keyWatchFeedOnboarding = 'watch_feed_onboarding_shown';
  static const String _keyWatchFeedPivotHint = 'watch_feed_pivot_hint_shown';
  static const String _keyOnboardingDone = 'app_onboarding_done';
  static const String _keyAppearance = 'ui_appearance';
  static const String _keyPreferences = 'app_prefs';
  static const String _keyLastTab = 'ui_last_tab';
  static const String _keyTvTooSlow = 'tv_too_slow';
  static const String _keyWindowBounds = 'ui_window_bounds';
  static const String _keyIconMenuRecents = 'icon_menu_recents';

  final KeyValueStore _prefs;

  PreferencesStore(this._prefs);

  String get proxyPassword => _prefs.getString(_keyProxyPassword) ?? '';
  Future<bool> setProxyPassword(String value) =>
      _prefs.setString(_keyProxyPassword, value);

  bool get immersiveScreenFullscreen =>
      _prefs.getBool(_keyImmersiveScreen) ?? false;
  Future<bool> setImmersiveScreenFullscreen(bool value) =>
      _prefs.setBool(_keyImmersiveScreen, value);

  bool get watchFeedOnboardingShown =>
      _prefs.getBool(_keyWatchFeedOnboarding) ?? false;
  Future<bool> setWatchFeedOnboardingShown(bool value) =>
      _prefs.setBool(_keyWatchFeedOnboarding, value);

  bool get watchFeedPivotHintShown =>
      _prefs.getBool(_keyWatchFeedPivotHint) ?? false;
  Future<bool> setWatchFeedPivotHintShown(bool value) =>
      _prefs.setBool(_keyWatchFeedPivotHint, value);

  /// Onboarding has been completed (or skipped) once: it no longer pops up
  /// automatically after sign-in, but can still be reopened from the
  /// Settings "Startup" section.
  bool get onboardingDone => _prefs.getBool(_keyOnboardingDone) ?? false;
  Future<bool> setOnboardingDone(bool value) =>
      _prefs.setBool(_keyOnboardingDone, value);

  bool get immersivePinned => _prefs.getBool(_keyImmersivePinned) ?? false;
  Future<bool> setImmersivePinned(bool value) =>
      _prefs.setBool(_keyImmersivePinned, value);

  String get appearanceJson => _prefs.getString(_keyAppearance) ?? '';
  Future<bool> setAppearanceJson(String value) =>
      _prefs.setString(_keyAppearance, value);

  String get preferencesJson => _prefs.getString(_keyPreferences) ?? '';
  Future<bool> setPreferencesJson(String value) =>
      _prefs.setString(_keyPreferences, value);

  int get lastTab => _prefs.getInt(_keyLastTab) ?? 0;
  Future<bool> setLastTab(int value) => _prefs.setInt(_keyLastTab, value);

  /// This TV was found to be too slow for the full interface.
  bool get tvTooSlow => _prefs.getBool(_keyTvTooSlow) ?? false;
  Future<bool> setTvTooSlow(bool value) => _prefs.setBool(_keyTvTooSlow, value);

  String get windowBoundsJson => _prefs.getString(_keyWindowBounds) ?? '';
  Future<bool> setWindowBoundsJson(String value) =>
      _prefs.setString(_keyWindowBounds, value);

  /// Recently played sources in the app icon's menu, with the account they
  /// belong to (see IconMenu).
  String get iconMenuRecentsJson => _prefs.getString(_keyIconMenuRecents) ?? '';
  Future<bool> setIconMenuRecentsJson(String value) => value.isEmpty
      ? _prefs.remove(_keyIconMenuRecents)
      : _prefs.setString(_keyIconMenuRecents, value);
}
