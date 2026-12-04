import 'package:flutify_app/core/theme/flutify_tokens.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/player/player_scene_chrome.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_background.dart';
import 'package:flutify_app/ui/widgets/menu/apple_more_menu_route.dart';
import 'package:flutify_app/ui/widgets/menu/desktop_menu.dart';
import 'package:flutify_app/ui/widgets/menu/mobile_menu.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 播放页整页是深色主题，⋯ 菜单却要和专辑页一样跟应用深浅走。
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
            // 与 FullPlayerSheet 相同：整页强制深色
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
    // ⋯ 按钮本身仍是白色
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

  // 桌面宽度（macOS / Windows / Linux 宽窗口、平板横屏）：⋯ 走 DesktopMenu 而不是形变菜单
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
              // 播放页：整页强制深色，且处在 GlassMenuScope 里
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
      // 暗封面 + 浅色应用：以前按封面亮度翻成深色
      LiquidArtworkBackground.luminance.value = 0.1;
      await openDesktopMenu(
        tester,
        ThemeMode.light,
        material: GlassMaterial.hyper,
      );
      expect(schemeBrightness(tester), Brightness.light);
      await tester.tapAt(const Offset(10, 790));
      await tester.pumpAndSettle();

      // 亮封面 + 深色应用：以前翻成浅色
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
