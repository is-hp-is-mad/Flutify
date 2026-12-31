import 'dart:ui' show Color;

import '../platform/flutify_platform.dart';

/// The color to use for a solid fill that covers the whole box of a rounded
/// clip (`ClipRRect`, `ClipOval`, or a `Material` / `Container` with a
/// `clipBehavior`).
///
/// On HarmonyOS an opaque fill damages the corners the clip cuts off: whole
/// 8x4 pixel blocks there lose what was already drawn and show the window's
/// background color. The accent color ring lost pieces this way, and the lyrics
/// card got gray corners. Impeller turns blending off for a fully opaque color,
/// and only those fills are affected: images and translucent fills in the same
/// kind of clip come out right. So on HarmonyOS the fill gets an alpha of
/// 254/255, which keeps blending on and can't be told apart by eye.
///
/// Every other platform gets [color] back unchanged. A fill drawn in the
/// rounded shape itself (a `BoxDecoration` with a radius or a circle) never
/// touches the corners and doesn't need this.
Color clipSafeFill(Color color) {
  if (!FlutifyPlatform.isOhos || color.a < 1) return color;
  return color.withValues(alpha: 254 / 255);
}
