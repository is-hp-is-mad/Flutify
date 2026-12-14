import 'package:flutter/material.dart';

/// Material 3 Expressive (MD3E) type spec: MiSans (one family for Chinese
/// and Latin).
///
/// Rules:
/// * Family: the bundled MiSans (see pubspec.yaml), with the same glyph set
///   for Chinese and Latin; fonts are no longer fetched at runtime.
/// * Weights: 400 / 500 / 600 / 700 are bundled; w800 / w900 fall back to
///   Bold per CSS matching rules.
/// * Line height: CJK glyphs fill the whole em box, so line heights are
///   looser than in pure-English typesetting (body 1.5, titles about 1.3),
///   with [TextLeadingDistribution.even] splitting the leading evenly above
///   and below so CJK characters are not clipped at the top / bottom.
/// * Letter spacing: CJK characters are monospaced and compact already, and
///   negative tracking crowds them together; only display sizes keep a
///   slight tightening, all other levels use 0 (the Latin parts rely on
///   MiSans' built-in kerning to look right).
class MD3ETypography {
  MD3ETypography._();

  /// App-wide font family name, matching `family: MiSans` in pubspec.yaml.
  static const String fontFamily = 'MiSans';

  /// Soft glass font family: also MiSans, with weights capped at Demibold
  /// (see pubspec.yaml).
  static const String hyperFontFamily = 'MiSansHyper';

  static TextTheme createTextTheme([
    TextTheme? base,
    String family = fontFamily,
  ]) {
    final t = base ?? Typography.material2021().englishLike;

    /// Applies the font family, line height, and leading distribution
    /// uniformly; [weight] / [spacing] are what differ per level.
    TextStyle? style(
      TextStyle? s,
      FontWeight weight,
      double height, [
      double spacing = 0,
    ]) {
      return s?.copyWith(
        fontFamily: family,
        fontWeight: weight,
        height: height,
        letterSpacing: spacing,
        leadingDistribution: TextLeadingDistribution.even,
      );
    }

    return t.copyWith(
      // Display: large numbers / English titles, capped at Demibold with a
      // slight tightening and some breathing room
      displayLarge: style(t.displayLarge, FontWeight.w600, 1.15, -0.8),
      displayMedium: style(t.displayMedium, FontWeight.w600, 1.18, -0.4),
      displaySmall: style(t.displaySmall, FontWeight.w600, 1.2, -0.2),
      // Headline: large page titles, greetings
      headlineLarge: style(t.headlineLarge, FontWeight.w600, 1.25),
      headlineMedium: style(t.headlineMedium, FontWeight.w600, 1.28),
      headlineSmall: style(t.headlineSmall, FontWeight.w600, 1.3),
      // Title: primary text of cards / sections / lists
      titleLarge: style(t.titleLarge, FontWeight.w600, 1.32),
      titleMedium: style(t.titleMedium, FontWeight.w600, 1.4),
      titleSmall: style(t.titleSmall, FontWeight.w600, 1.4),
      // Body: comfortable line height for reading Chinese
      bodyLarge: style(t.bodyLarge, FontWeight.w400, 1.5),
      bodyMedium: style(t.bodyMedium, FontWeight.w400, 1.5),
      bodySmall: style(t.bodySmall, FontWeight.w400, 1.45),
      // Label: buttons, capsules, navigation labels
      labelLarge: style(t.labelLarge, FontWeight.w600, 1.35, 0.1),
      labelMedium: style(t.labelMedium, FontWeight.w500, 1.35, 0.1),
      labelSmall: style(t.labelSmall, FontWeight.w500, 1.35, 0.2),
    );
  }
}
