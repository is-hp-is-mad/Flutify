import 'dart:async';
import 'dart:convert';

import 'package:flutify_app/app/flutify_app.dart';
import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutify_app/providers/auth_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/onboarding/onboarding_prompt.dart';
import 'package:flutify_app/ui/screens/onboarding/onboarding_screen.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'package:flutify_app/ui/shell/desktop/desktop_window.dart';
import 'package:flutify_app/ui/shell/desktop/window_caption_buttons.dart';
import 'package:flutify_app/ui/shell/desktop/window_frame.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_home.dart';
import '../support/open_settings.dart';

/// Onboarding: pops up once automatically after a fresh sign-in (not when
/// already signed in at startup), can be skipped, each page's toggles write
/// preferences immediately, and it can be reopened from settings.
void main() {
  late StorageService storage;

  Future<void> settle(WidgetTester tester, [int frames = 8]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> pumpApp(
    WidgetTester tester, {
    bool signedIn = false,
    bool showOnboarding = true,
    bool freshStorage = true,
    Future<void> Function(StorageService storage)? seed,
  }) async {
    tester.view.physicalSize = const Size(500, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    ArtworkPalette.enabled = false;
    if (freshStorage) {
      SharedPreferences.setMockInitialValues({});
      storage = await StorageService.init();
      if (signedIn) {
        await storage.auth.markDesktopSession();
        await storage.auth.setRefreshToken('synthetic-refresh');
        await storage.auth.setUsername('synthetic-user');
        await storage.auth.setDisplayName('Synthetic User');
      }
      await seed?.call(storage);
    }
    await tester.pumpWidget(
      FlutifyApp(
        key: UniqueKey(),
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(
          storage.auth,
          homeFeed: signedIn ? SampleHome.feed : null,
        ),
        trackAudioLoader: FakeTrackAudioSource(),
        showOnboarding: showOnboarding,
      ),
    );
    await settle(tester);
  }

  /// When already signed in at startup it does not pop up automatically, so
  /// page-walking cases open onboarding directly.
  Future<void> openGuide(WidgetTester tester) async {
    unawaited(OnboardingScreen.open(tester.element(find.byType(MainShell))));
    await settle(tester);
  }

  AppPreferences savedPrefs() =>
      AppPreferences.decode(storage.preferences.preferencesJson);

  Future<void> next(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await settle(tester, 6);
  }

  Future<void> tapText(WidgetTester tester, String text) async {
    await tester.ensureVisible(find.text(text).last);
    await settle(tester, 2);
    await tester.tap(find.text(text).last);
    await settle(tester, 4);
  }

  tearDown(() => OnboardingScreen.debugPlatform = null);

  testWidgets('启动时已登录（老用户更新后）不自动弹', (tester) async {
    await pumpApp(tester, signedIn: true);
    expect(find.byType(MainShell), findsOneWidget);
    expect(find.byType(OnboardingScreen), findsNothing);
    expect(storage.preferences.onboardingDone, isFalse);
  });

  testWidgets('未登录不弹；测试 / 自测装配（showOnboarding 关）也不弹', (tester) async {
    await pumpApp(tester);
    expect(find.byType(OnboardingScreen), findsNothing);
    expect(storage.preferences.onboardingDone, isFalse);

    await pumpApp(tester, signedIn: true, showOnboarding: false);
    expect(find.byType(OnboardingScreen), findsNothing);
  });

  testWidgets('登录时主界面被登录页盖着：先等，回到最上层再弹', (tester) async {
    final store = PreferencesStore(MemoryKeyValueStore());
    final preferences = PreferencesProvider(store);
    final appearance = AppearanceProvider(store);
    final auth = _FakeAuth();
    final navigatorKey = GlobalKey<NavigatorState>();
    OnboardingPromptBinding.retryDelay = const Duration(milliseconds: 200);
    addTearDown(
      () => OnboardingPromptBinding.retryDelay = const Duration(
        milliseconds: 600,
      ),
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PreferencesProvider>.value(value: preferences),
          ChangeNotifierProvider<AppearanceProvider>.value(value: appearance),
          ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ],
        child: MaterialApp(
          navigatorKey: navigatorKey,
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const OnboardingPromptBinding(
            child: Scaffold(body: Text('home')),
          ),
        ),
      ),
    );
    unawaited(
      navigatorKey.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('login')),
        ),
      ),
    );
    await settle(tester, 4);

    auth.signIn();
    await settle(tester, 6);
    expect(find.byType(OnboardingScreen), findsNothing);

    navigatorKey.currentState!.pop();
    await settle(tester, 8);
    expect(find.byType(OnboardingScreen), findsOneWidget);

    // Further sign-in state changes after it pops up don't stack a second layer
    auth.signIn();
    await settle(tester, 4);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await settle(tester, 6);
    expect(preferences.onboardingDone, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('启动时已登录不弹；退出后重新登录算新登录，弹一次并记住', (tester) async {
    final store = PreferencesStore(MemoryKeyValueStore());
    final preferences = PreferencesProvider(store);
    final appearance = AppearanceProvider(store);
    final auth = _FakeAuth()..signIn();

    Widget app() => MultiProvider(
      providers: [
        ChangeNotifierProvider<PreferencesProvider>.value(value: preferences),
        ChangeNotifierProvider<AppearanceProvider>.value(value: appearance),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const OnboardingPromptBinding(
          child: Scaffold(body: Text('home')),
        ),
      ),
    );

    await tester.pumpWidget(app());
    await settle(tester, 6);
    expect(find.byType(OnboardingScreen), findsNothing);

    auth.logOut();
    await settle(tester, 2);
    auth.signIn();
    await settle(tester, 8);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('onboarding-skip')));
    await settle(tester, 6);
    expect(preferences.onboardingDone, isTrue);

    // Once completed, signing in again does not show it again
    auth.logOut();
    await settle(tester, 2);
    auth.signIn();
    await settle(tester, 8);
    expect(find.byType(OnboardingScreen), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('走完各页：开关即时写入偏好，最后一页「开始使用」关闭并记住', (tester) async {
    OnboardingScreen.debugPlatform = TargetPlatform.android;
    await pumpApp(tester, signedIn: true);
    await openGuide(tester);
    expect(find.bySemanticsLabel('第 1 步，共 5 步'), findsOneWidget);

    // Appearance: switching the material to soft glass takes effect on the spot
    await tapText(tester, '柔光玻璃（Beta）');
    await settle(tester, 4);
    expect(
      storage.preferences.appearanceJson,
      contains('"glassMaterial":"hyper"'),
    );
    expect(find.byType(OnboardingScreen), findsOneWidget);

    // Connect: on by default; turning it off updates the status row
    await next(tester);
    expect(find.text('Spotify 畅联功能'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('onboarding-connect-status')),
      findsOneWidget,
    );
    expect(find.text('设备名称'), findsOneWidget);
    await tapText(tester, '启用 Spotify Connect');
    expect(savedPrefs().connectEnabled, isFalse);
    expect(find.text('已关闭，其他设备看不到本机'), findsOneWidget);
    expect(find.text('设备名称'), findsNothing);
    await tapText(tester, '启用 Spotify Connect');
    expect(savedPrefs().connectEnabled, isTrue);

    // Playback: phones get swipe gestures
    await next(tester);
    expect(find.text('默认循环方式'), findsOneWidget);
    expect(find.text('右滑下个播放'), findsOneWidget);
    await tapText(tester, '右滑下个播放');
    expect(savedPrefs().swipeToPlayNext, isTrue);

    // Lyrics: turning on rich lyrics reveals the word sweep toggle
    await next(tester);
    expect(find.text('逐字卡拉 OK 与富动效'), findsNothing);
    await tapText(tester, 'Apple Music 逐句 / 逐字歌词');
    expect(savedPrefs().richLyricsEnabled, isTrue);
    expect(find.text('逐字卡拉 OK 与富动效'), findsOneWidget);

    // On phones without the Bluetooth lyrics bridge (in tests) there is no "This
    // device" page; it goes straight to the finish page
    await next(tester);
    expect(find.text('都设好了'), findsOneWidget);
    expect(find.byKey(const ValueKey('onboarding-skip')), findsNothing);
    expect(find.text('开始使用'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('onboarding-next')));
    await settle(tester);
    expect(find.byType(OnboardingScreen), findsNothing);
    expect(storage.preferences.onboardingDone, isTrue);
  });

  testWidgets('外观页能直接选强调色，歌词页能选对齐、字号和来源顺序', (tester) async {
    await pumpApp(tester, signedIn: true);
    await openGuide(tester);

    final accent = find.byKey(const ValueKey('onboarding-accent'));
    expect(accent, findsOneWidget);
    final swatches = find.descendant(
      of: accent,
      matching: find.byType(GestureDetector),
    );
    await tester.tap(swatches.at(AccentPreset.violet.index));
    await settle(tester, 4);
    final appearance = tester
        .element(find.byType(OnboardingScreen))
        .read<AppearanceProvider>();
    expect(appearance.settings.accent, AccentPreset.violet.color);

    await next(tester);
    await next(tester);
    await next(tester);
    expect(find.text('歌词'), findsWidgets);
    expect(find.text('歌词字号'), findsOneWidget);
    await tapText(tester, '居中');
    expect(savedPrefs().lyricsAlign, LyricsAlign.center);

    // Lyrics source order: the same list as in settings; drag LRCLIB to the top
    final order = find.byKey(const ValueKey('onboarding-lyrics-source-order'));
    expect(order, findsOneWidget);
    await tester.ensureVisible(order);
    await settle(tester, 4);
    final handles = find.descendant(
      of: order,
      matching: find.byIcon(Icons.drag_handle_rounded),
    );
    expect(handles, findsNWidgets(4));
    final gesture = await tester.startGesture(tester.getCenter(handles.last));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
      await gesture.moveBy(const Offset(0, -80));
    }
    await tester.pump(const Duration(milliseconds: 50));
    await gesture.up();
    await settle(tester, 6);
    expect(savedPrefs().lyricsSourceOrder.first, LyricsSource.lrclib);
  });

  testWidgets('Windows 宽窗口：「跳过」在左下角，离窗口按钮远', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    DesktopWindow.debugEnabledOverride = true;
    DesktopWindow.debugMacNativeWindowOverride = false;
    addTearDown(() {
      DesktopWindow.debugEnabledOverride = null;
      DesktopWindow.debugMacNativeWindowOverride = null;
    });
    const channel = MethodChannel('window_manager');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => false);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final store = PreferencesStore(MemoryKeyValueStore());
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<PreferencesProvider>(
            create: (_) => PreferencesProvider(store),
          ),
          ChangeNotifierProvider<AppearanceProvider>(
            create: (_) => AppearanceProvider(store),
          ),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          builder: (context, child) => WindowFrame(child: child!),
          home: const OnboardingScreen(),
        ),
      ),
    );
    await settle(tester, 4);

    final buttons = tester.getRect(find.byType(WindowCaptionButtons));
    final skip = tester.getRect(find.byKey(const ValueKey('onboarding-skip')));
    final nextButton = tester.getRect(
      find.byKey(const ValueKey('onboarding-next')),
    );
    expect(buttons.right, 1400);
    // "Skip" is in the bottom-left corner, in the same row as "Next", far from
    // the window buttons in the top-right corner
    expect(skip.overlaps(buttons), isFalse);
    expect(skip.top, greaterThan(buttons.bottom + 200));
    expect(skip.center.dy, moreOrLessEquals(nextButton.center.dy, epsilon: 1));
    expect(skip.right, lessThan(nextButton.left));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('上一步回到前一页', (tester) async {
    await pumpApp(tester, signedIn: true);
    await openGuide(tester);
    expect(find.byKey(const ValueKey('onboarding-back')), findsNothing);
    await next(tester);
    expect(find.text('Spotify 畅联功能'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('onboarding-back')));
    await settle(tester, 6);
    expect(find.text('选个顺眼的外观'), findsOneWidget);
  });

  testWidgets('桌面平台多一页「这台设备」（记住窗口），手机手势不出现', (tester) async {
    OnboardingScreen.debugPlatform = TargetPlatform.linux;
    await pumpApp(tester, signedIn: true);
    await openGuide(tester);
    expect(find.bySemanticsLabel('第 1 步，共 6 步'), findsOneWidget);
    await next(tester);
    await next(tester);
    expect(find.text('右滑下个播放'), findsNothing);
    await next(tester);
    await next(tester);
    expect(find.text('这台设备上的功能'), findsOneWidget);
    await tapText(tester, '记住窗口大小和位置');
    expect(savedPrefs().rememberWindow, isFalse);
  });

  testWidgets('柔光玻璃材质下各页都能正常显示', (tester) async {
    await pumpApp(
      tester,
      signedIn: true,
      seed: (s) => s.preferences.setAppearanceJson(
        jsonEncode(
          const AppearanceSettings(glassMaterial: GlassMaterial.hyper).toJson(),
        ),
      ),
    );
    await openGuide(tester);
    expect(find.byType(OnboardingScreen), findsOneWidget);
    for (var i = 0; i < 4; i++) {
      await next(tester);
      expect(tester.takeException(), isNull);
    }
    expect(find.text('都设好了'), findsOneWidget);
  });

  testWidgets('设置页「启动」里能重新打开入门引导（未登录也行）', (tester) async {
    await pumpApp(
      tester,
      showOnboarding: false,
      seed: (s) => s.preferences.setOnboardingDone(true),
    );
    tester.view.physicalSize = const Size(500, 6400);
    await settle(tester, 2);
    pushSettings(tester, category: SettingsCategory.startup);
    await settle(tester);

    await tapText(tester, '入门引导');
    expect(find.byType(OnboardingScreen), findsOneWidget);
    await next(tester);
    expect(find.text('登录后，本机就会出现在其他设备的设备列表里'), findsOneWidget);
  });
}

/// AuthProvider stand-in with only the signed-in state: other members are
/// unused.
class _FakeAuth extends ChangeNotifier implements AuthProvider {
  bool _signedIn = false;

  void signIn() {
    _signedIn = true;
    notifyListeners();
  }

  void logOut() {
    _signedIn = false;
    notifyListeners();
  }

  @override
  bool get isSignedIn => _signedIn;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
