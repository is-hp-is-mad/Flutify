import 'dart:async';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/playlist.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/navigation/app_routes.dart';
import 'package:flutify_app/ui/screens/detail/playlist_detail_screen.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutify_app/ui/screens/player/immersive_lyrics_screen.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view.dart';
import 'package:flutify_app/ui/screens/settings/settings_screen.dart';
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

/// When tablets, foldables and Windows windows rotate, the width crosses the
/// 800 breakpoint and the main UI switches between the phone and desktop
/// layouts.
/// This simulates rotation to confirm that open pages switch along, without
/// misplacement or losing the back path.
void main() {
  const portrait = Size(720, 1100);
  const landscape = Size(1100, 720);
  const statusBar = FakeViewPadding(top: 40, bottom: 24);

  const track = SpotifyTrack(
    id: 'rotation-track',
    name: 'Rotation Song',
    artists: [SpotifyArtist(id: 'rotation-artist', name: 'Rotation Artist')],
    durationMs: 180000,
  );

  Future<void> settle(WidgetTester tester, [int frames = 10]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> rotate(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.padding = statusBar;
    tester.view.viewPadding = statusBar;
    await settle(tester);
  }

  Future<void> pumpApp(WidgetTester tester, Size size) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => '/tmp/flutify_rotation_test',
    );
    final paletteEnabled = ArtworkPalette.enabled;
    ArtworkPalette.enabled = false;
    addTearDown(() => ArtworkPalette.enabled = paletteEnabled);
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    await rotate(tester, size);
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    await storage.auth.markDesktopSession();
    await storage.auth.setRefreshToken('synthetic-refresh');
    await storage.auth.setUsername('synthetic-user');
    await storage.auth.setDisplayName('Synthetic User');
    await tester.pumpWidget(
      FlutifyApp(
        storageService: storage,
        audioEngine: FakeAudioPlayerService(),
        emePlayer: EmePlayer(),
        spotifyApiService: FakeSpotifyApiService(
          storage.auth,
          homeFeed: SampleHome.feed,
          lyricsById: {
            track.id: SpotifyLyrics(
              language: 'en',
              lines: [
                for (var i = 0; i < 20; i++)
                  LyricLine(startTimeMs: i * 4000, words: 'Lyric line $i'),
              ],
            ),
          },
        ),
        trackAudioLoader: FakeTrackAudioSource(),
      ),
    );
    await settle(tester, 12);
  }

  Future<void> tearDownApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  }

  BuildContext shell(WidgetTester tester) =>
      tester.element(find.byType(MainShell, skipOffstage: false));

  /// Plays a track, opens the player screen in the current window, and
  /// switches to lyrics.
  Future<void> openPlayerOnLyrics(WidgetTester tester) async {
    await shell(
      tester,
    ).read<PlaybackProvider>().playTrack(track, contextQueue: [track]);
    await settle(tester);
    unawaited(FullPlayerSheet.show(shell(tester)));
    await settle(tester);
    final lyricsButton = find.descendant(
      of: find.byType(FullPlayerSheet),
      matching: find.byTooltip(shell(tester).l10n.lyricsTitle),
    );
    await tester.tap(lyricsButton.first);
    await settle(tester);
    expect(find.byType(LyricsView), findsWidgets);
  }

  testWidgets('settings opened in portrait keeps its back bar in landscape', (
    tester,
  ) async {
    await pumpApp(tester, portrait);
    pushSettings(tester);
    await settle(tester);
    final appBar = find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.byType(AppBar),
    );
    expect(appBar, findsOneWidget);

    await rotate(tester, landscape);
    // The settings page on the root navigator covers the whole window with no
    // desktop sidebar to return to: still the phone layout with a back button
    expect(appBar, findsOneWidget);
    expect(
      tester.getTopLeft(appBar).dy + tester.getSize(appBar).height,
      greaterThan(statusBar.top),
    );

    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(SettingsScreen), findsNothing);
    expect(find.byType(MainShell), findsOneWidget);
    await tearDownApp(tester);
  });

  testWidgets('desktop settings turn into the mobile layout in portrait', (
    tester,
  ) async {
    await pumpApp(tester, landscape);
    pushSettings(tester);
    await settle(tester);
    final appBar = find.descendant(
      of: find.byType(SettingsScreen),
      matching: find.byType(AppBar),
    );
    expect(appBar, findsNothing, reason: '桌面内容区里的设置没有顶栏');

    await rotate(tester, portrait);
    expect(appBar, findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(SettingsScreen), findsNothing);
    await tearDownApp(tester);
  });

  testWidgets('system back still leaves a playlist after rotating', (
    tester,
  ) async {
    await pumpApp(tester, landscape);
    AppRoutes.openPlaylist(
      shell(tester),
      const SpotifyPlaylist(id: 'p-rotation', name: 'Rotation Mix'),
    );
    await settle(tester);
    expect(find.byType(PlaylistDetailScreen), findsOneWidget);

    await rotate(tester, portrait);
    expect(find.byType(PlaylistDetailScreen), findsOneWidget);
    // After the layout switch, back must return to home first rather than exit
    // the app
    final handled = await tester.binding.handlePopRoute();
    await settle(tester);
    expect(handled, isTrue);
    expect(find.byType(PlaylistDetailScreen), findsNothing);
    expect(find.byType(MainShell), findsOneWidget);

    AppRoutes.openPlaylist(
      shell(tester),
      const SpotifyPlaylist(id: 'p-rotation', name: 'Rotation Mix'),
    );
    await settle(tester);
    await rotate(tester, landscape);
    await tester.binding.handlePopRoute();
    await settle(tester);
    expect(find.byType(PlaylistDetailScreen), findsNothing);
    await tearDownApp(tester);
  });

  testWidgets('wide player dialog becomes the full-screen player in portrait', (
    tester,
  ) async {
    await pumpApp(tester, landscape);
    await openPlayerOnLyrics(tester);
    expect(find.byType(Dialog), findsOneWidget);

    await rotate(tester, portrait);
    expect(find.byType(Dialog), findsNothing);
    final sheet = tester.widget<FullPlayerSheet>(find.byType(FullPlayerSheet));
    expect(sheet.fullscreen, isTrue);
    expect(tester.getSize(find.byType(FullPlayerSheet)), portrait);
    // Then show the lyrics being viewed before the rotation
    expect(find.byType(LyricsView), findsWidgets);

    // After rotating back to landscape it is still the same fullscreen player
    // screen (the scene switches to its landscape layout), and collapsing
    // returns to the main UI
    await rotate(tester, landscape);
    expect(find.byType(FullPlayerSheet), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester, 15);
    expect(find.byType(FullPlayerSheet), findsNothing);

    // It reopens fine after collapsing
    unawaited(FullPlayerSheet.show(shell(tester)));
    await settle(tester);
    expect(find.byType(Dialog), findsOneWidget);
    await tester.binding.handlePopRoute();
    await settle(tester, 15);
    await tearDownApp(tester);
  });

  testWidgets(
    'immersive lyrics stay on top when the player under it changes form',
    (tester) async {
      await pumpApp(tester, landscape);
      await openPlayerOnLyrics(tester);
      unawaited(ImmersiveLyricsScreen.open(shell(tester)));
      await settle(tester);
      final close = find.byTooltip(shell(tester).l10n.lyricsExitImmersive);
      expect(close, findsOneWidget);

      await rotate(tester, portrait);
      expect(find.byType(ImmersiveLyricsScreen), findsOneWidget);
      expect(find.byType(Dialog), findsNothing);
      // Close the capsule to clear the status bar
      expect(tester.getTopLeft(close).dy, greaterThanOrEqualTo(statusBar.top));

      await tester.binding.handlePopRoute();
      await settle(tester, 15);
      expect(find.byType(ImmersiveLyricsScreen), findsNothing);
      // After leaving immersive mode, the switched fullscreen player screen is
      // underneath
      final sheet = tester.widget<FullPlayerSheet>(
        find.byType(FullPlayerSheet),
      );
      expect(sheet.fullscreen, isTrue);
      await tester.binding.handlePopRoute();
      await settle(tester, 15);
      await tearDownApp(tester);
    },
  );
}
