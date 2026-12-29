import 'dart:async';

import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/theme/md3e_theme.dart';
import 'package:flutify_app/ui/screens/settings/sections/glass_section.dart';
import 'package:flutify_app/ui/screens/settings/sections/motion_section.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_slider_tile.dart';
import 'package:flutify_app/ui/shell/mobile/ios_glass_navigation.dart';
import 'package:flutify_app/ui/widgets/app_modal.dart';
import 'package:flutify_app/ui/widgets/flutify_dialog.dart';
import 'package:flutify_app/ui/widgets/menu/desktop_menu.dart';
import 'package:flutify_app/ui/widgets/mini_player_frame.dart';
import 'package:flutify_app/ui/widgets/native_glass.dart';
import 'package:flutify_app/ui/widgets/toast/app_toast.dart';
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

  Future<BuildContext> host(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    AppearanceSettings settings = native,
  }) async {
    mockUIKit(tester);
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: MD3ETheme.build(brightness, settings, settings.accent),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return context;
  }

  bool dark(WidgetTester tester) =>
      (tester.widget<UiKitView>(find.byType(UiKitView)).creationParams
              as Map)['dark']
          as bool;

  testWidgets('Dialogs, sheets and toasts each sit on one piece of glass', (
    tester,
  ) async {
    final context = await host(tester);
    unawaited(
      showAppDialog<void>(
        context: context,
        builder: (_) =>
            const FlutifyDialog(title: 'Title', content: Text('Body')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsOneWidget);
    expect(dark(tester), isFalse);
    // The glass is exactly as large as the dialog.
    expect(
      tester.getRect(find.byType(UiKitView)),
      tester.getRect(find.byType(NativeGlass)),
    );
    Navigator.of(context).pop();
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNothing);

    unawaited(
      showAppBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (_) => const SizedBox(height: 200, child: Text('Sheet')),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsOneWidget);
    // Floats off the three edges it is near.
    final sheet = tester.getRect(find.byType(UiKitView));
    final screen = tester.getRect(find.byType(Scaffold).first);
    expect(sheet.bottom, screen.bottom - 8);
    expect(sheet.width, lessThanOrEqualTo(screen.width - 16));
    Navigator.of(context).pop();
    await tester.pumpAndSettle();

    var undone = false;
    AppToast.show(
      context,
      'Removed',
      actionLabel: 'Undo',
      onAction: () => undone = true,
    );
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsOneWidget);
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(undone, isTrue);
    expect(find.byType(UiKitView), findsNothing);
  }, variant: ios);

  testWidgets('Popup menus: one glass for all rows, dark over the player', (
    tester,
  ) async {
    final context = await host(tester);
    final picked = DesktopMenu.show<int>(context, const Offset(40, 60), [
      DesktopMenu.item(1, Icons.play_arrow, 'Play'),
      DesktopMenu.item(2, Icons.queue, 'Queue'),
    ]);
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsOneWidget);
    expect(dark(tester), isFalse);
    await tester.tap(find.text('Queue'));
    await tester.pumpAndSettle();
    expect(await picked, 2);

    late BuildContext player;
    await tester.pumpWidget(
      MaterialApp(
        theme: MD3ETheme.build(Brightness.light, native, native.accent),
        home: Scaffold(
          body: GlassMenuScope(
            child: Builder(
              builder: (c) {
                player = c;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      ),
    );
    unawaited(
      DesktopMenu.show<int>(player, const Offset(40, 60), [
        DesktopMenu.item(1, Icons.play_arrow, 'Play'),
      ]),
    );
    await tester.pumpAndSettle();
    expect(dark(tester), isTrue);
  }, variant: ios);

  testWidgets('Page bars get a glass back button only where back leads', (
    tester,
  ) async {
    final context = await host(tester);
    expect(nativeGlassBackButton(context), isNull);
    unawaited(
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(kToolbarHeight),
              child: Builder(
                builder: (c) => AppBar(
                  leadingWidth: nativeGlassLeadingWidth(c),
                  leading: nativeGlassBackButton(c),
                ),
              ),
            ),
            body: const Text('Second page'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final button = find.byType(NativeGlassButton);
    expect(tester.getSize(button), const Size.square(44));
    expect(tester.getTopLeft(button).dx, 16, reason: 'the page margin');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Second page'), findsNothing);
  }, variant: ios);

  testWidgets(
    'A brightness change goes to the live view instead of a new one',
    (tester) async {
      final created = <int>[];
      final updates = <Map<Object?, Object?>>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
        call,
      ) async {
        if (call.method == 'create') {
          final id = (call.arguments as Map)['id'] as int;
          created.add(id);
          messenger.setMockMethodCallHandler(
            MethodChannel('com.flutify/native_glass_$id'),
            (call) async {
              updates.add(call.arguments as Map<Object?, Object?>);
              return null;
            },
          );
        }
        return null;
      });
      Widget glass(Brightness brightness) => Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: NativeGlass(
            borderRadius: BorderRadius.circular(20),
            brightness: brightness,
            child: const SizedBox.square(dimension: 40),
          ),
        ),
      );
      await tester.pumpWidget(glass(Brightness.dark));
      await tester.pumpAndSettle();
      expect(created, hasLength(1));
      expect(updates, isEmpty);
      await tester.pumpWidget(glass(Brightness.light));
      await tester.pumpAndSettle();
      expect(created, hasLength(1));
      expect(updates, [
        {'dark': false, 'radius': 20.0},
      ]);
    },
    variant: ios,
  );

  testWidgets('The other materials keep their own surfaces', (tester) async {
    final context = await host(tester, settings: AppearanceSettings.defaults);
    unawaited(
      showAppDialog<void>(
        context: context,
        builder: (_) => const FlutifyDialog(title: 'Title'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(UiKitView), findsNothing);
    expect(nativeGlassBackButton(context), isNull);
  }, variant: ios);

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
