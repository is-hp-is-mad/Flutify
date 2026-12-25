import 'dart:async';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/core/utils/orientation_policy.dart';
import 'package:flutify_app/core/utils/system_ui_setup.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/super_screen/super_screen_channel.dart';
import 'package:flutify_app/services/super_screen/super_screen_controls.dart';
import 'package:flutify_app/theme/system_bars.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/super_screen_page.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_line_text.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_screen_guide.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_screen_settings_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../support/fake_android_bars.dart';
import '../support/fake_super_screen_platform.dart';

const _first = SpotifyTrack(id: 'one', name: 'Song One', durationMs: 180000);
const _second = SpotifyTrack(id: 'two', name: 'Song Two', durationMs: 180000);

void main() {
  late FakeSuperScreenPlatform platform;
  late SuperScreenControls controls;

  Future<void> settle(WidgetTester tester, [int frames = 8]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<BuildContext> pumpApp(
    WidgetTester tester, {
    bool separate = false,
  }) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final paletteEnabled = ArtworkPalette.enabled;
    ArtworkPalette.enabled = false;
    addTearDown(() => ArtworkPalette.enabled = paletteEnabled);
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    platform = FakeSuperScreenPlatform();
    controls = SuperScreenControls(
      platform,
      client: MockClient((_) async => http.Response('', 404)),
      separate: separate,
    );
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(
          storage.auth,
          lyricsById: {
            for (final track in [_first, _second])
              track.id: SpotifyLyrics(
                language: 'en',
                lines: [
                  LyricLine(startTimeMs: 0, words: '${track.name} begins'),
                ],
              ),
          },
        ),
        trackAudioLoader: FakeTrackAudioSource(),
        mediaControls: controls,
        superScreen: controls,
      ),
    );
    await settle(tester, 12);
    final shell = tester.element(find.byType(MainShell));
    await shell.read<PlaybackProvider>().playTrack(
      _first,
      contextQueue: [_first, _second],
    );
    await settle(tester);
    return shell;
  }

  Future<void> tearDownApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  }

  /// Opens the page through the note.
  Future<void> open(WidgetTester tester, BuildContext shell) async {
    unawaited(SuperScreenPage.open(shell));
    await settle(tester);
    await tester.tap(find.text('进入'));
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsOneWidget);
  }

  List<String> lines(WidgetTester tester) => [
    for (final line in tester.widgetList<SuperLineText>(
      find.byType(SuperLineText),
    ))
      line.text,
  ];

  testWidgets('explains itself, shows the lyrics and leaves with Esc', (
    tester,
  ) async {
    final shell = await pumpApp(tester);
    unawaited(SuperScreenPage.open(shell));
    await settle(tester);
    expect(find.byType(SuperScreenGuide), findsOneWidget);
    expect(find.byType(SuperScreenPage), findsNothing);
    await tester.tap(find.text('取消'));
    await settle(tester);
    expect(find.byType(SuperScreenGuide), findsNothing);
    expect(find.byType(SuperScreenPage), findsNothing);

    await open(tester, shell);
    expect(lines(tester), contains('Song One begins'));
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsNothing);
    expect(controls.active, isFalse);
    await tearDownApp(tester);
  });

  testWidgets('the note stays away once turned off', (tester) async {
    final shell = await pumpApp(tester);
    unawaited(SuperScreenPage.open(shell));
    await settle(tester);
    await tester.tap(find.text('下次不再显示'));
    await tester.pump();
    await tester.tap(find.text('进入'));
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsOneWidget);
    await tester.longPressAt(const Offset(500, 300));
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsNothing);

    unawaited(SuperScreenPage.open(shell));
    await settle(tester);
    expect(find.byType(SuperScreenGuide), findsNothing);
    expect(find.byType(SuperScreenPage), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('swiping left plays the next track, right the one before', (
    tester,
  ) async {
    final shell = await pumpApp(tester);
    final playback = shell.read<PlaybackProvider>();
    await open(tester, shell);
    await tester.flingFrom(const Offset(700, 300), const Offset(-400, 0), 1500);
    await settle(tester);
    expect(playback.currentTrack?.id, _second.id);
    expect(lines(tester), contains('Song Two begins'));
    await tester.flingFrom(const Offset(300, 300), const Offset(400, 0), 1500);
    await settle(tester);
    expect(playback.currentTrack?.id, _first.id);
    await tearDownApp(tester);
  });

  testWidgets('settings beside the lyrics take effect at once', (tester) async {
    final shell = await pumpApp(tester);
    await open(tester, shell);
    await tester.tap(find.byTooltip('调节'));
    await settle(tester);
    final list = find.byType(SuperScreenSettingsList);
    expect(list, findsOneWidget);
    expect(
      tester.getRect(find.byType(SuperLineText).first).right,
      lessThanOrEqualTo(tester.getRect(list).left),
    );
    expect(find.text('Song One'), findsWidgets);
    await tester.tap(find.descendant(of: list, matching: find.text('极简')));
    await settle(tester);
    expect(shell.read<PreferencesProvider>().prefs.superScreen.minimal, isTrue);
    expect(controls.state.settings.minimal, isTrue);
    // Back closes the panel first.
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(list, findsNothing);
    expect(find.byType(SuperScreenPage), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('leaving on another display closes the page too', (tester) async {
    final shell = await pumpApp(tester);
    await open(tester, shell);
    await controls.setDisplay('rear', on: true);
    await settle(tester);
    platform.controller.add(
      const SuperScreenCommanded(SuperScreenCommand.exit),
    );
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsNothing);
    expect(platform.opened, isEmpty);
    await tearDownApp(tester);
  });

  testWidgets('the rear display can stay on by itself', (tester) async {
    final shell = await pumpApp(tester);
    await open(tester, shell);
    await controls.setDisplay('rear', on: true);
    await settle(tester);
    await tester.tapAt(const Offset(500, 300));
    await settle(tester);
    await tester.tap(find.byTooltip('这里收起，其他屏幕继续显示'));
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsNothing);
    expect(platform.opened, {'rear'});
    await tearDownApp(tester);
  });

  group('on a computer', () {
    const tv = 'external:TV';
    const laptop = SuperScreenDisplay(
      id: 'main',
      name: 'Laptop',
      width: 1920,
      height: 1080,
      current: true,
    );
    const television = SuperScreenDisplay(
      id: tv,
      name: 'TV',
      width: 1920,
      height: 1080,
    );

    /// The super screen runs on the TV only.
    void expectOnTvOnly() {
      expect(find.byType(SuperScreenPage), findsNothing);
      expect(platform.opened, {tv});
      expect(controls.active, isTrue);
    }

    void expectClosed() {
      expect(find.byType(SuperScreenPage), findsNothing);
      expect(platform.opened, isEmpty);
      expect(controls.active, isFalse);
    }

    /// Opens the page, then turns the TV on in the adjust panel.
    Future<BuildContext> startOnTv(WidgetTester tester) async {
      final shell = await pumpApp(tester, separate: true);
      await open(tester, shell);
      expect(platform.opened, isEmpty);
      await tester.tap(find.byTooltip('调节'));
      await settle(tester);
      final row = find.text('TV');
      await tester.ensureVisible(row);
      await settle(tester);
      await tester.tap(row);
      await settle(tester);
      return shell;
    }

    testWidgets('choosing another display frees the window', (tester) async {
      final shell = await startOnTv(tester);
      expectOnTvOnly();
      expect(find.text('超级歌词正在「TV」上显示'), findsOneWidget);
      // Esc in the window is about the window, not about the lyrics.
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expectOnTvOnly();

      // The same button or shortcut closes it again.
      unawaited(SuperScreenPage.open(shell));
      await settle(tester);
      expectClosed();

      // Next time it goes straight to the TV.
      unawaited(SuperScreenPage.open(shell));
      await settle(tester);
      await tester.tap(find.text('进入'));
      await settle(tester);
      expectOnTvOnly();
      await tearDownApp(tester);
    });

    testWidgets('the message closes it too', (tester) async {
      await startOnTv(tester);
      expectOnTvOnly();
      await tester.tap(find.text('关闭'));
      await settle(tester);
      expectClosed();
      await tearDownApp(tester);
    });

    testWidgets('leaving on the other display closes it', (tester) async {
      await startOnTv(tester);
      platform.controller.add(
        const SuperScreenCommanded(SuperScreenCommand.exit),
      );
      await settle(tester);
      expectClosed();
      await tearDownApp(tester);
    });

    testWidgets('turning the display off brings it back to the window', (
      tester,
    ) async {
      final shell = await startOnTv(tester);
      platform.controller.add(
        const SuperScreenCommanded(SuperScreenCommand.exit),
      );
      await settle(tester);
      expectClosed();
      // Still chosen, which the switch in the settings shows.
      unawaited(
        Navigator.of(shell, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(
              body: SingleChildScrollView(child: SuperScreenDisplayList()),
            ),
          ),
        ),
      );
      await settle(tester);
      await tester.tap(find.text('TV'));
      await settle(tester);
      expectClosed();
      expect(
        shell.read<PreferencesProvider>().prefs.superScreen.displays,
        isEmpty,
      );
      await open(tester, shell);
      expect(platform.opened, isEmpty);
      await tearDownApp(tester);
    });

    testWidgets('without the chosen display it opens in the window', (
      tester,
    ) async {
      final shell = await startOnTv(tester);
      controls.leave();
      platform.connected = const [laptop];
      await settle(tester);
      await open(tester, shell);
      expect(platform.opened, isEmpty);
      await tearDownApp(tester);
    });

    Future<BuildContext> plugIn(WidgetTester tester) async {
      final shell = await pumpApp(tester, separate: true);
      platform.connected = const [laptop];
      platform.controller.add(const SuperScreenDisplaysChanged());
      await tester.pump(SuperScreenControls.settleTime);
      await settle(tester);
      platform.connected = const [laptop, television];
      platform.controller.add(const SuperScreenDisplaysChanged());
      await tester.pump(SuperScreenControls.settleTime);
      await settle(tester);
      return shell;
    }

    testWidgets('asks about a new display and starts there', (tester) async {
      final shell = await plugIn(tester);
      expect(find.text('在新屏幕上启动超级歌词？'), findsOneWidget);
      expect(find.textContaining('「TV」'), findsOneWidget);
      await tester.tap(find.text('启动'));
      await settle(tester);
      expectOnTvOnly();
      expect(shell.read<PreferencesProvider>().prefs.superScreen.displays, [
        tv,
      ]);
      await tearDownApp(tester);
    });

    testWidgets('the question can be turned off', (tester) async {
      final shell = await plugIn(tester);
      await tester.tap(find.text('以后不再询问'));
      await tester.pump();
      await tester.tap(find.text('取消'));
      await settle(tester);
      expect(platform.opened, isEmpty);
      expect(
        shell.read<PreferencesProvider>().prefs.superScreen.askNewDisplay,
        isFalse,
      );
      platform.connected = const [
        laptop,
        television,
        SuperScreenDisplay(
          id: 'third',
          name: 'Third',
          width: 1920,
          height: 1080,
        ),
      ];
      platform.controller.add(const SuperScreenDisplaysChanged());
      await tester.pump(SuperScreenControls.settleTime);
      await settle(tester);
      expect(find.text('在新屏幕上启动超级歌词？'), findsNothing);
      await tearDownApp(tester);
    });

    testWidgets('the question goes away with the display', (tester) async {
      await plugIn(tester);
      platform.connected = const [laptop];
      platform.controller.add(const SuperScreenDisplaysChanged());
      await tester.pump(SuperScreenControls.settleTime);
      await settle(tester);
      expect(find.text('在新屏幕上启动超级歌词？'), findsNothing);
      expect(platform.opened, isEmpty);
      await tearDownApp(tester);
    });
  });

  group('the system bars of a phone come back', () {
    late FakeAndroidBars bars;

    Future<BuildContext> pumpPhone(WidgetTester tester) async {
      bars = FakeAndroidBars.install();
      final original = SystemUiSetup.instance;
      final setup = SystemUiSetup(mobile: true, log: (_) {});
      SystemUiSetup.instance = setup;
      addTearDown(() {
        setup.dispose();
        SystemUiSetup.instance = original;
        OrientationPolicy.setLandscape(false);
      });
      await setup.apply();
      final shell = await pumpApp(tester);
      expect(bars.visible, isTrue);
      return shell;
    }

    /// Opens the page, leaves it with [leave] and looks at the bars.
    Future<void> check(
      WidgetTester tester,
      Future<void> Function(BuildContext shell) leave,
    ) async {
      final shell = await pumpPhone(tester);
      await open(tester, shell);
      expect(bars.visible, isFalse);
      await leave(shell);
      await settle(tester);
      expect(find.byType(SuperScreenPage), findsNothing);
      expect(bars.visible, isTrue);
      expect(bars.edgeToEdge, isTrue);
      await tearDownApp(tester);
    }

    testWidgets('after a long press', (tester) async {
      await check(tester, (_) => tester.longPressAt(const Offset(500, 300)));
    });

    testWidgets('after the back button twice', (tester) async {
      await check(tester, (_) async {
        await tester.binding.handlePopRoute();
        await tester.pump(const Duration(milliseconds: 300));
        await tester.binding.handlePopRoute();
      });
    });

    testWidgets('after leaving on another display', (tester) async {
      await check(tester, (_) async {
        await controls.setDisplay('rear', on: true);
        await settle(tester);
        platform.controller.add(
          const SuperScreenCommanded(SuperScreenCommand.exit),
        );
      });
    });

    testWidgets('after something else closes the page', (tester) async {
      await check(tester, (shell) async {
        final navigator = Navigator.of(shell, rootNavigator: true);
        final route = ModalRoute.of(
          tester.element(find.byType(SuperScreenPage)),
        )!;
        navigator.removeRoute(route);
      });
    });

    testWidgets('after the app was left and opened again', (tester) async {
      await check(tester, (_) async {
        for (final state in const [
          AppLifecycleState.inactive,
          AppLifecycleState.hidden,
          AppLifecycleState.paused,
          AppLifecycleState.hidden,
          AppLifecycleState.inactive,
          AppLifecycleState.resumed,
        ]) {
          tester.binding.handleAppLifecycleStateChanged(state);
        }
        await settle(tester);
        // Still open, so still full screen.
        expect(bars.visible, isFalse);
        await tester.longPressAt(const Offset(500, 300));
      });
    });

    testWidgets('in the style of the page below', (tester) async {
      final shell = await pumpPhone(tester);
      final light = systemBarsStyle(Brightness.light);
      final dark = systemBarsStyle(Brightness.dark);
      unawaited(
        Navigator.of(shell, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) => AnnotatedRegion<SystemUiOverlayStyle>(
              value: light,
              child: const Scaffold(),
            ),
          ),
        ),
      );
      await settle(tester);
      expect(SystemChrome.latestStyle, light);
      await open(tester, shell);
      expect(SystemChrome.latestStyle, dark);
      await tester.longPressAt(const Offset(500, 300));
      await settle(tester);
      expect(bars.visible, isTrue);
      expect(SystemChrome.latestStyle, light);
      await tearDownApp(tester);
    });
  });
}
