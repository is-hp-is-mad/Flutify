import 'dart:async';
import 'dart:convert';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/app_localizations.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/playback_session.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/ohos/ohos_features.dart';
import 'package:flutify_app/services/ohos/ohos_features_channel.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/super_screen/super_screen_controls.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutify_app/ui/screens/player/super_screen_page.dart';
import 'package:flutify_app/ui/screens/settings/sections/ohos_section.dart';
import 'package:flutify_app/ui/widgets/mini_player.dart';
import 'package:flutify_app/ui/widgets/player_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_ohos_features.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_catalog.dart';
import '../support/fake_super_screen_platform.dart';

void main() {
  const tracks = [
    SampleCatalog.track1,
    SampleCatalog.track2,
    SampleCatalog.track3,
  ];

  Future<void> settle(WidgetTester tester, [int frames = 12]) async {
    for (var i = 0; i < frames; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<PlaybackProvider> pumpApp(
    WidgetTester tester, {
    FakeOhosFeaturesPlatform? platform,
    Size size = const Size(390, 844),
    bool play = true,
  }) async {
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
        spotifyApiService: SpotifyApiService(storage.auth),
        trackAudioLoader: FakeTrackAudioSource(),
        ohosFeatures: platform == null ? null : OhosFeatures(platform),
        superScreen: platform == null
            ? null
            : SuperScreenControls(FakeSuperScreenPlatform(), separate: false),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    final playback = tester
        .element(find.byType(MainShell))
        .read<PlaybackProvider>();
    if (play) {
      await playback.playTrack(tracks.first, contextQueue: tracks);
    }
    await settle(tester);
    return playback;
  }

  final play = find.descendant(
    of: find.byType(MiniPlayer),
    matching: find.byType(PlayPauseButton),
  );
  final title = find.descendant(
    of: find.byType(MiniPlayer),
    matching: find.text(SampleCatalog.track1.name),
  );

  testWidgets('the mini player puts its buttons at the thumb', (tester) async {
    final platform = FakeOhosFeaturesPlatform();
    await pumpApp(tester, platform: platform);
    final bar = tester.getRect(find.byType(MiniPlayer));
    final usual = tester.getRect(play);
    expect(usual.center.dx, greaterThan(bar.center.dx));

    platform.hand!(1);
    await settle(tester);
    final left = tester.getRect(play);
    // Mirrored exactly: the same distance from the other edge
    expect(left.left - bar.left, closeTo(bar.right - usual.right, 0.01));
    expect(left.top, usual.top);
    expect(tester.getRect(title).left, greaterThan(left.right));
    expect(tester.takeException(), isNull);

    // Still works
    await tester.tap(play);
    await tester.pump();
    final playback = tester
        .element(find.byType(MainShell))
        .read<PlaybackProvider>();
    expect(playback.isPlaying, isFalse);

    platform.hand!(2);
    await settle(tester);
    expect(tester.getRect(play), usual);
  });

  testWidgets('the player mirrors its bottom row', (tester) async {
    final platform = FakeOhosFeaturesPlatform();
    await pumpApp(tester, platform: platform);
    await tester.tap(find.byType(MiniPlayer));
    await settle(tester);
    final queue = find.descendant(
      of: find.byType(FullPlayerSheet),
      matching: find.byIcon(Icons.queue_music_rounded),
    );
    final usual = tester.getRect(queue);
    platform.hand!(1);
    await settle(tester);
    expect(tester.getRect(queue).left, closeTo(390 - usual.right, 0.01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('landscape and tablets keep the usual layout', (tester) async {
    final platform = FakeOhosFeaturesPlatform();
    await pumpApp(tester, platform: platform, size: const Size(700, 900));
    final usual = tester.getRect(play);
    platform.hand!(1);
    await settle(tester);
    expect(tester.getRect(play), usual);
  });

  testWidgets('settings list only what the device can do', (tester) async {
    final platform = FakeOhosFeaturesPlatform({
      OhosFeature.holdingHand,
      OhosFeature.controlCenterLyrics,
    });
    await pumpApp(tester, platform: platform, play: false);
    final navigator = Navigator.of(tester.element(find.byType(MainShell)));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) =>
              const Scaffold(body: SingleChildScrollView(child: OhosSection())),
        ),
      ),
    );
    await settle(tester);
    final l10n = AppLocalizations.of(tester.element(find.byType(OhosSection)));
    expect(find.text(l10n.ohosHoldingHand), findsOneWidget);
    expect(find.text(l10n.ohosControlCenterLyrics), findsOneWidget);
    expect(find.text(l10n.ohosDesktopLyrics), findsNothing);
    expect(find.text(l10n.ohosStandLyrics), findsNothing);
    expect(find.text(l10n.ohosContinuation), findsNothing);

    expect(platform.watchingHand, isTrue);
    await tester.tap(find.text(l10n.ohosHoldingHand));
    await settle(tester);
    expect(platform.watchingHand, isFalse);
  });

  testWidgets('other platforms have no such group', (tester) async {
    await pumpApp(tester, play: false);
    unawaited(
      Navigator.of(tester.element(find.byType(MainShell))).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: OhosSection()),
        ),
      ),
    );
    await settle(tester);
    expect(find.byType(Text), findsNothing);
  });

  testWidgets('standing the phone up opens the super lyrics', (tester) async {
    final platform = FakeOhosFeaturesPlatform();
    final playback = await pumpApp(tester, platform: platform);
    final preferences = tester
        .element(find.byType(MainShell))
        .read<PreferencesProvider>();
    void setStand(bool on) => preferences.update(
      preferences.prefs.copyWith(
        ohosFeatures: preferences.prefs.ohosFeatures.copyWith(standLyrics: on),
      ),
    );

    // Off by default
    platform.stand!(true);
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsNothing);

    setStand(true);
    await settle(tester);
    expect(platform.watchingStand, isTrue);
    platform.stand!(true);
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsOneWidget);
    platform.stand!(false);
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsNothing);

    // Nothing plays: nothing to show
    await playback.pause();
    platform.stand!(true);
    await settle(tester);
    expect(find.byType(SuperScreenPage), findsNothing);
  });

  testWidgets('hands the session over and takes one', (tester) async {
    final platform = FakeOhosFeaturesPlatform();
    final playback = await pumpApp(tester, platform: platform);
    await settle(tester, 20);
    final sent = PlaybackSession.fromJson(jsonDecode(platform.handovers.last!));
    expect(sent!.current.id, tracks.first.id);
    expect(sent.tracks, hasLength(3));

    platform.left!();
    await settle(tester, 2);
    expect(playback.isPlaying, isFalse);

    platform
      ..pending = (
        session: jsonEncode(
          const PlaybackSession(
            tracks: tracks,
            index: 1,
            current: SampleCatalog.track2,
          ).toJson(),
        ),
        position: const Duration(seconds: 30),
        playing: true,
      )
      ..arrived!();
    await settle(tester);
    expect(playback.currentTrack?.id, SampleCatalog.track2.id);
    expect(playback.position, const Duration(seconds: 30));
    // Signed out on this device: shown, but not started
    expect(playback.isPlaying, isFalse);
    await settle(tester, 60);
  });
}
