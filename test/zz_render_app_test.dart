import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/super_screen/super_screen_channel.dart';
import 'package:flutify_app/services/super_screen/super_screen_controls.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/super_screen_page.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_line_text.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_screen_guide.dart';
import 'package:flutify_app/ui/widgets/super_screen/super_screen_settings_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_spotify_api_service.dart';
import 'fakes/fake_track_audio_source.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'support/open_settings.dart';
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

  Future<BuildContext> pumpApp(WidgetTester tester) async {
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

  testWidgets('render app', (tester) async {
    await tester.runAsync(() async {
      Future<void> load(String family, List<String> files) async {
        final loader = FontLoader(family);
        for (final f in files) {
          loader.addFont(rootBundle.load(f));
        }
        await loader.load();
      }

      for (final family in ['MiSans', 'MiSansHyper']) {
        await load(family, [
          for (final w in ['Regular', 'Medium', 'Demibold', 'Bold'])
            'assets/fonts/MiSans/MiSans-$w.ttf',
        ]);
      }
      await load('MaterialIcons', ['fonts/MaterialIcons-Regular.otf']);
    });
    Future<void> shot(String name) => tester.runAsync(() async {
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      final image = await layer.toImage(
        const Rect.fromLTWH(0, 0, 1280, 800),
        pixelRatio: 0.8,
      );
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      Directory('/tmp/render').createSync();
      File(
        '/tmp/render/$name.png',
      ).writeAsBytesSync(data!.buffer.asUint8List());
    });

    final shell = await pumpApp(tester);
    await shot('app_shell');
    unawaited(SuperScreenPage.open(shell));
    await settle(tester);
    await shot('app_guide');
    await tester.tap(find.text('进入'));
    await settle(tester);
    await tester.tap(find.byTooltip('调节'));
    await settle(tester);
    await shot('app_adjust');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(tester);
    pushSettings(tester, category: SettingsCategory.playback);
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('其他屏幕'),
      400,
      scrollable: find.byType(Scrollable).last,
    );
    await settle(tester);
    await shot('app_settings');
    await tearDownApp(tester);
  });
}
