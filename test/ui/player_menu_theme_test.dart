import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/player_scene_chrome.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_background.dart';
import 'package:flutify_app/ui/widgets/menu/apple_more_menu_route.dart';
import 'package:flutify_app/ui/widgets/menu/desktop_menu.dart';
import 'package:flutify_app/ui/widgets/menu/mobile_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The whole player screen uses the dark theme, but the ⋯ menu must follow
/// the app's brightness like the album page does.
void main() {
  late AppearanceProvider appearance;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    appearance = AppearanceProvider(storage.preferences);
  });

  tearDown(() => appearance.dispose());

  Future<void> openMenu(WidgetTester tester, ThemeMode mode) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    appearance.update(appearance.settings.copyWith(themeMode: mode));
    await tester.pumpWidget(
      ChangeNotifierProvider<AppearanceProvider>.value(
        value: appearance,
        child: MaterialApp(
          home: Theme(
            // Same as FullPlayerSheet: the whole page forces dark
            data: ThemeData(
              brightness: Brightness.dark,
              extensions: [FlutifyTokens.fallback],
            ),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topRight,
                child: AppleMoreMenuSource(
                  child: PlayerMenuTheme(
                    child: Builder(
                      builder: (context) => IconButton(
                        key: const ValueKey('more'),
                        icon: const Icon(Icons.more_horiz),
                        color: Colors.white,
                        onPressed: () => AppleMoreMenu.show<String>(context, [
                          MobileMenu.item('add', Icons.add, 'Add to Playlist'),
                        ]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('more')));
    await tester.pumpAndSettle();
  }

  Brightness menuBrightness(WidgetTester tester) =>
      Theme.of(tester.element(find.text('Add to Playlist'))).brightness;

  testWidgets('light app: the player menu is light like the album page', (
    tester,
  ) async {
    await openMenu(tester, ThemeMode.light);
    expect(menuBrightness(tester), Brightness.light);
    // The ⋯ button itself is still white
    expect(
      tester.widget<IconButton>(find.byKey(const ValueKey('more'))).color,
      Colors.white,
    );
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('dark app: the player menu stays dark', (tester) async {
    await openMenu(tester, ThemeMode.dark);
    expect(menuBrightness(tester), Brightness.dark);
    await tester.pump(const Duration(milliseconds: 300));
  });

  // Desktop widths (macOS / Windows / Linux wide windows, tablet landscape):
  // ⋯ uses DesktopMenu instead of the morphing menu
  group('desktop width', () {
    tearDown(() => LiquidArtworkBackground.luminance.value = null);

    Future<void> openDesktopMenu(
      WidgetTester tester,
      ThemeMode mode, {
      GlassMaterial material = GlassMaterial.liquid,
    }) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      appearance.update(
        appearance.settings.copyWith(themeMode: mode, glassMaterial: material),
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<AppearanceProvider>.value(
          value: appearance,
          child: MaterialApp(
            theme: appearance.theme(Brightness.light),
            darkTheme: appearance.theme(Brightness.dark),
            themeMode: mode,
            home: Theme(
              // Player screen: the whole page forces dark and sits inside GlassMenuScope
              data: appearance.theme(Brightness.dark),
              child: GlassMenuScope(
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.topRight,
                    child: PlayerMenuTheme(
                      child: Builder(
                        builder: (context) => IconButton(
                          key: const ValueKey('more'),
                          icon: const Icon(Icons.more_horiz),
                          color: Colors.white,
                          onPressed: () => DesktopMenu.show<String>(
                            context,
                            DesktopMenu.anchorOf(context),
                            [
                              DesktopMenu.item(
                                'add',
                                Icons.add,
                                'Add to Playlist',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('more')));
      await tester.pumpAndSettle();
    }

    Brightness schemeBrightness(WidgetTester tester) => Theme.of(
      tester.element(find.text('Add to Playlist')),
    ).colorScheme.brightness;

    testWidgets('glass menu is light in a light app', (tester) async {
      await openDesktopMenu(tester, ThemeMode.light);
      expect(schemeBrightness(tester), Brightness.light);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('glass menu stays dark in a dark app', (tester) async {
      await openDesktopMenu(tester, ThemeMode.dark);
      expect(schemeBrightness(tester), Brightness.dark);
      await tester.pump(const Duration(milliseconds: 300));
    });

    testWidgets('hyper menu follows the app, not the artwork brightness', (
      tester,
    ) async {
      // Dark cover + light app: it used to flip to dark based on cover brightness
      LiquidArtworkBackground.luminance.value = 0.1;
      await openDesktopMenu(
        tester,
        ThemeMode.light,
        material: GlassMaterial.hyper,
      );
      expect(schemeBrightness(tester), Brightness.light);
      await tester.tapAt(const Offset(10, 790));
      await tester.pumpAndSettle();

      // Light cover + dark app: it used to flip to light
      LiquidArtworkBackground.luminance.value = 0.6;
      await openDesktopMenu(
        tester,
        ThemeMode.dark,
        material: GlassMaterial.hyper,
      );
      expect(schemeBrightness(tester), Brightness.dark);
      await tester.pump(const Duration(milliseconds: 300));
    });
  });
}
