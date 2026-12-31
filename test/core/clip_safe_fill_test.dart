import 'dart:ui';

import 'package:flutify_app/core/platform/flutify_platform.dart';
import 'package:flutify_app/core/render/clip_safe_fill.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  tearDown(() => FlutifyPlatform.debugIsOhosOverride = null);

  test('keeps the color as it is outside HarmonyOS', () {
    FlutifyPlatform.debugIsOhosOverride = false;
    const color = Color(0xFF14141A);
    expect(clipSafeFill(color), same(color));
  });

  test('keeps blending on for an opaque fill on HarmonyOS', () {
    FlutifyPlatform.debugIsOhosOverride = true;
    final fill = clipSafeFill(const Color(0xFF14141A));
    // Impeller only turns blending off at an alpha of exactly 1.
    expect(fill.a, lessThan(1));
    expect(fill.toARGB32(), 0xFE14141A);
  });

  test('leaves translucent fills alone on HarmonyOS', () {
    FlutifyPlatform.debugIsOhosOverride = true;
    const color = Color(0x66000000);
    expect(clipSafeFill(color), same(color));
  });
}
