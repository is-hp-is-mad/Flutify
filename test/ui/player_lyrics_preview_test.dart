import 'dart:async';

import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/main.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/main_shell.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_translation_controls.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view.dart';
import 'package:flutify_app/ui/screens/player/player_expansion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../support/player_lyrics.dart';

const _track = SpotifyTrack(
  id: 'preview-track',
  name: 'Preview Song',
  artists: [SpotifyArtist(id: 'preview-artist', name: 'Preview Artist')],
  durationMs: 180000,
);

Future<void> _frames(WidgetTester tester, [int count = 8]) async {
  for (var i = 0; i < count; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Opens the Android player screen (the default platform in tests).
Future<PlaybackProvider> _open(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  bool withLyrics = true,
}) async {
  final palette = ArtworkPalette.enabled;
  ArtworkPalette.enabled = false;
  addTearDown(() => ArtworkPalette.enabled = palette);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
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
          if (withLyrics)
            _track.id: SpotifyLyrics(
              language: 'en',
              lines: List.generate(
                20,
                (i) => LyricLine(startTimeMs: i * 4000, words: 'Line $i'),
              ),
            ),
        },
      ),
      trackAudioLoader: FakeTrackAudioSource(),
    ),
  );
  await _frames(tester);
  final playback = tester
      .element(find.byType(MainShell))
      .read<PlaybackProvider>();
  await playback.playTrack(_track, contextQueue: [_track]);
  await _frames(tester);
  // Not through the mini player: wide windows have none
  unawaited(FullPlayerSheet.show(tester.element(find.byType(MainShell))));
  await _frames(tester);
  return playback;
}

Finder _line(int index) =>
    find.descendant(of: lyricsPreview, matching: find.text('Line $index'));

void main() {
  testWidgets('the preview follows the song under the artwork', (tester) async {
    final playback = await _open(tester);
    final artwork = tester.getRect(
      find.descendant(
        of: find.byType(FullPlayerSheet),
        matching: find.byType(PlayerArtworkHero),
      ),
    );
    final preview = tester.getRect(lyricsPreview);
    expect(preview.top, greaterThanOrEqualTo(artwork.bottom));
    expect(preview.height, greaterThanOrEqualTo(48));
    expect(
      preview.bottom,
      lessThanOrEqualTo(
        tester.getRect(find.byKey(const ValueKey('player-card-title'))).top,
      ),
    );
    expect(_line(0), findsOneWidget);
    expect(_line(1), findsOneWidget);

    playback.positionNotifier.value = const Duration(milliseconds: 20500);
    await _frames(tester);
    expect(_line(4), findsNothing);
    expect(_line(5), findsOneWidget);
    expect(_line(6), findsOneWidget);

    // The end of the song stays full instead of scrolling the lines away
    playback.positionNotifier.value = const Duration(seconds: 170);
    await _frames(tester);
    expect(_line(18), findsOneWidget);
    expect(_line(19), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the preview opens the lyrics, the small artwork closes them', (
    tester,
  ) async {
    await _open(tester);
    final player = find.byType(FullPlayerSheet);
    expect(
      find.descendant(of: player, matching: find.byTooltip('歌词')),
      findsNothing,
      reason: 'the Android player has no separate lyrics button',
    );
    expect(find.byType(LyricsTranslationToggle), findsNothing);

    await openPlayerLyrics(tester);
    await _frames(tester);
    expect(find.byType(LyricsView), findsOneWidget);
    expect(find.byType(LyricsTranslationToggle).hitTestable(), findsOneWidget);
    expect(find.byType(LyricsTranslationButton), findsNothing);
    expect(lyricsPreview, findsNothing);

    await closePlayerLyrics(tester);
    await _frames(tester);
    expect(find.byType(LyricsView), findsNothing);
    expect(find.byType(LyricsTranslationToggle), findsNothing);
    expect(lyricsPreview.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a track without lyrics still leads to the lyrics view', (
    tester,
  ) async {
    await _open(tester, withLyrics: false);
    expect(
      find.descendant(of: lyricsPreview, matching: find.text('暂无歌词')),
      findsOneWidget,
    );
    await openPlayerLyrics(tester);
    await _frames(tester);
    expect(find.byType(LyricsView), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final size in const [Size(320, 520), Size(844, 390), Size(1280, 800)]) {
    testWidgets('the preview stays tappable at $size', (tester) async {
      await _open(tester, size: size);
      expect(lyricsPreview.hitTestable(), findsOneWidget);
      expect(
        tester.getSize(lyricsPreview).height,
        greaterThanOrEqualTo(47.9),
        reason: 'a full touch target even on short screens',
      );
      await openPlayerLyrics(tester);
      await _frames(tester);
      // Not counting the one in the desktop layout's right panel
      expect(
        find.descendant(
          of: find.byType(FullPlayerSheet),
          matching: find.byType(LyricsView),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the artwork is reachable again after the card has folded', (
    tester,
  ) async {
    await _open(tester);
    await openPlayerLyrics(tester);
    await _frames(tester);
    final title = find.byKey(const ValueKey('player-card-title'));
    await tester.pump(const Duration(seconds: 4));
    await _frames(tester);
    expect(title.hitTestable(), findsNothing);

    // Pulling the lyrics down brings the card back, small artwork included
    await tester.dragFrom(const Offset(100, 300), const Offset(0, 60));
    await _frames(tester);
    expect(title.hitTestable(), findsOneWidget);
    await closePlayerLyrics(tester);
    await _frames(tester);
    expect(lyricsPreview.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
