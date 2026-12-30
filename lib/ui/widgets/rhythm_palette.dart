import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

import '../../services/audio/audio_rhythm.dart';
import '../../services/playplay/playplay_native_ffi.dart';

/// Colors and strength of the lights that beats switch on in the lyrics
/// background ([RhythmLook.lights]), taken from the cover.
class RhythmPalette {
  /// One color per light: the cover's most present hues, a little brighter
  /// than the dimmed cover on dark ones, about as bright and more colorful on
  /// pale ones. White lyrics stay readable on all of them.
  final List<Color> colors;

  /// How far a fully open light blends the picture towards its color, 0..1.
  final double strength;

  const RhythmPalette({required this.colors, required this.strength});

  /// For covers without color (or not read yet).
  static const RhythmPalette neutral = RhythmPalette(
    colors: [Color(0xFF907B5C), Color(0xFF65819D), Color(0xFF907687)],
    strength: 0.8,
  );

  static const int _hues = 12;

  /// Reads a decoded cover (raw RGBA, as [ui.Image.toByteData] returns it).
  factory RhythmPalette.fromRgba(ByteData data) {
    final native = PlayPlayNativeFfi.tryExtractRhythmPalette(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
    );
    if (native != null && native.argb.length == RhythmFollower.lightCount) {
      return RhythmPalette(
        colors: [for (final c in native.argb) Color(c)],
        strength: native.strength,
      );
    }
    final weight = Float64List(_hues);
    final sums = Float64List(_hues * 3);
    var luma = 0.0;
    var colorfulness = 0.0;
    var count = 0;
    for (var i = 0; i + 3 < data.lengthInBytes; i += 4 * 5) {
      final r = data.getUint8(i) / 255;
      final g = data.getUint8(i + 1) / 255;
      final b = data.getUint8(i + 2) / 255;
      final high = math.max(r, math.max(g, b));
      final chroma = high - math.min(r, math.min(g, b));
      luma += 0.2126 * r + 0.7152 * g + 0.0722 * b;
      count++;
      if (chroma < 0.02) continue;
      final hue = high == r
          ? ((g - b) / chroma) % 6
          : high == g
          ? (b - r) / chroma + 2
          : (r - g) / chroma + 4;
      final bin = (hue / 6 * _hues).floor() % _hues;
      final w = chroma * high;
      colorfulness += w;
      weight[bin] += w;
      sums[bin * 3] += r * w;
      sums[bin * 3 + 1] += g * w;
      sums[bin * 3 + 2] += b * w;
    }
    if (count == 0) return neutral;
    // About as bright as the cover looks under the dimming layer.
    final behind = 0.5 * luma / count + 0.05;
    if (colorfulness / count < 0.02) {
      // Without hues of its own a faint tint tells the places apart: brighter
      // than the cover, or darker where white lyrics leave no room above.
      final tint = behind + (behind > 0.35 ? -0.10 : 0.28);
      return RhythmPalette(
        colors: [for (final color in neutral.colors) _withLuma(color, tint)],
        strength: neutral.strength,
      );
    }
    final glow = behind + (behind > 0.35 ? 0.05 : 0.17);

    final order = List<int>.generate(_hues, (i) => i)
      ..sort((a, b) => weight[b].compareTo(weight[a]));
    final picked = <int>[];
    for (final bin in order) {
      if (weight[bin] < 0.06 * colorfulness) break;
      final distinct = picked.every((other) {
        final apart = (bin - other).abs();
        return math.min(apart, _hues - apart) >= 2;
      });
      if (distinct) picked.add(bin);
      if (picked.length == RhythmFollower.lightCount) break;
    }
    final vivid = [
      for (final bin in picked)
        _vivid(
          sums[bin * 3] / weight[bin],
          sums[bin * 3 + 1] / weight[bin],
          sums[bin * 3 + 2] / weight[bin],
        ),
    ];
    // Where the cover itself has a light's color already, the light would
    // hardly show: with fewer than three hues the others lean to either side.
    final first = vivid.first;
    if (vivid.length < RhythmFollower.lightCount) vivid.add(_lean(first, 35));
    if (vivid.length < RhythmFollower.lightCount) vivid.add(_lean(first, -35));
    return RhythmPalette(
      colors: [for (final color in vivid) _withLuma(color.toColor(), glow)],
      strength: 0.65,
    );
  }

  static HSVColor _lean(HSVColor color, double degrees) =>
      color.withHue((color.hue + degrees) % 360);

  /// The same hue at full value and clearly colored, even from a pale cover.
  static HSVColor _vivid(double r, double g, double b) {
    final hsv = HSVColor.fromColor(
      Color.from(alpha: 1, red: r, green: g, blue: b),
    );
    return hsv
        .withValue(1)
        .withSaturation((hsv.saturation * 1.3).clamp(0.48, 0.85));
  }

  /// [color] made darker, or mixed with white, until it is as bright as
  /// [wanted], within what shows on black and what white text can stand on.
  static Color _withLuma(Color color, double wanted) {
    final target = wanted.clamp(0.26, 0.52);
    final luma = 0.2126 * color.r + 0.7152 * color.g + 0.0722 * color.b;
    return luma > target
        ? Color.lerp(const Color(0xFF000000), color, target / luma)!
        : Color.lerp(
            color,
            const Color(0xFFFFFFFF),
            (target - luma) / (1 - luma),
          )!;
  }

  /// Between two palettes, for easing from one cover to the next.
  static RhythmPalette lerp(RhythmPalette a, RhythmPalette b, double t) =>
      RhythmPalette(
        colors: [
          for (var i = 0; i < RhythmFollower.lightCount; i++)
            Color.lerp(a.colors[i], b.colors[i], t)!,
        ],
        strength: a.strength + (b.strength - a.strength) * t,
      );
}
