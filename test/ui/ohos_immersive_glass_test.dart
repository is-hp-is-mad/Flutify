import 'package:flutify_app/core/platform/flutify_platform.dart';
import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/immersive/immersive_glass.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/theme/md3e_theme.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/settings/sections/glass_section.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_menu_field.dart';
import 'package:flutify_app/ui/screens/settings/widgets/settings_slider_tile.dart';
import 'package:flutify_app/ui/shell/mobile/immersive_bar_host.dart';
import 'package:flutify_app/ui/widgets/flutify_dialog.dart';
import 'package:flutify_app/ui/widgets/hyper_surface.dart';
import 'package:flutify_app/ui/widgets/menu/apple_more_menu_route.dart';
import 'package:flutify_app/ui/widgets/menu/desktop_menu.dart';
import 'package:flutify_app/ui/widgets/menu/mobile_menu.dart';
import 'package:flutify_app/ui/widgets/toast/app_toast.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_track_audio_source.dart';

/// HarmonyOS immersive light: which of Flutify's surfaces are handed to the
/// system, and that everything falls back to MD3E where the system can't draw
/// them. What the system draws is not visible to a Flutter test.
void main() {
  const channel = MethodChannel('com.flutify/immersive_glass');
  const md3e = AppearanceSettings();
  const hyper = AppearanceSettings(glassMaterial: GlassMaterial.hyper);
  final glass = ImmersiveGlass.instance;

  final calls = <MethodCall>[];
  Object? Function(MethodCall call) answer = (_) => null;

  List<Map<Object?, Object?>> sent(String method) => [
    for (final call in calls)
      if (call.method == method) call.arguments as Map<Object?, Object?>,
  ];

  Future<void> fromSystem(WidgetTester tester, String method, Object value) =>
      tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, value)),
        (_) {},
      );

  void setSystem(WidgetTester tester) {
    calls.clear();
    answer = (_) => null;
    FlutifyPlatform.debugIsOhosOverride = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      return call.method == 'isSupported' ? true : answer(call);
    });
    addTearDown(() {
      FlutifyPlatform.debugIsOhosOverride = null;
      glass.debugReset();
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        null,
      );
    });
  }

  Future<BuildContext> pump(
    WidgetTester tester, {
    AppearanceSettings settings = md3e,
    Widget Function(BuildContext context)? body,
  }) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: MD3ETheme.build(Brightness.light, settings, settings.accent),
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return body?.call(c) ?? const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return context;
  }

  testWidgets('It is no choice of material, and old picks become MD3E', (
    tester,
  ) async {
    setSystem(tester);
    expect(GlassMaterial.available, [
      GlassMaterial.liquid,
      GlassMaterial.hyper,
    ]);
    final saved = {...hyper.toJson(), 'glassMaterial': 'immersive'};
    expect(
      AppearanceSettings.fromJson(saved),
      hyper.copyWith(glassMaterial: GlassMaterial.liquid),
      reason: 'nothing else is lost',
    );
  });

  testWidgets('A system without the material keeps the MD3E look', (
    tester,
  ) async {
    setSystem(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (
      call,
    ) async {
      calls.add(call);
      if (call.method == 'isSupported') return false;
      fail('${call.method} must not reach a system without the material');
    });
    await glass.initialize();
    expect(FlutifyPlatform.supportsImmersiveGlass, isFalse);
    final context = await pump(tester);
    expect(context.tokens.useImmersiveGlass, isFalse);

    final answer = showConfirmDialog(
      context,
      title: '退出登录',
      message: '确定吗',
      confirmLabel: '退出',
    );
    await tester.pumpAndSettle();
    expect(find.byType(FlutifyDialog), findsOneWidget);
    await tester.tap(find.text('退出'));
    await tester.pumpAndSettle();
    expect(await answer, isTrue);
    AppToast.show(context, '已清除');
    await tester.pump();
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  testWidgets('A system that never answers, or an error, means no material', (
    tester,
  ) async {
    setSystem(tester);
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'immersive'),
    );
    await glass.initialize();
    expect(FlutifyPlatform.supportsImmersiveGlass, isFalse);
  });

  testWidgets('Power saving turns it off', (tester) async {
    setSystem(tester);
    await glass.initialize();
    for (final settings in [md3e, hyper]) {
      final tokens = FlutifyTokens.from(settings, settings.accent);
      expect(tokens.useImmersiveGlass, isTrue);
      expect(tokens.hyperMaterial, settings == hyper);
      expect(tokens.useNativeGlass, isFalse);
      expect(tokens.copyWith(powerSaving: true).useImmersiveGlass, isFalse);
    }

    final context = await pump(
      tester,
      settings: md3e.copyWith(powerSaving: true),
    );
    calls.clear();
    AppToast.show(context, '已清除');
    await tester.pump();
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
    expect(calls, isEmpty);
  });

  group('Bottom bar', () {
    Widget host(ValueChanged<int> onSelected) => Align(
      alignment: Alignment.bottomCenter,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
        child: ImmersiveBarHost(
          index: 1,
          labels: const ['首页', '搜索', '音乐库'],
          onSelected: onSelected,
          child: const SizedBox(
            key: ValueKey('flutter-bar'),
            height: 64,
            width: double.infinity,
            child: ColoredBox(color: Colors.white),
          ),
        ),
      ),
    );
    double opacity(WidgetTester tester) => tester
        .widget<AnimatedOpacity>(
          find.ancestor(
            of: find.byKey(const ValueKey('flutter-bar')),
            matching: find.byType(AnimatedOpacity),
          ),
        )
        .opacity;

    testWidgets('sits exactly on Flutter\'s, which leaves only when it shows', (
      tester,
    ) async {
      setSystem(tester);
      await glass.initialize();
      final tabs = <int>[];
      await pump(tester, body: (_) => host(tabs.add));
      await tester.pump();
      final bar = sent('showBar').single;
      final rect = tester.getRect(find.byKey(const ValueKey('flutter-bar')));
      expect(bar['x'], rect.left);
      expect(bar['y'], rect.top);
      expect(bar['width'], rect.width);
      expect(bar['height'], rect.height);
      expect(bar['index'], 1);
      expect(bar['labels'], ['首页', '搜索', '音乐库']);
      expect(bar['accent'], matches(RegExp(r'^#FF[0-9A-F]{6}$')));

      expect(opacity(tester), 1, reason: 'not on screen yet');
      await fromSystem(tester, 'barShown', true);
      await tester.pump();
      expect(opacity(tester), 0);
      await fromSystem(tester, 'tab', 2);
      expect(tabs, [2]);
      await tester.pumpAndSettle();
    });

    testWidgets('steps aside for a dialog and comes back after it', (
      tester,
    ) async {
      setSystem(tester);
      await glass.initialize();
      final context = await pump(tester, body: (_) => host((_) {}));
      await tester.pump();
      await fromSystem(tester, 'barShown', true);
      await tester.pumpAndSettle();
      calls.clear();

      showDialog<void>(
        context: context,
        builder: (_) => const Text('dialog'),
      ).ignore();
      await tester.pump();
      expect(opacity(tester), 1, reason: 'Flutter\'s bar is back at once');
      await tester.pump();
      expect([for (final c in calls) c.method], ['hideBar']);
      await tester.pumpAndSettle();

      Navigator.of(context, rootNavigator: true).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(sent('showBar'), isEmpty, reason: 'the dialog is still leaving');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      expect(sent('showBar'), hasLength(1));
      expect(opacity(tester), 1, reason: 'until the system says it shows');
    });

    testWidgets('goes with the page', (tester) async {
      setSystem(tester);
      await glass.initialize();
      await pump(tester, body: (_) => host((_) {}));
      await tester.pump();
      calls.clear();
      await pump(tester);
      expect([for (final c in calls) c.method], ['hideBar']);
      expect(glass.onTab, isNull);
      // An answer that arrives late must not hide a bar nobody replaced.
      await fromSystem(tester, 'barShown', true);
      expect(glass.barShown.value, isFalse);
    });
  });

  group('Menus', () {
    // The engine turns icons into images outside the test's own clock.
    Future<void> drawIcons(WidgetTester tester) async {
      for (var i = 0; i < 12; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
    }

    List<PopupMenuEntry<String>> items() => [
      DesktopMenu.heading('排序方式'),
      DesktopMenu.check('recent', '最近', checked: true),
      DesktopMenu.divider,
      DesktopMenu.item('delete', Icons.delete_rounded, '删除', enabled: false),
      const PopupMenuItem(value: 'plain', child: Text('普通')),
    ];

    testWidgets('are the system\'s and return what was chosen', (tester) async {
      setSystem(tester);
      await glass.initialize();
      answer = (_) => 4;
      final context = await pump(tester);
      final picked = DesktopMenu.show(context, const Offset(100, 200), items());
      await drawIcons(tester);
      expect(await picked, 'plain');
      final menu = sent('showMenu').single;
      final lines = (menu['items']! as List).cast<Map<Object?, Object?>>();
      expect(
        [for (final l in lines) l['label']],
        ['排序方式', '最近', '', '删除', '普通'],
      );
      expect(lines[0]['heading'], isTrue);
      expect(lines[0]['enabled'], isFalse);
      expect(lines[1]['checked'], isTrue);
      expect(lines[3]['enabled'], isFalse);
      expect(lines[3]['icon'], startsWith('data:image/png;base64,'));
      expect(find.byType(PopupMenuItem<String>), findsNothing);
    });

    testWidgets('open submenus under their title', (tester) async {
      setSystem(tester);
      await glass.initialize();
      answer = (_) => 1;
      final context = await pump(tester);
      final picked = AppleMoreMenu.show<String>(
        context,
        [
          MobileMenu.item('share', Icons.share_rounded, '分享'),
          MobileMenu.item('add', Icons.add_rounded, '加入歌单'),
        ],
        submenus: {
          'add': AppleSubmenu(
            title: '加入歌单',
            items: () => [
              MobileMenu.item('list', Icons.queue_music_rounded, '我的歌单'),
            ],
          ),
        },
      );
      await drawIcons(tester);
      expect(await picked, 'list');
      final menus = sent('showMenu');
      expect(menus, hasLength(2));
      final first = (menus[0]['items']! as List).cast<Map<Object?, Object?>>();
      expect(first[1]['submenu'], isTrue);
      final second = (menus[1]['items']! as List).cast<Map<Object?, Object?>>();
      expect(second[0]['label'], '加入歌单');
      expect(second[0]['heading'], isTrue);
    });

    testWidgets('wait for the items a submenu has to fetch', (tester) async {
      setSystem(tester);
      await glass.initialize();
      answer = (_) => sent('showMenu').length == 1 ? 0 : 2;
      final context = await pump(tester);
      var names = <String>[];
      final picked = AppleMoreMenu.show<String>(
        context,
        [MobileMenu.item('add', Icons.add_rounded, '加入歌单')],
        submenus: {
          'add': AppleSubmenu(
            title: '加入歌单',
            load: () async => names = ['账号歌单'],
            items: () => [
              MobileMenu.item('new', Icons.add_rounded, '新建歌单'),
              for (final name in names)
                MobileMenu.item(name, Icons.queue_music_rounded, name),
            ],
          ),
        },
      );
      await drawIcons(tester);
      expect(await picked, '账号歌单');
      expect(sent('showMenu'), hasLength(2));
    });

    testWidgets('stay Flutter\'s when the system can\'t show them', (
      tester,
    ) async {
      setSystem(tester);
      await glass.initialize();
      final context = await pump(tester);

      // A line that is not just an icon and text.
      final picked = DesktopMenu.show(context, const Offset(100, 200), [
        const PopupMenuItem(value: 'x', child: FlutterLogo()),
      ]);
      await tester.pumpAndSettle();
      expect(sent('showMenu'), isEmpty);
      await tester.tap(find.byType(FlutterLogo));
      await tester.pumpAndSettle();
      expect(await picked, 'x');

      // The system does not get the menu on screen.
      final failed = DesktopMenu.show(context, const Offset(100, 200), items());
      await drawIcons(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.text('最近'));
      await tester.pumpAndSettle();
      expect(await failed, 'recent');
      expect(sent('showMenu'), hasLength(1));

      // From then on Flutter's opens at once.
      answer = (_) => 1;
      DesktopMenu.show(context, const Offset(100, 200), items()).ignore();
      await tester.pumpAndSettle();
      expect(find.text('最近'), findsOneWidget);
      expect(sent('showMenu'), hasLength(1));
    });

    testWidgets('start again with Flutter\'s when a submenu fails', (
      tester,
    ) async {
      setSystem(tester);
      await glass.initialize();
      answer = (_) => sent('showMenu').length == 1 ? 0 : null;
      final context = await pump(tester);
      final picked = AppleMoreMenu.show<String>(
        context,
        [MobileMenu.item('add', Icons.add_rounded, '加入歌单')],
        submenus: {
          'add': AppleSubmenu(
            title: '加入歌单',
            items: () => [
              MobileMenu.item('list', Icons.queue_music_rounded, '我的歌单'),
            ],
          ),
        },
      );
      await drawIcons(tester);
      await tester.pumpAndSettle();
      expect(sent('showMenu'), hasLength(2));
      await tester.tap(find.text('加入歌单'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('我的歌单'));
      await tester.pumpAndSettle();
      expect(await picked, 'list');
    });

    testWidgets('serve the dropdowns of the settings', (tester) async {
      setSystem(tester);
      await glass.initialize();
      answer = (_) => 1;
      final chosen = <String>[];
      await pump(
        tester,
        body: (_) => Center(
          child: SizedBox(
            width: 300,
            child: SettingsMenuField<String>(
              semanticLabel: '材质',
              value: 'a',
              options: const [
                SettingsMenuOption(value: 'a', label: '甲'),
                SettingsMenuOption(value: 'b', label: '乙'),
              ],
              onChanged: chosen.add,
            ),
          ),
        ),
      );
      await tester.tap(find.byType(FilledButton));
      await tester.pumpAndSettle();
      expect(sent('showMenu'), hasLength(1));
      expect(chosen, ['b']);
      expect(find.text('乙'), findsNothing);
    });
  });

  testWidgets('Confirm dialogs are the system\'s', (tester) async {
    setSystem(tester);
    await glass.initialize();
    final context = await pump(tester);
    for (final reply in [true, false]) {
      answer = (_) => reply;
      expect(
        await showConfirmDialog(
          context,
          title: '退出登录',
          message: '确定吗',
          confirmLabel: '退出',
          destructive: true,
        ),
        reply,
      );
    }
    expect(find.byType(FlutifyDialog), findsNothing);
    final dialog = sent('confirm').first;
    expect(dialog['title'], '退出登录');
    expect(dialog['confirm'], '退出');
    expect(dialog['destructive'], isTrue);
  });

  testWidgets('Flutter asks when the system does not show its dialog', (
    tester,
  ) async {
    setSystem(tester);
    await glass.initialize();
    final context = await pump(tester);
    final confirmed = showConfirmDialog(
      context,
      title: '退出登录',
      message: '确定吗',
      confirmLabel: '退出',
    );
    await tester.pumpAndSettle();
    expect(sent('confirm'), hasLength(1));
    await tester.tap(find.text('退出'));
    await tester.pumpAndSettle();
    expect(await confirmed, isTrue);
  });

  testWidgets('Toasts are the system\'s unless they carry a button', (
    tester,
  ) async {
    setSystem(tester);
    await glass.initialize();
    answer = (_) => true;
    final context = await pump(tester);
    AppToast.show(context, '已清除');
    AppToast.plain(context, '已复制');
    await tester.pump();
    expect([for (final t in sent('toast')) t['message']], ['已清除', '已复制']);
    expect(find.byType(SnackBar), findsNothing);

    AppToast.show(context, '没有网络', actionLabel: '重试', onAction: () {});
    await tester.pumpAndSettle();
    expect(sent('toast'), hasLength(2));
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 8));

    answer = (_) => false;
    AppToast.show(context, '换回自己的');
    await tester.pumpAndSettle();
    expect(find.text('换回自己的'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 5));
  });

  group('Soft-light glass', () {
    testWidgets('hands its bar to the system', (tester) async {
      setSystem(tester);
      await glass.initialize();
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      ArtworkPalette.enabled = false;
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      await tester.pumpWidget(
        FlutifyApp(
          storageService: storage,
          audioEngine: FakeAudioPlayerService(),
          emePlayer: EmePlayer(),
          spotifyApiService: SpotifyApiService(storage.auth),
          trackAudioLoader: FakeTrackAudioSource(),
        ),
      );
      await tester.pump(const Duration(seconds: 1));
      final shell = tester.element(find.byType(MainShell));
      final appearance = shell.read<AppearanceProvider>();
      expect(sent('showBar'), isNotEmpty);

      calls.clear();
      appearance.update(hyper.copyWith(themeMode: ThemeMode.dark));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      final bar = sent('showBar').last;
      expect(bar['x'], 20);
      expect(bar['width'], 350);
      expect(bar['height'], 64);
      final modes = calls.where((c) => c.method == 'colorMode');
      expect(modes.single.arguments, 'dark');
      final surface = tester.getRect(
        find.descendant(
          of: find.byType(ImmersiveBarHost),
          matching: find.byType(HyperBlendSurface),
        ),
      );
      expect(surface.left, bar['x']);
      expect(surface.top, bar['y']);

      appearance.update(appearance.settings.copyWith(powerSaving: true));
      await tester.pump(const Duration(seconds: 1));
      expect(calls.last.method, isNot('showBar'));
      expect([for (final c in calls) c.method], contains('hideBar'));
      expect(find.byType(ImmersiveBarHost), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
    });

    testWidgets('hands its dropdowns to the system', (tester) async {
      setSystem(tester);
      await glass.initialize();
      answer = (_) => 1;
      final chosen = <String>[];
      await pump(
        tester,
        settings: hyper,
        body: (_) => Center(
          child: SettingsMenuField<String>(
            buttonKey: const ValueKey('field'),
            semanticLabel: '材质',
            value: 'a',
            options: const [
              SettingsMenuOption(value: 'a', label: '甲'),
              SettingsMenuOption(value: 'b', label: '乙'),
            ],
            onChanged: chosen.add,
          ),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('field')));
      await tester.pumpAndSettle();
      final lines = (sent('showMenu').single['items']! as List)
          .cast<Map<Object?, Object?>>();
      expect([for (final l in lines) l['checked']], [true, false]);
      expect(chosen, ['b']);
    });
  });

  testWidgets('Settings say whether it works on this device', (tester) async {
    setSystem(tester);
    SharedPreferences.setMockInitialValues({});
    final prefs = (await StorageService.init()).preferences;
    final appearance = AppearanceProvider(prefs);

    Future<AppLocalizations> settings() async {
      late AppLocalizations l10n;
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: appearance,
          child: MaterialApp(
            key: UniqueKey(),
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: appearance.theme(Brightness.light),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Builder(
                  builder: (context) {
                    l10n = context.l10n;
                    return const GlassSection();
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      return l10n;
    }

    var l10n = await settings();
    expect(find.text(l10n.settingsImmersiveGlassUnsupported), findsOneWidget);
    await glass.initialize();
    l10n = await settings();
    expect(find.text(l10n.settingsImmersiveGlassNote), findsOneWidget);
    expect(find.byType(SettingsSliderTile), findsNWidgets(2));
    appearance.update(appearance.settings.copyWith(powerSaving: true));
    l10n = await settings();
    expect(find.text(l10n.settingsImmersiveGlassPowerSaving), findsOneWidget);
    FlutifyPlatform.debugIsOhosOverride = false;
    l10n = await settings();
    expect(find.text(l10n.settingsImmersiveGlassPowerSaving), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    appearance.dispose();
  });
}
