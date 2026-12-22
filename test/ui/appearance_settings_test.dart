import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/immersive_lyrics_screen.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_translation_controls.dart';
import 'package:flutify_app/ui/screens/settings/settings_category.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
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

/// Appearance settings end to end: after a selection the theme / tokens /
/// MediaQuery change immediately and persist;
/// plus opening desktop immersive lyrics and leaving with Esc.
void main() {
  late StorageService storage;

  Future<void> pumpApp(
    WidgetTester tester,
    Size size, {
    Map<String, SpotifyLyrics> lyrics = const {},
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    ArtworkPalette.enabled = false;

    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(
          storage.auth,
          lyricsById: lyrics,
        ),
        trackAudioLoader: FakeTrackAudioSource(),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  BuildContext settingsContext(WidgetTester tester) =>
      tester.element(find.byType(SettingsScreen));

  testWidgets('settings: appearance options apply instantly and persist', (
    tester,
  ) async {
    await pumpApp(tester, const Size(500, 900));
    pushSettings(tester, category: SettingsCategory.account);
    await settle(tester);

    // The only text field is for the Connect device name; credential fields are
    // no longer shown.
    final scrollable = find
        .descendant(
          of: find.byType(SettingsScreen),
          matching: find.byType(Scrollable),
        )
        .first;
    await tester.scrollUntilVisible(
      find.byType(TextField),
      500,
      scrollable: scrollable,
    );
    final fields = tester.widgetList<TextField>(find.byType(TextField));
    expect(fields, hasLength(1));
    expect(fields.single.decoration?.hintText, 'Web Player');
    Navigator.of(settingsContext(tester)).pop();
    await settle(tester);
    pushSettings(tester, category: SettingsCategory.appearance);
    await settle(tester);

    // Theme mode → dark; pure black background
    final themeDropdown = find.byKey(const ValueKey('theme-mode'));
    await tester.scrollUntilVisible(
      themeDropdown,
      -500,
      scrollable: scrollable,
    );
    await tester.ensureVisible(themeDropdown);
    await settle(tester);
    await tester.tap(themeDropdown);
    await settle(tester);
    await tester.tap(find.text('深色').last);
    await settle(tester);
    expect(Theme.of(settingsContext(tester)).brightness, Brightness.dark);
    await tester.tap(find.text('纯黑背景'));
    await settle(tester);
    expect(Theme.of(settingsContext(tester)).colorScheme.surface, Colors.black);

    // Corner radius → square
    final cornerDropdown = find.byKey(const ValueKey('corner-style'));
    await tester.scrollUntilVisible(
      cornerDropdown,
      300,
      scrollable: scrollable,
    );
    await tester.ensureVisible(cornerDropdown);
    await settle(tester);
    await tester.tap(cornerDropdown);
    await settle(tester);
    await tester.tap(find.text('方正').last);
    await settle(tester);
    expect(settingsContext(tester).tokens.squareCorners, isTrue);

    // Reduce motion → MediaQuery.disableAnimations
    await tester.scrollUntilVisible(
      find.text('减弱动效'),
      300,
      scrollable: scrollable,
    );
    await tester.tap(find.text('减弱动效'));
    await settle(tester);
    expect(settingsContext(tester).reduceMotion, isTrue);

    // Changes have been written to storage (300ms debounce)
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      storage.preferences.appearanceJson,
      contains('"cornerStyle":"square"'),
    );

    // Restore default appearance
    await tester.scrollUntilVisible(
      find.text('恢复默认外观'),
      300,
      scrollable: scrollable,
    );
    await tester.tap(find.text('恢复默认外观'));
    await settle(tester);
    expect(settingsContext(tester).tokens.squareCorners, isFalse);
    expect(settingsContext(tester).reduceMotion, isFalse);
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets(
    'desktop: immersive lyrics opens from the player bar and closes with Esc',
    (tester) async {
      await pumpApp(
        tester,
        const Size(1440, 900),
        lyrics: {
          SampleCatalog.track1.id: const SpotifyLyrics(
            lines: [
              LyricLine(startTimeMs: 0, words: 'Immersive first line'),
              LyricLine(startTimeMs: 4000, words: 'Immersive second line'),
            ],
          ),
        },
      );
      final playback = Provider.of<PlaybackProvider>(
        tester.element(find.byType(MainShell)),
        listen: false,
      );
      await playback.playTrack(
        SampleCatalog.track1,
        contextQueue: const [SampleCatalog.track1, SampleCatalog.track2],
        context: const PlaybackContext.playlist(
          'Synthetic Mix',
          uri: 'spotify:playlist:synthetic',
        ),
      );
      await settle(tester);

      await tester.tap(find.byTooltip('沉浸式歌词').first);
      await settle(tester);
      expect(find.byType(ImmersiveLyricsScreen), findsOneWidget);
      expect(find.text('Immersive first line'), findsOneWidget);
      expect(find.byTooltip('退出全屏歌词（Esc）'), findsOneWidget);

      // Controls must remain reachable in the minimum window and a short wide window.
      for (final size in [const Size(360, 600), const Size(1000, 600)]) {
        tester.view.physicalSize = size;
        await settle(tester);
        final close = find.byTooltip('退出全屏歌词（Esc）');
        // The immersive screen's translation toggle moves into the control card's
        // bottom bar
        final translate = find.byType(LyricsTranslationToggle);
        expect(tester.getSize(close).height, greaterThanOrEqualTo(48));
        expect(
          tester.getCenter(close).dx,
          lessThan(tester.getCenter(translate).dx),
        );
        final sliders = find.descendant(
          of: find.byType(ImmersiveLyricsScreen),
          matching: find.byType(Slider),
        );
        final volume = sliders.last;
        // The volume bar is below the playback controls, inside the same glass
        // card, under the progress bar
        final controls = find.byKey(const ValueKey('lyrics-control-card'));
        expect(
          tester.getCenter(volume).dy,
          greaterThan(tester.getCenter(sliders.first).dy),
        );
        expect(
          tester.getCenter(volume).dy,
          lessThan(tester.getBottomLeft(controls).dy),
        );
        expect(tester.getBottomLeft(volume).dy, lessThanOrEqualTo(size.height));
        expect(tester.takeException(), isNull);
      }

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.byType(ImmersiveLyricsScreen), findsNothing);
    },
  );
}
