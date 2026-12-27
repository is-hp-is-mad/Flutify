import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/settings/sections/glass_section.dart';
import 'package:flutify_app/ui/screens/settings/sections/motion_section.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_slider_tile.dart';
import 'package:flutify_app/ui/shell/mobile/ios_glass_navigation.dart';
import 'package:flutify_app/ui/widgets/mini_player_frame.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const ios = TargetPlatformVariant({TargetPlatform.iOS});
  const native = AppearanceSettings(glassMaterial: GlassMaterial.native);

  void mockUIKit(WidgetTester tester) {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform_views,
      (call) async => null,
    );
  }

  testWidgets(
    'Only iOS offers native glass and restores it from backups',
    (tester) async {
      final saved = AppearanceSettings.fromJson(native.toJson());
      final supported = GlassMaterial.available.contains(GlassMaterial.native);
      expect(supported, defaultTargetPlatform == TargetPlatform.iOS);
      expect(
        saved.glassMaterial,
        supported ? GlassMaterial.native : GlassMaterial.liquid,
      );
      final tokens = FlutifyTokens.from(native, native.accent);
      expect(tokens.useNativeGlass, supported);
      expect(tokens.copyWith(powerSaving: true).useNativeGlass, isFalse);
      expect(tokens.lerp(FlutifyTokens.fallback, 1).useNativeGlass, isFalse);
    },
    variant: TargetPlatformVariant.all(),
  );

  testWidgets(
    'Selecting native glass updates preview, hides sliders and persists',
    (tester) async {
      mockUIKit(tester);
      SharedPreferences.setMockInitialValues({});
      final prefs = (await StorageService.init()).preferences;
      final appearance = AppearanceProvider(prefs);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: appearance,
          child: Consumer<AppearanceProvider>(
            builder: (_, provider, _) => MaterialApp(
              locale: const Locale('en'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: provider.theme(Brightness.dark),
              home: const Scaffold(
                body: SingleChildScrollView(child: GlassSection()),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSliderTile), findsNWidgets(2));
      await tester.tap(find.text('MD3E'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(MenuItemButton, 'Native Liquid Glass'),
      );
      await tester.pumpAndSettle();
      expect(find.byType(SettingsSliderTile), findsNothing);
      final glass = tester.widget<UiKitView>(find.byType(UiKitView));
      expect(glass.viewType, 'com.flutify/native_glass');
      expect((glass.creationParams as Map)['dark'], true);
      appearance.update(appearance.settings.copyWith(powerSaving: true));
      await tester.pumpAndSettle();
      expect(find.byType(UiKitView), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      appearance.dispose();
      expect(
        AppearanceProvider(prefs).settings.glassMaterial,
        GlassMaterial.native,
      );
    },
    variant: ios,
  );

  testWidgets(
    'Scroll folding defaults on for existing settings and can be disabled',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final prefs = (await StorageService.init()).preferences;
      final appearance = AppearanceProvider(prefs);
      expect(AppearanceSettings.fromJson({}).collapseMiniPlayer, isTrue);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: appearance,
          child: const MaterialApp(
            locale: Locale('en'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: SingleChildScrollView(child: MotionSection())),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Collapse mini player on scroll'));
      await tester.pumpAndSettle();
      expect(appearance.settings.collapseMiniPlayer, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      appearance.dispose();
      final restored = AppearanceProvider(prefs);
      expect(restored.settings.collapseMiniPlayer, isFalse);
      restored.dispose();
    },
    variant: ios,
  );

  testWidgets(
    'Navigation and player content remain tappable over native views',
    (tester) async {
      mockUIKit(tester);
      var selected = 0;
      var opened = false;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          theme: ThemeData(
            extensions: [FlutifyTokens.from(native, native.accent)],
          ),
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MiniPlayerSurface(
                      background: Colors.black,
                      shape: const StadiumBorder(),
                      child: TextButton(
                        onPressed: () => opened = true,
                        child: const Text('Play'),
                      ),
                    ),
                    IosGlassNavigation(
                      index: 0,
                      onSelected: (i) => selected = i,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byType(UiKitView), findsNWidgets(2));
      await tester.tap(find.text('Search'));
      expect(selected, 1);
      await tester.tap(find.text('Play'));
      expect(opened, isTrue);
    },
    variant: ios,
  );
}
