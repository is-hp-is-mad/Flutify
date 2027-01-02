import 'dart:convert';

import 'package:flutify_app/core/platform/tv_mode.dart';
import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/self_test/mock_services.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The whole app on a TV, used with nothing but a remote control.
class TvApp {
  final WidgetTester tester;
  final MockBootstrap mock;

  TvApp._(this.tester, this.mock);

  static const LogicalKeyboardKey up = LogicalKeyboardKey.arrowUp;
  static const LogicalKeyboardKey down = LogicalKeyboardKey.arrowDown;
  static const LogicalKeyboardKey left = LogicalKeyboardKey.arrowLeft;
  static const LogicalKeyboardKey right = LogicalKeyboardKey.arrowRight;
  static const LogicalKeyboardKey ok = LogicalKeyboardKey.select;

  static Future<TvApp> start(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({
      'app_prefs': json.encode({'language': 'zh'}),
    });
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
    final app = TvApp._(tester, mock);
    await app.settle(40);
    return app;
  }

  /// Time for the mock services, which answer after a moment.
  Future<void> settle([int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> key(LogicalKeyboardKey key, [int times = 1]) async {
    for (var i = 0; i < times; i++) {
      await tester.sendKeyEvent(key);
      await settle(3);
    }
  }

  /// OK on something that opens a page or a menu.
  Future<void> open() async {
    await key(ok);
    await settle(25);
  }

  Future<void> menu() async {
    await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
    await settle(8);
  }

  Future<void> back() async {
    await tester.binding.handlePopRoute();
    await settle(8);
  }

  /// Has to be the last thing in a test.
  Future<void> close() async {
    await tester.pumpWidget(const SizedBox.shrink());
    mock.updateService.dispose();
    await tester.pump(const Duration(seconds: 15));
  }
}
