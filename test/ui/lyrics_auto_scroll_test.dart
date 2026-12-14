import 'package:flutify_app/core/utils/artwork_palette.dart';
import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_translation_controls.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';

/// Regression: the scroll that follows line changes may only happen on the
/// lyrics area itself.
///
/// It used to center the current line with the static
/// Scrollable.ensureVisible, which scrolls outward through every nested
/// scroll container,
/// so the right panel's "Now Playing" list slid as a whole along with lyric
/// line changes.
void main() {
  const track = SpotifyTrack(
    id: 'synthetic-1',
    name: 'Synthetic One',
    durationMs: 60000,
  );

  testWidgets(
    'shared translation toolbar follows cached track changes without build notifications',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final playback = PlaybackProvider(
        FakeAudioPlayerService(),
        storage.playback,
        audioLoader: FakeTrackAudioSource(),
      );
      final spotify = SpotifyProvider(
        FakeSpotifyApiService(
          storage.auth,
          lyricsById: {
            for (final id in ['one', 'two'])
              id: SpotifyLyrics(
                language: 'ja',
                lines: [LyricLine(startTimeMs: 0, words: '歌詞 $id')],
                alternatives: [
                  LyricsAlternative(language: 'zh-Hans', lines: ['译词 $id']),
                ],
              ),
          },
        ),
        storage.library,
      );
      const first = SpotifyTrack(
        id: 'one',
        uri: 'spotify:track:one',
        name: 'One',
      );
      const second = SpotifyTrack(
        id: 'two',
        uri: 'spotify:track:two',
        name: 'Two',
      );
      await spotify.fetchLyrics(LyricsQuery.fromTrack(first));
      await spotify.fetchLyrics(LyricsQuery.fromTrack(second));
      final selected = ValueNotifier(first);
      addTearDown(selected.dispose);
      addTearDown(playback.dispose);
      addTearDown(spotify.dispose);
      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: playback),
            ChangeNotifierProvider.value(value: spotify),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: LyricsTranslationScope(
                child: Column(
                  children: [
                    const LyricsTranslationButton(),
                    Expanded(
                      child: ValueListenableBuilder<SpotifyTrack>(
                        valueListenable: selected,
                        builder: (_, value, _) => LyricsView(track: value),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('译词 one'), findsOneWidget);
      selected.value = second;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('译词 one'), findsNothing);
      expect(find.text('译词 two'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets('歌词切行：内层歌词滚动，外层列表纹丝不动', (tester) async {
    tester.view.physicalSize = const Size(900, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    ArtworkPalette.enabled = false;

    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final lyrics = SpotifyLyrics(
      lines: [
        for (var i = 0; i < 40; i++)
          LyricLine(startTimeMs: i * 1000, words: 'Line $i'),
      ],
    );
    final playback = PlaybackProvider(
      FakeAudioPlayerService(),
      storage.playback,
      audioLoader: FakeTrackAudioSource(),
    );
    addTearDown(playback.dispose);
    final outer = ScrollController();
    addTearDown(outer.dispose);

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: playback),
          ChangeNotifierProvider(
            create: (_) => SpotifyProvider(
              FakeSpotifyApiService(
                storage.auth,
                lyricsById: {'synthetic-1': lyrics},
              ),
              storage.library,
            ),
          ),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          home: Scaffold(
            // The outer list simulates the right panel's "Now Playing" detail list: the
            // lyrics card is just one of its children
            body: ListView(
              controller: outer,
              children: [
                const SizedBox(height: 120),
                const SizedBox(height: 300, child: LyricsView(track: track)),
                const SizedBox(height: 2000),
              ],
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Line 0'), findsOneWidget);

    final inner = tester
        .widget<SingleChildScrollView>(
          find.descendant(
            of: find.byType(LyricsView),
            matching: find.byType(SingleChildScrollView),
          ),
        )
        .controller!;
    expect(outer.offset, 0);

    // Push progress to a later line (line change lead is 300ms, 25s → around
    // line 25)
    playback.positionNotifier.value = const Duration(seconds: 25);
    await tester.pump();
    // The scroll animation's Ticker starts timing on the next frame
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 700));

    expect(inner.offset, greaterThan(0), reason: '歌词区应滚到当前行');
    expect(outer.offset, 0, reason: '外层列表不能被歌词切行带着滚');

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 11));
  });
}
