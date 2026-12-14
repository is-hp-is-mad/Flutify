import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Artist page and artist info page colors, replicating Apple Music Android
/// 7.0 (`la.C5366a` / `m7.c` / `m7.d` / `utils.F`).
///
/// Unlike the album page's dual light/dark OKLCH scheme, the Apple Music 7.0
/// artist page always uses an immersive dark base
/// (`ArtistFragment.isDarkTheme() == true`) and darkens the background color
/// extracted from the image non-linearly by relative luminance:
/// - `lum <= 0.1`: keep the original color;
/// - `lum > 0.1`: `F.l(lum * 0.6, color, black)`, i.e. subtract `lum * 0.6`
///   from each normalized RGB channel and clamp to 0. This tames highlights
///   so white text stays readable while keeping the image's hue and tonal
///   feel (a black-and-white studio shot lands on a warm mid-gray, a dark
///   purple stage shot stays a deep plum);
/// - Secondary text, dividers, and fills use
///   `F.a(adjustedBg, rawColor, isDark: true)` for linear additive mixing, so
///   gray text and thin lines pick up a hint of the artist's base color.
@immutable
class ArtistArtworkScheme {
  /// Light/dark threshold luminance of `m7.c.a.b`.
  static const double darkLuminanceThreshold = 0.43;

  /// Luminance threshold above which `la.C5366a` starts darkening the
  /// background color.
  static const double adjustLuminanceThreshold = 0.10;

  /// `q8.T1.f71325a`: easing curve of the 20-step color gradient at the
  /// bottom of the header image.
  static const Curve heroGradientCurve = Cubic(0.49, 0.0, 0.65, 1.0);

  /// Default raw color before the image color is extracted (a dark gray
  /// base).
  static const Color defaultSourceColor = Color(0xFF23232B);

  /// Dominant color of the original image / API `bgColor` (not darkened).
  final Color sourceColor;

  /// Darkened full-page background color (`adjustedBgColor`).
  final Color backgroundColor;

  /// Whether the page content sits on a dark base (white text). Always `true`
  /// after darkening via `fromArtistArtwork`.
  final bool isDark;

  /// Whether the original, undarkened background color is light (used to
  /// switch to dark glass icons at the top of light studio header images).
  final bool sourceIsLight;

  final Color labelColor;
  final Color secondaryLabelColor;
  final Color tertiaryLabelColor;
  final Color tertiaryFillColor;
  final Color quaternaryFillColor;
  final Color dividerColor;
  final Color spotlightCardColor;
  final Color spotlightBorderColor;

  const ArtistArtworkScheme({
    required this.sourceColor,
    required this.backgroundColor,
    required this.isDark,
    required this.sourceIsLight,
    required this.labelColor,
    required this.secondaryLabelColor,
    required this.tertiaryLabelColor,
    required this.tertiaryFillColor,
    required this.quaternaryFillColor,
    required this.dividerColor,
    required this.spotlightCardColor,
    required this.spotlightBorderColor,
  });

  /// Default colors (no image, or before loading finishes).
  static final ArtistArtworkScheme fallback = ArtistArtworkScheme.from(
    defaultSourceColor,
  );

  /// Pure dark high-contrast fallback when "Increase contrast" is on.
  static const ArtistArtworkScheme highContrast = ArtistArtworkScheme(
    sourceColor: Color(0xFF121216),
    backgroundColor: Color(0xFF121216),
    isDark: true,
    sourceIsLight: false,
    labelColor: Color(0xFFFFFFFF),
    secondaryLabelColor: Color(0xCCEBEBF5),
    tertiaryLabelColor: Color(0x7AEBEBF5),
    tertiaryFillColor: Color(0x47767680),
    quaternaryFillColor: Color(0x33747480),
    dividerColor: Color(0x38FFFFFF),
    spotlightCardColor: Color(0xFF1E1E24),
    spotlightBorderColor: Color(0x29FFFFFF),
  );

  /// Replicates `la.C5366a.C0771a.a` (`fromArtistArtwork`).
  factory ArtistArtworkScheme.from(Color source) {
    final opaque = Color.fromARGB(
      255,
      _channel8(source.r),
      _channel8(source.g),
      _channel8(source.b),
    );
    final lum = appleLuminance(opaque);
    final adjustedBg = lum <= adjustLuminanceThreshold
        ? opaque
        : mixChannel(lum * 0.6, opaque, const Color(0xFF000000));
    final isDark = appleLuminance(adjustedBg) < darkLuminanceThreshold;

    // Ra.A / ac.i: the raw ArtworkContentColors table from Apple Music 7.0
    final rawLabel = isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
    final rawSecondaryLabel = isDark
        ? const Color(0x99EBEBF5)
        : const Color(0x993C3C43);
    final rawTertiaryLabel = isDark
        ? const Color(0x4DEBEBF5)
        : const Color(0x4D3C3C43);
    final rawTertiaryFill = isDark
        ? const Color(0x3D767680)
        : const Color(0x1F767680);
    final rawQuaternaryFill = isDark
        ? const Color(0x2E747480)
        : const Color(0x14747480);
    final rawDivider = isDark
        ? const Color(0x2EFFFFFF)
        : const Color(0x29000000);

    return ArtistArtworkScheme(
      sourceColor: opaque,
      backgroundColor: adjustedBg,
      isDark: isDark,
      sourceIsLight: lum >= darkLuminanceThreshold,
      labelColor: blendContentColor(adjustedBg, rawLabel, isDark: isDark),
      secondaryLabelColor: blendContentColor(
        adjustedBg,
        rawSecondaryLabel,
        isDark: isDark,
      ),
      tertiaryLabelColor: blendContentColor(
        adjustedBg,
        rawTertiaryLabel,
        isDark: isDark,
      ),
      tertiaryFillColor: blendContentColor(
        adjustedBg,
        rawTertiaryFill,
        isDark: isDark,
      ),
      quaternaryFillColor: blendContentColor(
        adjustedBg,
        rawQuaternaryFill,
        isDark: isDark,
      ),
      dividerColor: blendContentColor(adjustedBg, rawDivider, isDark: isDark),
      spotlightCardColor: spotlightFill(adjustedBg),
      spotlightBorderColor: const Color(0x1FFFFFFF),
    );
  }

  /// Parses a hex color from the Apple Music API (e.g. `"6b6968"`,
  /// `"#1f0f2b"`, `"ff1f0f2b"`).
  static Color? parseHexColor(String? raw) {
    if (raw == null) return null;
    var hex = raw.trim();
    if (hex.startsWith('#')) hex = hex.substring(1);
    if (hex.length == 6) {
      final value = int.tryParse(hex, radix: 16);
      return value == null ? null : Color(0xFF000000 | value);
    }
    if (hex.length == 8) {
      final value = int.tryParse(hex, radix: 16);
      return value == null ? null : Color(value);
    }
    return null;
  }

  /// Replicates `utils.F.b`: after sRGB inverse gamma, weights by
  /// `0.2224952 R + 0.71689504 G + 0.060609758 B`.
  static double appleLuminance(Color color) {
    final r = _linear(_channel8(color.r));
    final g = _linear(_channel8(color.g));
    final b = _linear(_channel8(color.b));
    return b * 0.060609758 + g * 0.71689504 + r * 0.2224952;
  }

  /// Replicates `utils.F.l(t, base, target)`:
  /// per channel `round(max(0, base + target * t - t) * 255)`. When `target`
  /// is pure black this is equivalent to subtracting `t` from each channel.
  static Color mixChannel(double t, Color base, Color target) {
    int ch(double b, double dst) {
      final fb = _channel8(b) / 255.0;
      final fd = _channel8(dst) / 255.0;
      final next = math.max(0.0, (fb + fd * t) - t) * 255.0;
      return next.round().clamp(0, 255);
    }

    return Color.fromARGB(
      _channel8(base.a),
      ch(base.r, target.r),
      ch(base.g, target.g),
      ch(base.b, target.b),
    );
  }

  /// Replicates `utils.F.a(bg, fg, isDark)`: linear additive mixing on a dark
  /// base, falling back to [mixChannel] on a light base.
  static Color blendContentColor(Color bg, Color fg, {required bool isDark}) {
    final alpha = _channel8(fg.a) / 255.0;
    if (!isDark) return mixChannel(alpha, bg, fg);

    int add(double bgCh, double fgCh) {
      final fb = _channel8(bgCh) / 255.0;
      final ff = _channel8(fgCh) / 255.0;
      return (math.min(1.0, fb + ff * alpha) * 255.0).truncate().clamp(0, 255);
    }

    return Color.fromARGB(
      _channel8(bg.a),
      add(bg.r, fg.r),
      add(bg.g, fg.g),
      add(bg.b, fg.b),
    );
  }

  /// Replicates `Ub.C2563h` (background of the latest-release Spotlight
  /// card): overlays a faint white lift, then scales the HSV saturation down
  /// to 0.4x.
  static Color spotlightFill(Color background) {
    final lifted = Color.alphaBlend(const Color(0x14FFFFFF), background);
    final hsv = HSVColor.fromColor(lifted);
    return hsv.withSaturation((hsv.saturation * 0.4).clamp(0.0, 1.0)).toColor();
  }

  /// Replicates `q8.T1.d` + `la.C5429v0.j`: a 20-step non-linear gradient
  /// from fully transparent to [backgroundColor].
  List<Color> get heroGradientColors => List<Color>.generate(20, (i) {
    final eased = heroGradientCurve.transform(i / 19.0);
    return backgroundColor.withValues(alpha: eased.clamp(0.0, 1.0));
  }, growable: false);

  /// The 20 evenly spaced stops matching [heroGradientColors].
  static final List<double> heroGradientStops = List<double>.generate(
    20,
    (i) => i / 19.0,
    growable: false,
  );

  /// Local theme for the artist page: a fixed dark surface for the whole page
  /// plus the extracted background color, inherited automatically by track
  /// rows, section titles, and cards.
  ThemeData toThemeData(ThemeData base) {
    final baseScheme = ColorScheme.fromSeed(
      seedColor: base.colorScheme.primary,
      brightness: Brightness.dark,
    );
    final scheme = baseScheme.copyWith(
      primary: base.colorScheme.primary,
      onPrimary: base.colorScheme.onPrimary,
      surface: backgroundColor,
      onSurface: labelColor,
      onSurfaceVariant: secondaryLabelColor,
      outline: dividerColor,
      outlineVariant: dividerColor,
      surfaceContainerLow: quaternaryFillColor,
      surfaceContainer: quaternaryFillColor,
      surfaceContainerHigh: tertiaryFillColor,
      surfaceContainerHighest: tertiaryFillColor,
    );
    return base.copyWith(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: backgroundColor,
      canvasColor: backgroundColor,
      colorScheme: scheme,
      dividerColor: dividerColor,
      dividerTheme: base.dividerTheme.copyWith(color: dividerColor),
      iconTheme: base.iconTheme.copyWith(color: labelColor),
      textTheme: base.textTheme.apply(
        bodyColor: labelColor,
        displayColor: labelColor,
      ),
    );
  }
}

int _channel8(double channel) => (channel * 255.0).round().clamp(0, 255);

double _linear(int channel8) {
  final f = channel8 / 255.0;
  return f <= 0.04045
      ? f / 12.92
      : math.pow((f + 0.055) / 1.055, 2.4).toDouble();
}
