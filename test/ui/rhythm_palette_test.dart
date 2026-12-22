import 'dart:typed_data';

import 'package:flutify_app/services/audio/audio_rhythm.dart';
import 'package:flutify_app/ui/widgets/rhythm_palette.dart';
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';

ByteData _cover(List<Color> stripes) {
  final data = ByteData(stripes.length * 500 * 4);
  for (var i = 0; i < stripes.length * 500; i++) {
    final color = stripes[i ~/ 500];
    data
      ..setUint8(i * 4, (color.r * 255).round())
      ..setUint8(i * 4 + 1, (color.g * 255).round())
      ..setUint8(i * 4 + 2, (color.b * 255).round())
      ..setUint8(i * 4 + 3, 255);
  }
  return data;
}

double _hue(Color color) => HSVColor.fromColor(color).hue;

void main() {
  test('takes the most present hues of the cover', () {
    final palette = RhythmPalette.fromRgba(
      _cover(const [
        Color(0xFFC02020),
        Color(0xFFC02020),
        Color(0xFF2040C0),
        Color(0xFF808080),
      ]),
    );
    expect(palette.colors, hasLength(RhythmFollower.lightCount));
    expect(_hue(palette.colors[0]), closeTo(0, 8));
    expect(_hue(palette.colors[1]), closeTo(228, 8));
    // Only two hues: the third light leans away from the first.
    expect(_hue(palette.colors[2]), closeTo(35, 8));
  });

  double luma(Color c) => 0.2126 * c.r + 0.7152 * c.g + 0.0722 * c.b;

  test('even dark and blue covers give lights that show', () {
    for (final color in const [Color(0xFF200408), Color(0xFF000030)]) {
      final light = RhythmPalette.fromRgba(_cover([color])).colors.first;
      expect(luma(light), greaterThan(0.25), reason: '$color');
    }
  });

  test('pale covers get colorful lights that white lyrics stand on', () {
    final light = RhythmPalette.fromRgba(
      _cover(const [Color(0xFFF2DDE4)]),
    ).colors.first;
    expect(luma(light), inInclusiveRange(0.4, 0.53));
    expect(HSVColor.fromColor(light).saturation, greaterThan(0.35));
  });

  test('one-colored covers still get three lights that differ', () {
    for (final color in const [Color(0xFF781818), Color(0xFF2050A0)]) {
      final hues = RhythmPalette.fromRgba(
        _cover([color]),
      ).colors.map(_hue).toList();
      final hue = _hue(color);
      double apart(double a, double b) => (a - b + 540) % 360 - 180;
      expect(apart(hues[0], hue), closeTo(0, 3));
      expect(apart(hues[1], hue), closeTo(35, 3));
      expect(apart(hues[2], hue), closeTo(-35, 3));
    }
  });

  test('covers without color get faint tints that stand out', () {
    for (final (gray, step) in const [
      (Color(0xFF080808), 0.2),
      (Color(0xFF707070), 0.25),
      (Color(0xFFF4F4F4), -0.08),
    ]) {
      final behind = 0.5 * gray.r + 0.05;
      for (final light in RhythmPalette.fromRgba(_cover([gray])).colors) {
        final change = luma(light) - behind;
        expect(change / step, greaterThanOrEqualTo(0.95), reason: '$gray');
        expect(HSVColor.fromColor(light).saturation, lessThan(0.4));
      }
    }
  });
}
