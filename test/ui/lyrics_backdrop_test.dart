import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_backdrop.dart';
import 'package:flutify_app/ui/widgets/apple_music_background.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_background.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppearanceProvider appearance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    appearance = AppearanceProvider(storage.preferences);
  });

  tearDown(() => appearance.dispose());

  // Appearance changes have a 300ms disk-write debounce; let it run out before
  // the test ends
  Future<void> flushSave(WidgetTester tester) =>
      tester.pump(const Duration(milliseconds: 300));

  // The flowing background has its own timers: unmount first, then wait for
  // the write debounce
  Future<void> finish(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await flushSave(tester);
  }

  // Player screen structure: the whole page forces the dark theme, and the
  // background reads the app's brightness
  Widget host(ThemeMode mode, {Brightness platform = Brightness.dark}) {
    appearance.update(appearance.settings.copyWith(themeMode: mode));
    return ChangeNotifierProvider<AppearanceProvider>.value(
      value: appearance,
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(platformBrightness: platform),
          child: Theme(
            data: ThemeData(
              brightness: Brightness.dark,
              extensions: [FlutifyTokens.fallback],
            ),
            child: const LyricsBackdrop(imageUrl: ''),
          ),
        ),
      ),
    );
  }

  final cases = <(String, ThemeMode, Brightness, bool)>[
    ('light theme', ThemeMode.light, Brightness.dark, false),
    ('dark theme', ThemeMode.dark, Brightness.light, true),
    ('system light', ThemeMode.system, Brightness.light, false),
    ('system dark', ThemeMode.system, Brightness.dark, true),
  ];

  for (final (name, mode, platform, dark) in cases) {
    testWidgets('native backdrop follows the app ($name), not the page theme', (
      tester,
    ) async {
      await tester.pumpWidget(host(mode, platform: platform));
      final background = tester.widget<AppleMusicBackground>(
        find.byType(AppleMusicBackground),
      );
      expect(background.dark, dark);
      await flushSave(tester);
    });

    testWidgets(
      'desktop backdrop follows the app ($name), not the page theme',
      (tester) async {
        debugDefaultTargetPlatformOverride = TargetPlatform.windows;
        try {
          await tester.pumpWidget(host(mode, platform: platform));
          final background = tester.widget<LiquidArtworkBackground>(
            find.byType(LiquidArtworkBackground),
          );
          expect(background.dark, dark);
          await finish(tester);
        } finally {
          debugDefaultTargetPlatformOverride = null;
        }
      },
    );
  }

  testWidgets('switching the app theme updates the open player backdrop', (
    tester,
  ) async {
    await tester.pumpWidget(host(ThemeMode.dark));
    expect(
      tester
          .widget<AppleMusicBackground>(find.byType(AppleMusicBackground))
          .dark,
      isTrue,
    );
    appearance.update(appearance.settings.copyWith(themeMode: ThemeMode.light));
    await tester.pump();
    expect(
      tester
          .widget<AppleMusicBackground>(find.byType(AppleMusicBackground))
          .dark,
      isFalse,
    );
    await flushSave(tester);
  });
}
