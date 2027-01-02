import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/platform/tv_mode.dart';
import '../core/platform/tv_performance.dart';
import '../models/appearance.dart';
import '../services/storage/preferences_store.dart';
import '../theme/accent_colors.dart';
import '../theme/md3e_theme.dart';

/// Appearance settings: theme mode, accent color, dynamic color, glass, pure
/// black, font size, corners, reduced motion, increased contrast.
///
/// - Changes notify immediately (live preview in the UI), and writes to
///   storage are debounced by 300ms (dragging a slider does not write to disk
///   every frame);
/// - the cover color for dynamic color is written by `DynamicAccentSync` via
///   [setArtworkColor] and ignored when dynamic color is off.
class AppearanceProvider extends ChangeNotifier {
  final PreferencesStore _prefs;

  AppearanceSettings _settings = AppearanceSettings.defaults;
  Color? _artworkAccent;
  Timer? _saveTimer;

  AppearanceProvider(this._prefs) {
    final raw = _prefs.appearanceJson;
    if (raw.isNotEmpty) {
      try {
        final json = jsonDecode(raw);
        if (json is Map<String, dynamic>) {
          _settings = AppearanceSettings.fromJson(json);
        }
      } catch (_) {
        // Stored data is corrupted: keep the default appearance
      }
    }
    if (TvMode.possible) {
      TvMode.active.addListener(_onTv);
      TvPerformance.weak.addListener(_onTvPerformance);
      if (TvMode.isActive) _onTv();
    }
  }

  void _onTv() {
    TvPerformance.onTooSlow = () => _prefs.setTvTooSlow(true);
    unawaited(TvPerformance.detect(knownSlow: _prefs.tvTooSlow));
    _onTvPerformance();
  }

  void _onTvPerformance() {
    TvPerformance.isLow = lowPerformance;
    notifyListeners();
  }

  /// On a TV, whether to leave out what slow chips can't keep up with: blur,
  /// moving backgrounds and covers, animations, words lit up one by one, and
  /// pictures larger than needed. Never on elsewhere.
  bool get lowPerformance =>
      TvMode.isActive &&
      switch (_settings.tvLowPerformance) {
        TvLowPerformance.auto => TvPerformance.weak.value,
        TvLowPerformance.on => true,
        TvLowPerformance.off => false,
      };

  AppearanceSettings get settings => _settings;

  /// The accent color actually in use: the cover color when dynamic color is
  /// on and a cover color is available, otherwise the user's choice.
  Color get accent => _settings.dynamicAccent && _artworkAccent != null
      ? _artworkAccent!
      : _settings.accent;

  ThemeData theme(Brightness brightness) =>
      MD3ETheme.build(brightness, _inUse, accent);

  /// The interface of a TV has one look, and its own low performance mode.
  AppearanceSettings get _inUse {
    if (!TvMode.isActive) return _settings;
    final low = lowPerformance;
    return _settings.copyWith(
      glassMaterial: GlassMaterial.liquid,
      cornerStyle: CornerStyle.standard,
      powerSaving: low,
      reduceMotion: low || _settings.reduceMotion,
    );
  }

  /// On a TV, dark unless the light theme was chosen: most TVs don't say
  /// which one they want, and a bright screen is hard on the eyes at night.
  static ThemeMode modeOf(AppearanceSettings settings) =>
      TvMode.isActive && settings.themeMode == ThemeMode.system
      ? ThemeMode.dark
      : settings.themeMode;

  /// The app's actual brightness (the system's when "follow system"),
  /// unaffected by page-local [Theme] overrides.
  ///
  /// The player screen is drawn entirely with the dark theme (foreground
  /// fixed to white), but the flowing background's dimming layer follows the
  /// app brightness, matching Apple Music 7.0's
  /// `lyrics_bg_layer_*_scrim` (values / values-night).
  /// Falls back to the current [Theme] without an [AppearanceProvider]
  /// (tests, self-checks).
  static Brightness brightnessOf(BuildContext context) {
    final mode = context.select<AppearanceProvider?, ThemeMode?>(
      (a) => a == null ? null : modeOf(a.settings),
    );
    return switch (mode) {
      ThemeMode.light => Brightness.light,
      ThemeMode.dark => Brightness.dark,
      ThemeMode.system => MediaQuery.platformBrightnessOf(context),
      null => Theme.of(context).brightness,
    };
  }

  void update(AppearanceSettings settings) {
    if (settings == _settings) return;
    _settings = settings;
    TvPerformance.isLow = lowPerformance;
    notifyListeners();
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), _save);
  }

  void reset() => update(AppearanceSettings.defaults);

  /// Dominant cover color of the current track (null means nothing is
  /// playing / extraction failed).
  void setArtworkColor(Color? artwork) {
    final vivid = artwork == null ? null : AccentColors.vivid(artwork);
    if (vivid == _artworkAccent) return;
    _artworkAccent = vivid;
    if (_settings.dynamicAccent) notifyListeners();
  }

  void _save() => _prefs.setAppearanceJson(jsonEncode(_settings.toJson()));

  @override
  void dispose() {
    TvMode.active.removeListener(_onTv);
    TvPerformance.weak.removeListener(_onTvPerformance);
    // Flush changes not yet written to disk before exiting
    if (_saveTimer?.isActive ?? false) _save();
    _saveTimer?.cancel();
    super.dispose();
  }
}
