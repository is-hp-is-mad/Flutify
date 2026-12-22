import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_catalog.dart';
import '../support/open_settings.dart';
import '../support/player_lyrics.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() {
    final cacheDir = Directory('build/shots_cache')
      ..createSync(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (_) async => cacheDir.absolute.path,
        );
  });
  Future<void> loadFonts() async {
    final manifest =
        jsonDecode(await rootBundle.loadString('FontManifest.json'))
            as List<dynamic>;
    for (final family in manifest.cast<Map<String, dynamic>>()) {
      final loader = FontLoader(family['family'] as String);
      for (final font
          in (family['fonts'] as List<dynamic>).cast<Map<String, dynamic>>()) {
        loader.addFont(rootBundle.load(font['asset'] as String));
      }
      await loader.load();
    }
  }

  Future<void> settle(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> shot(WidgetTester tester, String name) => expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('../../build/shots/$name.png'),
  );

  Future<StorageService> pump(WidgetTester tester, Size size) async {
    await tester.runAsync(loadFonts);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    ArtworkPalette.enabled = false;
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(
          storage.auth,
          lyricsById: {
            SampleCatalog.track1.id: SpotifyLyrics(
              lines: [
                for (var i = 0; i < 12; i++)
                  LyricLine(
                    startTimeMs: i * 4000,
                    words: [
                      '夜空中最亮的星',
                      '能否听清那仰望的人心底的孤独和叹息',
                      'Every night in my dreams I see you',
                    ][i % 3],
                    translation: '第 $i 行译文',
                  ),
              ],
            ),
          },
        ),
        trackAudioLoader: FakeTrackAudioSource(),
      ),
    );
    await settle(tester);
    return storage;
  }

  Future<void> done(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  }

  for (final size in const [
    Size(390, 844),
    Size(360, 640),
    Size(844, 390),
    Size(1280, 800),
  ]) {
    testWidgets('player $size', (tester) async {
      await pump(tester, size);
      final n = 'player_${size.width.toInt()}';
      final shell = tester.element(find.byType(MainShell));
      final playback = shell.read<PlaybackProvider>();
      await playback.playTrack(
        SampleCatalog.track1,
        contextQueue: const [SampleCatalog.track1, SampleCatalog.track2],
      );
      await settle(tester);
      unawaited(FullPlayerSheet.show(shell));
      await settle(tester);
      playback.positionNotifier.value = const Duration(milliseconds: 9000);
      await settle(tester);
      await shot(tester, '${n}_1_artwork');
      await openPlayerLyrics(tester);
      await tester.pump(const Duration(milliseconds: 120));
      await shot(tester, '${n}_2_opening');
      await settle(tester);
      await shot(tester, '${n}_3_lyrics');
      await done(tester);
    });
  }

  for (final size in const [
    Size(390, 844),
    Size(1440, 900),
    Size(1366, 768),
    Size(820, 900),
  ]) {
    testWidgets('settings $size', (tester) async {
      final storage = await pump(tester, size);
      await storage.playback.setVolumeGainEnabled(true);
      final n = 'settings_${size.width.toInt()}';
      pushSettings(tester);
      await settle(tester);
      await shot(tester, '${n}_1');
      if (size.width < 500) {
        for (final c in SettingsCategory.values) {
          pushSettings(tester, category: c);
          await settle(tester);
          await shot(tester, '${n}_${c.name}');
        }
      } else {
        await tester.tap(find.byKey(SettingsCategory.playback.key));
        await settle(tester);
        await shot(tester, '${n}_2_playback');
      }
      await done(tester);
    });
  }
}
