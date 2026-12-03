import 'package:flutify_app/core/theme/flutify_tokens.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/player/player_scene_chrome.dart';
import 'package:flutify_app/ui/widgets/menu/apple_more_menu_route.dart';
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
}
