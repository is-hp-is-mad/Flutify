import 'package:flutter/material.dart';

/// Derivation rules for the accent color: any color the user picks or that
/// is extracted from a cover must stay readable on both dark and light
/// backgrounds.
class AccentColors {
  AccentColors._();

  /// WCAG contrast ratio.
  static double contrast(Color a, Color b) {
    final la = a.computeLuminance(), lb = b.computeLuminance();
    final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
    return (hi + 0.05) / (lo + 0.05);
  }

  /// Foreground on an accent fill (buttons / pills): black on light colors,
  /// white on dark ones.
  static Color onAccent(Color accent) =>
      accent.computeLuminance() > 0.3 ? Colors.black : Colors.white;

  /// Accent color for text / icons: adjusts lightness step by step until the
  /// contrast against [background] is >= [minContrast].
  /// Darkens on light backgrounds (e.g. Spotify green -> dark green) and
  /// lightens on dark ones.
  static Color readableOn(
    Color accent,
    Color background, {
    double minContrast = 3.0,
  }) {
    if (contrast(accent, background) >= minContrast) return accent;
    final darken = background.computeLuminance() > 0.5;
    var hsl = HSLColor.fromColor(accent);
    for (var i = 0; i < 20; i++) {
      final l = (hsl.lightness + (darken ? -0.03 : 0.03)).clamp(0.0, 1.0);
      hsl = hsl.withLightness(l);
      final c = hsl.toColor();
      if (contrast(c, background) >= minContrast) return c;
    }
    return hsl.toColor();
  }

  /// Brightens a cover's dominant color (usually dark and grayish) into a
  /// vivid color suitable as an accent; near-gray covers stay neutral.
  static Color vivid(Color artwork) {
    final hsl = HSLColor.fromColor(artwork);
    if (hsl.saturation < 0.12) {
      return hsl.withSaturation(0.08).withLightness(0.78).toColor();
    }
    return hsl
        .withSaturation(hsl.saturation.clamp(0.55, 0.85))
        .withLightness(0.6)
        .toColor();
  }
}
