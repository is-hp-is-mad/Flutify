import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/super_screen/super_screen_channel.dart';
import 'package:flutify_app/services/super_screen/super_screen_controls.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/super_screen_page.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_screen_settings_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutify_app/models/appearance.dart';
import 'package:flutify_app/providers/appearance_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_spotify_api_service.dart';
import 'fakes/fake_track_audio_source.dart';
import 'support/fake_super_screen_platform.dart';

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


  Future<void> shot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      final image = await captureImage(
        tester.element(find.byType(MaterialApp).first),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      File('zz_$name.png').writeAsBytesSync(bytes!.buffer.asUint8List());
    });
  }

  for (final glass in GlassMaterial.values) {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      testWidgets('render ${glass.name} ${mode.name}', (tester) async {
        await tester.runAsync(() async {
          for (final family in ['MiSans', 'MiSansHyper']) {
            final loader = FontLoader(family);
            for (final w in ['Regular', 'Medium', 'Demibold', 'Bold']) {
              final f = File('assets/fonts/MiSans/MiSans-$w.ttf');
              if (f.existsSync()) {
                loader.addFont(
                  Future.value(ByteData.sublistView(f.readAsBytesSync())),
                );
              }
            }
            await loader.load();
          }
          final icons = FontLoader('MaterialIcons')
            ..addFont(
              Future.value(
                ByteData.sublistView(
                  File(
                    '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
                  ).readAsBytesSync(),
                ),
              ),
            );
          await icons.load();
        });
        final shell = await pumpApp(tester, separate: true);
        final appearance = shell.read<AppearanceProvider>();
        appearance.update(
          appearance.settings.copyWith(glassMaterial: glass, themeMode: mode),
        );
        await settle(tester);
        const laptop = SuperScreenDisplay(
          id: 'main',
          name: 'Laptop',
          width: 1920,
          height: 1080,
          current: true,
        );
        platform.connected = const [laptop];
        platform.controller.add(const SuperScreenDisplaysChanged());
        await tester.pump(SuperScreenControls.settleTime);
        await settle(tester);
        platform.connected = const [
          laptop,
          SuperScreenDisplay(
            id: 'tv',
            name: 'DELL U2720Q',
            width: 3840,
            height: 2160,
          ),
        ];
        platform.controller.add(const SuperScreenDisplaysChanged());
        await tester.pump(SuperScreenControls.settleTime);
        await settle(tester, 12);
        final n = '${glass.name}_${mode.name}';
        await shot(tester, '${n}_1ask');
        await tester.tap(find.text('启动'));
        await settle(tester, 12);
        await shot(tester, '${n}_2on');
        unawaited(
          Navigator.of(shell, rootNavigator: true).push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(
                body: SingleChildScrollView(
                  padding: EdgeInsets.all(80),
                  child: SuperScreenDisplayList(),
                ),
              ),
            ),
          ),
        );
        await settle(tester, 12);
        await shot(tester, '${n}_3settings');
        await tearDownApp(tester);
      });
    }
  }
}
