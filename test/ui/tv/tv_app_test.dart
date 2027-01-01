import 'package:flutify_app/core/platform/tv_mode.dart';
import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/self_test/mock_services.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutify_app/ui/screens/detail/playlist_detail_screen.dart';
import 'package:flutify_app/ui/shell/desktop/now_playing_panel.dart';
import 'package:flutify_app/ui/tv/tv_remote.dart';
import 'package:flutify_app/ui/widgets/desktop_player_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The whole app, used with nothing but a remote control.
void main() {
  testWidgets(
    'opens a playlist from the sidebar, Back closes the panel first',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      TvMode.debugSet(active: true);
      addTearDown(() => TvMode.debugSet(active: false));
      tester.view.physicalSize = const Size(1920, 1080);
      tester.view.devicePixelRatio = 2;
      addTearDown(tester.view.reset);
      final palette = ArtworkPalette.enabled;
      ArtworkPalette.enabled = false;
      addTearDown(() => ArtworkPalette.enabled = palette);
      late MockBootstrap mock;
      await tester.runAsync(() async => mock = await MockBootstrap.create());
      addTearDown(
        () => tester.runAsync(() async {
          mock.audioEngine.dispose();
          await mock.coverServer.close();
          if (await mock.tempDir.exists()) {
            await mock.tempDir.delete(recursive: true);
          }
        }),
      );
      await tester.pumpWidget(
        FlutifyApp(
          storageService: mock.storageService,
          audioEngine: mock.audioEngine,
          emePlayer: mock.emePlayer,
          spotifyApiService: mock.spotifyApiService,
          authService: mock.authService,
          webTokenService: WebTokenService(
            mock.storageService.auth,
            MockOfflineHttpClient(),
          ),
          trackAudioLoader: mock.trackAudioLoader,
          playbackSessionStore: mock.playbackSessionStore,
          audioCacheLocation: mock.audioCacheLocation,
          playbackRegionGate: mock.playbackRegionGate,
          updateService: mock.updateService,
          audioOutputBackend: mock.audioOutputBackend,
          enableConnectReceiver: false,
        ),
      );

      Future<void> settle([int frames = 12]) async {
        for (var i = 0; i < frames; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
      }

      Rect? frame() => tester
          .state<TvRemoteState>(
            find.byWidgetPredicate((w) => w is TvRemote, skipOffstage: false),
          )
          .frame;

      /// Presses [key] until the frame is on [target].
      Future<void> go(LogicalKeyboardKey key, Finder target) async {
        for (var i = 0; i < 15; i++) {
          if (target.evaluate().isNotEmpty &&
              (frame()?.contains(tester.getCenter(target.first)) ?? false)) {
            return;
          }
          await tester.sendKeyEvent(key);
          await settle(4);
        }
        fail('$target not reached, the frame is at ${frame()}');
      }

      const ok = LogicalKeyboardKey.select;
      await settle(25);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await settle();
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await settle();
      await tester.sendKeyEvent(ok);
      await settle(30);

      // All along the player bar, whatever shows of the page behind it
      final bar = find.byType(DesktopPlayerBar);
      final buttons = find.descendant(of: bar, matching: find.byType(Tooltip));
      await go(LogicalKeyboardKey.arrowLeft, buttons);
      for (var i = 0; i < 10; i++) {
        final before = frame()!;
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
        await settle(4);
        expect(tester.getRect(bar).contains(frame()!.center), isTrue);
        expect(frame()!.left, greaterThan(before.left));
      }

      final playlist = find.byWidgetPredicate(
        (w) => w is Tooltip && (w.message ?? '').contains('Mandopop Gold'),
      );
      await go(LogicalKeyboardKey.arrowLeft, buttons);
      await go(LogicalKeyboardKey.arrowUp, playlist);
      await tester.sendKeyEvent(ok);
      await settle(30);
      final page = find.byType(PlaylistDetailScreen);
      expect(page, findsOneWidget);
      expect(tester.getRect(page).contains(frame()!.center), isTrue);

      final cover = find.descendant(
        of: find.byType(DesktopPlayerBar),
        matching: find.byType(Tooltip),
      );
      await go(LogicalKeyboardKey.arrowLeft, cover);
      await tester.sendKeyEvent(ok);
      await settle();
      final panel = find.byType(NowPlayingPanel);
      expect(panel, findsOneWidget);
      expect(tester.getRect(panel).contains(frame()!.center), isTrue);

      await tester.binding.handlePopRoute();
      await settle();
      expect(panel, findsNothing);
      expect(page, findsOneWidget);
      await tester.binding.handlePopRoute();
      await settle();
      expect(page, findsNothing);

      // Lets the timers of the app run out
      await tester.pumpWidget(const SizedBox.shrink());
      mock.updateService.dispose();
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
