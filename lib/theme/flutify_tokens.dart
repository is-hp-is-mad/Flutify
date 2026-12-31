import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../core/platform/flutify_platform.dart';
import '../models/appearance.dart';
import 'accent_colors.dart';
import 'md3e_shapes.dart';

/// Cover gradient for "Liked Songs": used everywhere in the app (sidebar,
/// library, detail page, backup page).
const LinearGradient kLikedSongsGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xFF450AF5), Color(0xFF8E8EE5), Color(0xFFC4EFD9)],
);

/// Fallback color for the "Liked Songs" detail page (same family as the
/// gradient's main color).
const Color kLikedSongsTint = Color(0xFF4A2FB8);

/// Appearance tokens outside the theme (ThemeExtension): accent fill, glass
/// parameters, corner scaling.
///
/// Components read them via `context.tokens`; they change with the theme, so
/// adjustments in Settings take effect on every page immediately.
@immutable
class FlutifyTokens extends ThemeExtension<FlutifyTokens> {
  /// Accent fill (big play button, selected pill, hover play button).
  final Color accent;

  /// Foreground (icons / text) on the accent fill.
  final Color onAccent;

  /// Background blur radius (sigma) of the glass.
  final double glassSigma;

  /// Opacity of the glass's white fill.
  final double glassTint;

  /// Glass opacity chosen by the user (0~1), for frosted navigation and the
  /// like to derive their own base color.
  final double glassOpacity;

  /// Corner radius scale factor (see [CornerStyle]).
  final double cornerScale;

  /// Square style: capsule shapes also become small rounded rectangles.
  final bool squareCorners;

  /// Power saving mode (see [AppearanceSettings.powerSaving]).
  final bool powerSaving;

  /// The material is set to "Soft glass (Beta)": glass surfaces, menus, and
  /// dialogs use the HyperOS material.
  final bool hyperMaterial;
  final bool nativeMaterial;

  /// This HarmonyOS device has the system's immersive light: the bottom bar,
  /// menus, confirm dialogs and toasts are the system's, whatever the material
  /// of the rest. Always on; there is no setting for it.
  final bool immersiveMaterial;

  bool get useNativeGlass => nativeMaterial && !powerSaving;
  bool get useImmersiveGlass => immersiveMaterial && !powerSaving;
  bool get translucentBar => hyperMaterial || useNativeGlass;

  const FlutifyTokens({
    required this.accent,
    required this.onAccent,
    required this.glassSigma,
    required this.glassTint,
    required this.glassOpacity,
    required this.cornerScale,
    required this.squareCorners,
    this.powerSaving = false,
    this.hyperMaterial = false,
    this.nativeMaterial = false,
    this.immersiveMaterial = false,
  });

  /// Built from the appearance settings and the accent color this theme
  /// actually uses.
  factory FlutifyTokens.from(AppearanceSettings s, Color accent) {
    return FlutifyTokens(
      accent: accent,
      onAccent: AccentColors.onAccent(accent),
      glassSigma: sigmaFor(s.glassBlur),
      glassTint: tintFor(s.glassOpacity),
      glassOpacity: s.glassOpacity,
      cornerScale: s.cornerStyle.scale,
      squareCorners: s.cornerStyle == CornerStyle.square,
      powerSaving: s.powerSaving,
      hyperMaterial: s.glassMaterial == GlassMaterial.hyper,
      nativeMaterial:
          s.glassMaterial == GlassMaterial.native &&
          GlassMaterial.available.contains(GlassMaterial.native),
      immersiveMaterial: FlutifyPlatform.supportsImmersiveGlass,
    );
  }

  /// Blur strength (0~1) -> blur radius sigma; also used for the local
  /// preview while dragging the slider in Settings.
  static double sigmaFor(double glassBlur) => lerpDouble(6, 48, glassBlur)!;

  /// Opacity (0~1) -> alpha of the glass's white fill.
  static double tintFor(double glassOpacity) => 0.015 + 0.12 * glassOpacity;

  static final FlutifyTokens fallback = FlutifyTokens.from(
    AppearanceSettings.defaults,
    AccentPreset.spotify.color,
  );

  static FlutifyTokens of(BuildContext context) =>
      Theme.of(context).extension<FlutifyTokens>() ?? fallback;

  /// Corner radius scaled by the style.
  double corner(double base) => base * cornerScale;

  BorderRadius radius(double base) => BorderRadius.circular(corner(base));

  /// Capsule radius (a 10px radius in the square style).
  BorderRadius get pill =>
      squareCorners ? BorderRadius.circular(10) : MD3EShapes.pill;

  OutlinedBorder get pillShape => squareCorners
      ? RoundedRectangleBorder(borderRadius: pill)
      : const StadiumBorder();

  @override
  FlutifyTokens copyWith({
    Color? accent,
    Color? onAccent,
    double? glassSigma,
    double? glassTint,
    double? glassOpacity,
    double? cornerScale,
    bool? squareCorners,
    bool? powerSaving,
    bool? hyperMaterial,
    bool? nativeMaterial,
    bool? immersiveMaterial,
  }) {
    return FlutifyTokens(
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      glassSigma: glassSigma ?? this.glassSigma,
      glassTint: glassTint ?? this.glassTint,
      glassOpacity: glassOpacity ?? this.glassOpacity,
      cornerScale: cornerScale ?? this.cornerScale,
      squareCorners: squareCorners ?? this.squareCorners,
      powerSaving: powerSaving ?? this.powerSaving,
      hyperMaterial: hyperMaterial ?? this.hyperMaterial,
      nativeMaterial: nativeMaterial ?? this.nativeMaterial,
      immersiveMaterial: immersiveMaterial ?? this.immersiveMaterial,
    );
  }

  @override
  FlutifyTokens lerp(FlutifyTokens? other, double t) {
    if (other == null) return this;
    return FlutifyTokens(
      accent: Color.lerp(accent, other.accent, t)!,
      onAccent: t < 0.5 ? onAccent : other.onAccent,
      glassSigma: lerpDouble(glassSigma, other.glassSigma, t)!,
      glassTint: lerpDouble(glassTint, other.glassTint, t)!,
      glassOpacity: lerpDouble(glassOpacity, other.glassOpacity, t)!,
      cornerScale: lerpDouble(cornerScale, other.cornerScale, t)!,
      squareCorners: t < 0.5 ? squareCorners : other.squareCorners,
      powerSaving: t < 0.5 ? powerSaving : other.powerSaving,
      hyperMaterial: t < 0.5 ? hyperMaterial : other.hyperMaterial,
      nativeMaterial: t < 0.5 ? nativeMaterial : other.nativeMaterial,
      immersiveMaterial: t < 0.5 ? immersiveMaterial : other.immersiveMaterial,
    );
  }
}

extension FlutifyTokensContext on BuildContext {
  FlutifyTokens get tokens => FlutifyTokens.of(this);

  /// True when the user turns on "Reduce motion" or the system asks for
  /// reduced motion.
  bool get reduceMotion => MediaQuery.maybeDisableAnimationsOf(this) ?? false;

  /// Returns [Duration.zero] when reducing motion, otherwise returns the
  /// value unchanged.
  Duration motion(Duration duration) => reduceMotion ? Duration.zero : duration;
}
