import 'package:flutter/foundation.dart';

import '../models/app_preferences.dart';
import '../services/backup/backup_ports.dart';
import '../services/storage/preferences_store.dart';

/// Single source of truth for UI preferences (language / lyrics style /
/// start page / window memory / Connect).
///
/// Changes take effect immediately and are persisted; subscribers use
/// `context.select` to read only the fields they care about. Immersive lyrics
/// "fill the whole screen" keeps its earlier standalone storage key; this
/// class only bridges reads and writes to it.
class PreferencesProvider extends ChangeNotifier
    implements BackupPreferencesPort {
  final PreferencesStore _storage;
  AppPreferences _prefs;

  PreferencesProvider(this._storage)
    : _prefs = AppPreferences.decode(_storage.preferencesJson);

  @override
  AppPreferences get prefs => _prefs;

  void update(AppPreferences next) {
    if (next == _prefs) return;
    _prefs = next;
    _storage.setPreferencesJson(next.encode());
    notifyListeners();
  }

  /// Whether immersive lyrics enter system fullscreen by default (when off,
  /// they only fill the window).
  bool get immersiveScreen => _storage.immersiveScreenFullscreen;

  void setImmersiveScreen(bool value) {
    if (value == immersiveScreen) return;
    _storage.setImmersiveScreenFullscreen(value);
    notifyListeners();
  }

  /// One-time onboarding for the discovery feed (bridges a standalone storage
  /// key; see StorageService).
  bool get watchFeedOnboardingShown => _storage.watchFeedOnboardingShown;

  void setWatchFeedOnboardingShown(bool value) {
    if (value == watchFeedOnboardingShown) return;
    _storage.setWatchFeedOnboardingShown(value);
    notifyListeners();
  }

  bool get watchFeedPivotHintShown => _storage.watchFeedPivotHintShown;

  void setWatchFeedPivotHintShown(bool value) {
    if (value == watchFeedPivotHintShown) return;
    _storage.setWatchFeedPivotHintShown(value);
    notifyListeners();
  }

  /// Whether the intro onboarding has been completed or skipped (bridges a
  /// standalone storage key; see PreferencesStore).
  bool get onboardingDone => _storage.onboardingDone;

  void setOnboardingDone(bool value) {
    if (value == onboardingDone) return;
    _storage.setOnboardingDone(value);
    notifyListeners();
  }
}
