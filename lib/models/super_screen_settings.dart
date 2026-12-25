import 'package:flutter/foundation.dart';

import 'lyrics_particles.dart';

/// Horizontal alignment of the super screen text.
enum SuperScreenAlign { left, center, right }

/// What the super screen draws behind the text: the flowing cover, a still
/// gradient in the cover's color, or plain black (OLED).
enum SuperScreenBackground { flow, color, black }

/// Color of the current line.
enum SuperScreenTextColor { white, cover, accent }

enum SuperScreenWeight { regular, bold }

/// How one line replaces the previous one.
enum SuperScreenAnimation { slide, scale, fade, none }

/// Look of the super screen lyrics and which other displays join in.
///
/// Stored as the nested `superScreen` object of `AppPreferences`, with the
/// same parsing rules: a missing, mistyped or out-of-range field falls back
/// to its default or is clamped.
@immutable
class SuperScreenSettings {
  /// Only the current line: hides everything the `show…` switches add without
  /// forgetting them.
  final bool minimal;

  final bool showPrevious;
  final bool showNext;
  final bool showTranslation;
  final bool showCover;

  /// Track title and artist.
  final bool showTitle;
  final bool showProgress;
  final bool showClock;

  /// Percent of the size that fits the screen best.
  final int fontScale;
  final SuperScreenWeight weight;
  final SuperScreenAlign align;
  final SuperScreenTextColor textColor;
  final SuperScreenBackground background;

  /// Black laid over the background, in percent.
  final int dim;

  /// Empty space on every side, in percent of the shorter side.
  final int margin;
  final SuperScreenAnimation animation;

  /// The particles that build the words as they are sung.
  final LyricsParticles particles;

  /// Keeps a word hidden until it is sung. Only for lines with word timings.
  final bool revealWords;

  /// Positive shows lines earlier, negative later (ms).
  final int leadMs;

  /// Space kept free on the left of a phone's rear display, where the cameras
  /// are, in percent of its width.
  final int rearInset;

  /// Explain the gestures each time before the super screen opens.
  final bool showGuide;

  /// Offer to start on a display that was just connected (computers only).
  final bool askNewDisplay;

  /// Other displays used last time, by the id the platform gives them.
  final List<String> displays;

  const SuperScreenSettings({
    this.minimal = false,
    this.showPrevious = false,
    this.showNext = true,
    this.showTranslation = true,
    this.showCover = true,
    this.showTitle = true,
    this.showProgress = false,
    this.showClock = false,
    this.fontScale = 100,
    this.weight = SuperScreenWeight.bold,
    this.align = SuperScreenAlign.center,
    this.textColor = SuperScreenTextColor.white,
    this.background = SuperScreenBackground.flow,
    this.dim = 20,
    this.margin = 6,
    this.animation = SuperScreenAnimation.slide,
    this.particles = LyricsParticles.defaults,
    this.revealWords = false,
    this.leadMs = 0,
    this.rearInset = defaultRearInset,
    this.showGuide = true,
    this.askNewDisplay = true,
    this.displays = const [],
  });

  static const SuperScreenSettings defaults = SuperScreenSettings();

  static const int minFontScale = 40;
  static const int maxFontScale = 200;
  static const int maxDim = 90;
  static const int maxMargin = 20;
  static const int maxLeadMs = 2000;
  static const int maxRearInset = 50;

  /// The cameras of the Xiaomi 17 / 18 Pro series cover the left 296 of 976
  /// pixels.
  static const int defaultRearInset = 31;

  bool get previousVisible => showPrevious && !minimal;
  bool get nextVisible => showNext && !minimal;
  bool get translationVisible => showTranslation && !minimal;
  bool get coverVisible => showCover && !minimal;
  bool get titleVisible => showTitle && !minimal;
  bool get progressVisible => showProgress && !minimal;
  bool get clockVisible => showClock && !minimal;

  SuperScreenSettings copyWith({
    bool? minimal,
    bool? showPrevious,
    bool? showNext,
    bool? showTranslation,
    bool? showCover,
    bool? showTitle,
    bool? showProgress,
    bool? showClock,
    int? fontScale,
    SuperScreenWeight? weight,
    SuperScreenAlign? align,
    SuperScreenTextColor? textColor,
    SuperScreenBackground? background,
    int? dim,
    int? margin,
    SuperScreenAnimation? animation,
    LyricsParticles? particles,
    bool? revealWords,
    int? leadMs,
    int? rearInset,
    bool? showGuide,
    bool? askNewDisplay,
    List<String>? displays,
  }) => SuperScreenSettings(
    minimal: minimal ?? this.minimal,
    showPrevious: showPrevious ?? this.showPrevious,
    showNext: showNext ?? this.showNext,
    showTranslation: showTranslation ?? this.showTranslation,
    showCover: showCover ?? this.showCover,
    showTitle: showTitle ?? this.showTitle,
    showProgress: showProgress ?? this.showProgress,
    showClock: showClock ?? this.showClock,
    fontScale: fontScale ?? this.fontScale,
    weight: weight ?? this.weight,
    align: align ?? this.align,
    textColor: textColor ?? this.textColor,
    background: background ?? this.background,
    dim: dim ?? this.dim,
    margin: margin ?? this.margin,
    animation: animation ?? this.animation,
    particles: particles ?? this.particles,
    revealWords: revealWords ?? this.revealWords,
    leadMs: leadMs ?? this.leadMs,
    rearInset: rearInset ?? this.rearInset,
    showGuide: showGuide ?? this.showGuide,
    askNewDisplay: askNewDisplay ?? this.askNewDisplay,
    displays: displays == null ? this.displays : List.unmodifiable(displays),
  );

  Map<String, Object?> toJson() => {
    'minimal': minimal,
    'showPrevious': showPrevious,
    'showNext': showNext,
    'showTranslation': showTranslation,
    'showCover': showCover,
    'showTitle': showTitle,
    'showProgress': showProgress,
    'showClock': showClock,
    'fontScale': fontScale,
    'weight': weight.name,
    'align': align.name,
    'textColor': textColor.name,
    'background': background.name,
    'dim': dim,
    'margin': margin,
    'animation': animation.name,
    'particles': particles.toJson(),
    'revealWords': revealWords,
    'leadMs': leadMs,
    'rearInset': rearInset,
    'showGuide': showGuide,
    'askNewDisplay': askNewDisplay,
    'displays': displays,
  };

  factory SuperScreenSettings.fromJson(Object? json) {
    if (json is! Map) return defaults;
    const d = defaults;
    bool flag(String key, bool fallback) =>
        json[key] is bool ? json[key] as bool : fallback;
    int number(String key, int fallback, int min, int max) {
      final value = json[key];
      return value is num && value.isFinite
          ? value.round().clamp(min, max)
          : fallback;
    }

    T pick<T extends Enum>(List<T> values, String key, T fallback) =>
        values.firstWhere((v) => v.name == json[key], orElse: () => fallback);
    final displays = json['displays'];
    return SuperScreenSettings(
      minimal: flag('minimal', d.minimal),
      showPrevious: flag('showPrevious', d.showPrevious),
      showNext: flag('showNext', d.showNext),
      showTranslation: flag('showTranslation', d.showTranslation),
      showCover: flag('showCover', d.showCover),
      showTitle: flag('showTitle', d.showTitle),
      showProgress: flag('showProgress', d.showProgress),
      showClock: flag('showClock', d.showClock),
      fontScale: number('fontScale', d.fontScale, minFontScale, maxFontScale),
      weight: pick(SuperScreenWeight.values, 'weight', d.weight),
      align: pick(SuperScreenAlign.values, 'align', d.align),
      textColor: pick(SuperScreenTextColor.values, 'textColor', d.textColor),
      background: pick(
        SuperScreenBackground.values,
        'background',
        d.background,
      ),
      dim: number('dim', d.dim, 0, maxDim),
      margin: number('margin', d.margin, 0, maxMargin),
      animation: pick(SuperScreenAnimation.values, 'animation', d.animation),
      particles: LyricsParticles.fromJson(json['particles']),
      revealWords: flag('revealWords', d.revealWords),
      leadMs: number('leadMs', d.leadMs, -maxLeadMs, maxLeadMs),
      rearInset: number('rearInset', d.rearInset, 0, maxRearInset),
      showGuide: flag('showGuide', d.showGuide),
      askNewDisplay: flag('askNewDisplay', d.askNewDisplay),
      displays: displays is List
          ? List.unmodifiable(
              displays.whereType<String>().where((v) => v.isNotEmpty).toSet(),
            )
          : d.displays,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is SuperScreenSettings &&
      other.minimal == minimal &&
      other.showPrevious == showPrevious &&
      other.showNext == showNext &&
      other.showTranslation == showTranslation &&
      other.showCover == showCover &&
      other.showTitle == showTitle &&
      other.showProgress == showProgress &&
      other.showClock == showClock &&
      other.fontScale == fontScale &&
      other.weight == weight &&
      other.align == align &&
      other.textColor == textColor &&
      other.background == background &&
      other.dim == dim &&
      other.margin == margin &&
      other.animation == animation &&
      other.particles == particles &&
      other.revealWords == revealWords &&
      other.leadMs == leadMs &&
      other.rearInset == rearInset &&
      other.showGuide == showGuide &&
      other.askNewDisplay == askNewDisplay &&
      listEquals(other.displays, displays);

  @override
  int get hashCode => Object.hash(
    Object.hash(
      minimal,
      showPrevious,
      showNext,
      showTranslation,
      showCover,
      showTitle,
      showProgress,
      showClock,
    ),
    fontScale,
    weight,
    align,
    textColor,
    background,
    dim,
    margin,
    animation,
    particles,
    revealWords,
    leadMs,
    rearInset,
    showGuide,
    askNewDisplay,
    Object.hashAll(displays),
  );
}
