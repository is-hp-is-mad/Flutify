import 'package:flutify_app/core/platform/flutify_platform.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/settings/widgets/accent_picker.dart';
import 'package:flutify_app/ui/screens/settings/widgets/glass_preview.dart';
import 'package:flutify_app/ui/widgets/cover_image.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// On HarmonyOS an opaque fill over the whole box of a rounded clip damages
/// what was drawn at the clip's corners (see `clipSafeFill`). The fault only
/// shows on a device, so these tests check that no such fill is drawn.
void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      theme: ThemeData(
        extensions: [
          FlutifyTokens.from(
            const AppearanceSettings(),
            const Color(0xFF1ED760),
          ),
        ],
      ),
      home: Scaffold(
        body: Center(child: SizedBox(width: 600, child: child)),
      ),
    ),
  );

  Iterable<Color> fillsIn(WidgetTester tester, Finder clip) => tester
      .widgetList<ColoredBox>(
        find.descendant(of: clip, matching: find.byType(ColoredBox)),
      )
      .map((box) => box.color);

  setUp(() => FlutifyPlatform.debugIsOhosOverride = true);
  tearDown(() => FlutifyPlatform.debugIsOhosOverride = null);

  testWidgets('accent swatches are drawn as circles, without a clip', (
    tester,
  ) async {
    await pump(
      tester,
      AccentPicker(
        selected: AccentPreset.values.first.color,
        onChanged: (_) {},
      ),
    );
    final picker = find.byType(AccentPicker);
    expect(
      find.descendant(of: picker, matching: find.byType(ClipOval)),
      findsNothing,
    );
    expect(fillsIn(tester, picker), isEmpty);

    final circles = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: picker, matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .toList();
    expect(circles.map((d) => d.shape), everyElement(BoxShape.circle));
    expect(
      circles.map((d) => d.color),
      containsAll([for (final p in AccentPreset.values) p.color]),
    );
  });

  testWidgets('the lyrics card background has no opaque fill', (tester) async {
    await pump(
      tester,
      SizedBox(
        height: 200,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(28),
          child: const LiquidArtworkBackground(imageUrl: '', animate: false),
        ),
      ),
    );
    final fills = fillsIn(tester, find.byType(LiquidArtworkBackground));
    expect(fills, isNotEmpty);
    expect(fills.map((c) => c.a), everyElement(lessThan(1)));
  });

  testWidgets('the glass preview has no opaque fill', (tester) async {
    await pump(tester, const GlassPreview());
    final fills = fillsIn(tester, find.byType(GlassPreview));
    expect(fills, isNotEmpty);
    expect(fills.map((c) => c.a), everyElement(lessThan(1)));
  });

  testWidgets('a round cover placeholder has no opaque fill', (tester) async {
    await pump(tester, const CoverImage(url: '', size: 48, circular: true));
    final fills = fillsIn(tester, find.byType(CoverImage));
    expect(fills, isNotEmpty);
    expect(fills.map((c) => c.a), everyElement(lessThan(1)));
  });

  testWidgets('other platforms keep the opaque fill', (tester) async {
    FlutifyPlatform.debugIsOhosOverride = false;
    await pump(tester, const CoverImage(url: '', size: 48, circular: true));
    expect(
      fillsIn(tester, find.byType(CoverImage)).map((c) => c.a),
      everyElement(1),
    );
  });
}
