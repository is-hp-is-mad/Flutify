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
    // Only two hues: the third light repeats the first.
    expect(palette.colors[2], palette.colors[0]);
  });

  test('even dark and blue covers give lights that show', () {
    for (final color in const [Color(0xFF200408), Color(0xFF000030)]) {
      final light = RhythmPalette.fromRgba(_cover([color])).colors.first;
      final luma = 0.2126 * light.r + 0.7152 * light.g + 0.0722 * light.b;
      expect(luma, greaterThan(0.27), reason: '$color');
    }
  });

  test('bright covers get weaker lights, gray ones neutral colors', () {
    final white = RhythmPalette.fromRgba(_cover(const [Color(0xFFF4F4F4)]));
    final black = RhythmPalette.fromRgba(_cover(const [Color(0xFF080808)]));
    expect(white.strength, lessThan(0.5));
    expect(black.strength, greaterThan(0.9));
    expect(white.colors, RhythmPalette.neutral.colors);
  });
}
