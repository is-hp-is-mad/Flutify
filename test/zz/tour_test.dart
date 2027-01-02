// Temporary: walks the TV interface with the remote control and saves pictures.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/core/platform/tv_mode.dart';
import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/self_test/mock_services.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutify_app/ui/screens/auth/login_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Save extends GoldenFileComparator {
  @override
  Future<bool> compare(Uint8List bytes, Uri golden) async {
    File('/tmp/tour/${golden.path}').writeAsBytesSync(bytes);
    return true;
  }

  @override
  Future<void> update(Uri golden, Uint8List bytes) async {}
}

void main() {
  testWidgets('tour', (tester) async {
    Directory('/tmp/tour').createSync(recursive: true);
    goldenFileComparator = _Save();
    await tester.runAsync(() async {
      final list = json.decode(
        await rootBundle.loadString('FontManifest.json'),
      );
      for (final f in list as List) {
        final loader = FontLoader(f['family'] as String);
        for (final a in f['fonts'] as List) {
          loader.addFont(rootBundle.load(a['asset'] as String));
        }
        await loader.load();
      }
      final file = File(
        '/usr/share/fonts/truetype/droid/DroidSansFallbackFull.ttf',
      );
      if (file.existsSync()) {
        final bytes = file.readAsBytesSync();
        final loader = FontLoader('Roboto')
          ..addFont(Future.value(ByteData.sublistView(bytes)));
        await loader.load();
      }
    });
    SharedPreferences.setMockInitialValues({
      'app_prefs': json.encode({'language': 'zh'}),
    });
    TvMode.debugSet(active: true);
    addTearDown(() => TvMode.debugSet(active: false));
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.localesTestValue = const [Locale('zh', 'CN')];
    addTearDown(tester.view.reset);
    final palette = ArtworkPalette.enabled;
    ArtworkPalette.enabled = false;
    addTearDown(() => ArtworkPalette.enabled = palette);
    late MockBootstrap mock;
    await tester.runAsync(() async => mock = await MockBootstrap.create());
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

    var n = 0;
    final errors = <String>[];
    Future<void> shot(String name) async {
      for (
        Object? e = tester.takeException();
        e != null;
        e = tester.takeException()
      ) {
        errors.add('before $name: ${'$e'.split('\n').take(3).join(' | ')}');
      }
      n++;
      await expectLater(
        find.byType(MaterialApp).first,
        matchesGoldenFile('${n.toString().padLeft(2, '0')}$name.png'),
      );
      final focus = FocusManager.instance.primaryFocus;
      // ignore: avoid_print
      print('SHOT $n $name focus=${focus?.debugLabel}');
    }

    const up = LogicalKeyboardKey.arrowUp;
    const down = LogicalKeyboardKey.arrowDown;
    const left = LogicalKeyboardKey.arrowLeft;
    const right = LogicalKeyboardKey.arrowRight;
    const ok = LogicalKeyboardKey.select;
    Future<void> key(LogicalKeyboardKey k, [int times = 1]) async {
      for (var i = 0; i < times; i++) {
        await tester.sendKeyEvent(k);
        await settle(3);
      }
    }

    Future<void> menu() async {
      await tester.sendKeyEvent(LogicalKeyboardKey.contextMenu);
      await settle(6);
    }

    Future<void> back() async {
      await tester.binding.handlePopRoute();
      await settle(8);
    }

    await settle(40);
    await shot('home');
    await key(right, 2);
    await key(down);
    await shot('home2');
    await menu();
    await shot('cardmenu');
    await back();
    await key(left, 4);
    await shot('rail');
    await key(down);
    await key(ok);
    await settle(20);
    await shot('search');
    await key(down);
    await shot('searchdown');
    await key(up, 3);
    await key(ok);
    final field = find.byType(TextField);
    if (field.evaluate().isNotEmpty) {
      await tester.enterText(field.first, 'love');
      await settle(40);
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await settle(20);
      await shot('results');
      await key(down);
      await key(right);
      await key(ok);
      await settle(20);
      await shot('results-songs');
      await key(down);
      await shot('results-song');
    }
    await key(left, 2);
    await key(down);
    await shot('rail2');
    await key(ok);
    await settle(20);
    await shot('library');
    await key(ok);
    await settle(30);
    await shot('playlist');
    await key(right);
    await key(down, 3);
    await shot('playlist-row');
    await menu();
    await shot('songmenu');
    await key(down, 3);
    await key(ok);
    await settle(10);
    await shot('addto');
    await back();
    await key(ok);
    await settle(30);
    await shot('player');
    await key(up);
    await key(right, 2);
    await shot('seek');
    await key(down);
    await key(right, 3);
    await shot('player-lyricsbutton');
    await key(ok);
    await settle(30);
    await shot('lyrics');
    await key(down, 3);
    await shot('lyrics-chosen');
    await menu();
    await shot('lyrics-options');
    await back();
    await key(left);
    await shot('lyrics-left');
    await back();
    await shot('player-back');
    await key(right);
    await key(ok);
    await settle(10);
    await shot('queue');
    await menu();
    await shot('queue-menu');
    await back();
    await back();
    await key(right);
    await key(ok);
    await shot('devices');
    await back();
    await key(right);
    await key(ok);
    await shot('player-more');
    await key(down, 4);
    await key(ok);
    await settle(30);
    await shot('artist');
    await key(right);
    await key(down);
    await shot('artist-shelf');
    await back();
    await back();
    await back();
    await shot('back-at');
    await key(left, 4);
    await key(down, 4);
    await shot('rail-settings');
    await key(ok);
    await settle(10);
    await shot('settings');
    for (var c = 0; c < 7; c++) {
      if (c > 0) await key(down);
      await key(ok);
      await settle(25);
      await shot('set$c');
      for (var page = 0; page < (c == 1 || c == 2 || c == 4 ? 3 : 1); page++) {
        await key(down, 7);
        await settle(6);
        await shot('set$c-$page');
      }
      if (c == 2) {
        await key(up, 2);
        await key(ok);
        await settle(10);
        await shot('set-ok');
        await back();
      }
      await back();
    }
    await shot('settings-back');
    await back();
    final nav = tester.element(find.byType(Scaffold).first);
    LoginScreen.open(nav);
    await settle(20);
    await shot('login');
    await key(right);
    await shot('login-right');
    await key(down);
    await shot('login-down');
    await key(up);
    await key(left);
    await key(ok);
    await settle(20);
    await shot('login-phone');
    // ignore: avoid_print
    print('ERRORS ${errors.length}\n${errors.join('\n')}');
    await tester.pumpWidget(const SizedBox.shrink());
    mock.updateService.dispose();
    await tester.pump(const Duration(seconds: 15));
    for (
      Object? e = tester.takeException();
      e != null;
      e = tester.takeException()
    ) {}
  }, timeout: const Timeout(Duration(minutes: 9)));
}
