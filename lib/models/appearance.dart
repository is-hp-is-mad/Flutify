import 'package:flutter/material.dart';

import '../core/platform/flutify_platform.dart';
import '../core/render/ui_scale.dart';

/// Corner style: affects every rounded corner on cards, covers, panels,
/// buttons, etc.
enum CornerStyle {
  /// Rounder: corners scaled up about 1.35x.
  rounded(1.35),

  /// Standard (default): the original MD3E corners.
  standard(1.0),

  /// Square: corners scaled down to about 0.4x; capsule buttons also become
  /// slightly rounded rectangles.
  square(0.4);

  final double scale;
  const CornerStyle(this.scale);
}

/// Glass material (settings "Material").
enum GlassMaterial {
  /// MD3E: Material 3 Expressive; the glass is a BackdropFilter blur + light
  /// fill + hairline border (default).
  /// The enum name stays `liquid`: it is written to the settings JSON, and
  /// renaming it would make old backups unreadable.
  liquid,

  /// Soft-light glass (Beta): HyperOS 4's refractive glass and color-mixing
  /// blur (packages/hyper_glass).
  hyper,

  /// UIKit Liquid Glass on iOS 26+, system material on older iOS.
  native;

  // HarmonyOS's immersive light is not a choice: it is on wherever the system
  // has it (see FlutifyTokens.immersiveMaterial). Settings saved while it was
  // one (`immersive`) are read as [liquid], which it looked like.
  static List<GlassMaterial> get available => FlutifyPlatform.isIOS
      ? const [liquid, hyper, native]
      : const [liquid, hyper];
}

/// Preset accent colors. The first is the default Spotify green.
enum AccentPreset {
  spotify(Color(0xFF1ED760)),
  ocean(Color(0xFF3D8BFF)),
  violet(Color(0xFFA06BFF)),
  rose(Color(0xFFFF5C8A)),
  sunset(Color(0xFFFF7A45)),
  amber(Color(0xFFFFC23D)),
  aqua(Color(0xFF2EE6D6));

  final Color color;
  const AccentPreset(this.color);
}

/// The low performance mode of TVs: decided by the device, or by hand.
enum TvLowPerformance { auto, on, off }

/// The user's appearance preferences (immutable, persisted as JSON).
///
/// Numeric preferences are all normalized to 0~1 and converted by the theme
/// layer into concrete blur radii / opacities, so visual parameters can be
/// tuned later without migrating saved settings.
@immutable
class AppearanceSettings {
  final ThemeMode themeMode;

  /// Accent color (preset or custom).
  final Color accent;

  /// When true, the accent follows the dominant color of the current track's
  /// cover (falling back to [accent] when nothing is playing).
  final bool dynamicAccent;

  final GlassMaterial glassMaterial;

  /// Glass blur strength 0~1.
  final double glassBlur;

  /// Glass opacity 0~1 (higher makes the glass more "solid").
  final double glassOpacity;

  /// Use a pure black background in dark mode (saves power on OLED).
  final bool pureBlack;

  /// Font scale (multiplied with the system font scale).
  final double fontScale;

  /// Size of the whole interface, 1 = as the system has it. [UiScale.auto]
  /// (0) follows the display.
  final double uiScale;

  final CornerStyle cornerStyle;

  /// Reduce motion: turns off the flowing background and decorative
  /// swipe / hover animations (the system "reduce motion" also applies).
  final bool reduceMotion;

  /// Collapse the iOS mini player and navigation when scrolling a page.
  final bool collapseMiniPlayer;

  /// Power saving mode: glass no longer blurs what is below in real time
  /// (uses a translucent frosted base instead), and the lyrics page's flowing
  /// background stands still.
  /// Lyrics scrolling, blur and current-line effects are all kept.
  final bool powerSaving;

  /// The same and more on a TV, where it is there for slow chips and not for
  /// the battery: see `AppearanceProvider.lowPerformance`.
  final TvLowPerformance tvLowPerformance;

  /// Window-wide frame rate cap (fps); 0 = follow the display refresh rate.
  /// Animations still advance in real time, just with fewer frames.
  final int frameRateLimit;

  /// Increase contrast: the album page uses the normal theme background
  /// instead of the cover color. Unrelated to "follow cover color".
  final bool increaseContrast;

  static const int minFrameRateLimit = 30;
  static const int maxFrameRateLimit = 240;

  static const double minFontScale = 0.85;
  static const double maxFontScale = 1.3;

  const AppearanceSettings({
    this.themeMode = ThemeMode.system,
    this.accent = const Color(0xFF1ED760),
    this.dynamicAccent = false,
    this.glassMaterial = GlassMaterial.liquid,
    this.glassBlur = 0.6,
    this.glassOpacity = 0.3,
    this.pureBlack = false,
    this.fontScale = 1.0,
    this.uiScale = UiScale.auto,
    this.cornerStyle = CornerStyle.standard,
    this.reduceMotion = false,
    this.collapseMiniPlayer = true,
    this.powerSaving = false,
    this.tvLowPerformance = TvLowPerformance.auto,
    this.frameRateLimit = 0,
    this.increaseContrast = false,
  });

  static const AppearanceSettings defaults = AppearanceSettings();

  AppearanceSettings copyWith({
    ThemeMode? themeMode,
    Color? accent,
    bool? dynamicAccent,
    GlassMaterial? glassMaterial,
    double? glassBlur,
    double? glassOpacity,
    bool? pureBlack,
    double? fontScale,
    double? uiScale,
    CornerStyle? cornerStyle,
    bool? reduceMotion,
    bool? collapseMiniPlayer,
    bool? powerSaving,
    TvLowPerformance? tvLowPerformance,
    int? frameRateLimit,
    bool? increaseContrast,
  }) {
    return AppearanceSettings(
      themeMode: themeMode ?? this.themeMode,
      accent: accent ?? this.accent,
      dynamicAccent: dynamicAccent ?? this.dynamicAccent,
      glassMaterial: glassMaterial ?? this.glassMaterial,
      glassBlur: glassBlur ?? this.glassBlur,
      glassOpacity: glassOpacity ?? this.glassOpacity,
      pureBlack: pureBlack ?? this.pureBlack,
      fontScale: fontScale ?? this.fontScale,
      uiScale: uiScale ?? this.uiScale,
      cornerStyle: cornerStyle ?? this.cornerStyle,
      reduceMotion: reduceMotion ?? this.reduceMotion,
      collapseMiniPlayer: collapseMiniPlayer ?? this.collapseMiniPlayer,
      powerSaving: powerSaving ?? this.powerSaving,
      tvLowPerformance: tvLowPerformance ?? this.tvLowPerformance,
      frameRateLimit: frameRateLimit ?? this.frameRateLimit,
      increaseContrast: increaseContrast ?? this.increaseContrast,
    );
  }

  Map<String, dynamic> toJson() => {
    'themeMode': themeMode.name,
    'accent': accent.toARGB32(),
    'dynamicAccent': dynamicAccent,
    'glassMaterial': glassMaterial.name,
    'glassBlur': glassBlur,
    'glassOpacity': glassOpacity,
    'pureBlack': pureBlack,
    'fontScale': fontScale,
    'uiScale': uiScale,
    'cornerStyle': cornerStyle.name,
    'reduceMotion': reduceMotion,
    'collapseMiniPlayer': collapseMiniPlayer,
    'powerSaving': powerSaving,
    'tvLowPerformance': tvLowPerformance.name,
    'frameRateLimit': frameRateLimit,
    'increaseContrast': increaseContrast,
  };

  /// Lenient parsing: missing or invalid fields fall back to defaults, so
  /// settings saved by older versions can still be read.
  factory AppearanceSettings.fromJson(Map<String, dynamic> json) {
    const d = defaults;
    T pick<T extends Enum>(List<T> values, Object? name, T fallback) =>
        values.firstWhere((v) => v.name == name, orElse: () => fallback);
    double unit(Object? v, double fallback) =>
        v is num ? v.toDouble().clamp(0.0, 1.0) : fallback;

    return AppearanceSettings(
      themeMode: pick(ThemeMode.values, json['themeMode'], d.themeMode),
      accent: json['accent'] is int ? Color(json['accent'] as int) : d.accent,
      dynamicAccent: json['dynamicAccent'] is bool
          ? json['dynamicAccent'] as bool
          : d.dynamicAccent,
      glassMaterial: pick(
        GlassMaterial.available,
        json['glassMaterial'],
        d.glassMaterial,
      ),
      glassBlur: unit(json['glassBlur'], d.glassBlur),
      glassOpacity: unit(json['glassOpacity'], d.glassOpacity),
      pureBlack: json['pureBlack'] is bool
          ? json['pureBlack'] as bool
          : d.pureBlack,
      fontScale: json['fontScale'] is num
          ? (json['fontScale'] as num).toDouble().clamp(
              minFontScale,
              maxFontScale,
            )
          : d.fontScale,
      // 0 = automatic; otherwise clamp into the valid range
      uiScale: json['uiScale'] is num && json['uiScale'] != UiScale.auto
          ? (json['uiScale'] as num).toDouble().clamp(UiScale.min, UiScale.max)
          : d.uiScale,
      cornerStyle: pick(CornerStyle.values, json['cornerStyle'], d.cornerStyle),
      reduceMotion: json['reduceMotion'] is bool
          ? json['reduceMotion'] as bool
          : d.reduceMotion,
      collapseMiniPlayer: json['collapseMiniPlayer'] is bool
          ? json['collapseMiniPlayer'] as bool
          : d.collapseMiniPlayer,
      powerSaving: json['powerSaving'] is bool
          ? json['powerSaving'] as bool
          : d.powerSaving,
      tvLowPerformance: pick(
        TvLowPerformance.values,
        json['tvLowPerformance'],
        d.tvLowPerformance,
      ),
      increaseContrast: json['increaseContrast'] is bool
          ? json['increaseContrast'] as bool
          : d.increaseContrast,
      // 0 = follow the display; otherwise clamp into the valid range
      frameRateLimit:
          json['frameRateLimit'] is int && json['frameRateLimit'] != 0
          ? (json['frameRateLimit'] as int).clamp(
              minFrameRateLimit,
              maxFrameRateLimit,
            )
          : d.frameRateLimit,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppearanceSettings &&
      other.themeMode == themeMode &&
      other.accent == accent &&
      other.dynamicAccent == dynamicAccent &&
      other.glassMaterial == glassMaterial &&
      other.glassBlur == glassBlur &&
      other.glassOpacity == glassOpacity &&
      other.pureBlack == pureBlack &&
      other.fontScale == fontScale &&
      other.uiScale == uiScale &&
      other.cornerStyle == cornerStyle &&
      other.reduceMotion == reduceMotion &&
      other.collapseMiniPlayer == collapseMiniPlayer &&
      other.powerSaving == powerSaving &&
      other.tvLowPerformance == tvLowPerformance &&
      other.frameRateLimit == frameRateLimit &&
      other.increaseContrast == increaseContrast;

  @override
  int get hashCode => Object.hash(
    themeMode,
    accent,
    dynamicAccent,
    glassMaterial,
    glassBlur,
    glassOpacity,
    pureBlack,
    fontScale,
    uiScale,
    cornerStyle,
    reduceMotion,
    collapseMiniPlayer,
    powerSaving,
    tvLowPerformance,
    frameRateLimit,
    increaseContrast,
  );
}
