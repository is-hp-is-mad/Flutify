import 'dart:async';
import 'dart:convert';

import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/lyrics/amll_ttml_source.dart';
import 'package:flutify_app/services/lyrics/lyrics_resolver.dart';
import 'package:flutify_app/services/lyrics/lyrics_translation.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/player/lyrics/karaoke_line_view.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyric_line_view.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_translation_controls.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view_parts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';

const _sampleTtml = '''<?xml version="1.0" encoding="UTF-8"?>
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
    xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
    itunes:timing="Word"
    xml:lang="ja">
  <head>
    <metadata>
      <ttm:agent type="person" xml:id="v1"/>
      <ttm:agent type="person" xml:id="v2"/>
      <itunes:songwriters>
        <itunes:songwriter>Kenshi Yonezu</itunes:songwriter>
      </itunes:songwriters>
    </metadata>
  </head>
  <body>
    <div begin="00:01.000" end="00:08.000">
      <p begin="00:01.000" end="00:03.500" ttm:agent="v1" itunes:key="L1">
        <span begin="00:01.000" end="00:02.000">夢</span><span begin="00:02.000" end="00:03.500">ならば</span>
        <span ttm:role="x-translation" xml:lang="zh-Hans">如果只是一场梦</span>
        <span ttm:role="x-roman">yume naraba</span>
      </p>
      <p begin="00:04.000" end="00:07.500" ttm:agent="v2" itunes:key="L2">
        <span begin="00:04.000" end="00:05.500">どれほど</span><span begin="00:05.500" end="00:07.500">よかった</span>
        <span ttm:role="x-translation" xml:lang="zh-Hans">那该有多好</span>
        <span ttm:role="x-roman">dorehodo yokatta</span>
      </p>
    </div>
  </body>
</tt>''';

SpotifyTrack _track(String id, String name) => SpotifyTrack(
  id: id,
  name: name,
  uri: 'spotify:track:$id',
  artists: const [SpotifyArtist(id: 'ar1', name: 'Kenshi Yonezu')],
  album: const SpotifyAlbum(id: 'al1', name: 'STRAY SHEEP'),
  durationMs: 255000,
);

const _preliminaryLineSynced = SpotifyLyrics(
  syncType: 'LINE_SYNCED',
  language: 'ja',
  provider: LyricsProvider.spotify,
  lines: [
    LyricLine(startTimeMs: 1000, words: '夢ならば'),
    LyricLine(startTimeMs: 4000, words: 'どれほどよかった'),
  ],
);

void main() {
  group('Stage 3 end-to-end rich lyrics integration', () {
    testWidgets(
      'progressive LINE_SYNCED -> SYLLABLE_SYNCED upgrade and live lyricsKaraoke toggle',
      (tester) async {
        tester.view.physicalSize = const Size(420, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final preferences = PreferencesProvider(storage.preferences);
        // Spotify ranked first, AMLL TTML second + preferRichLyrics=true triggers
        // fast LINE_SYNCED preliminary frame followed by background SYLLABLE_SYNCED upgrade.
        preferences.update(
          preferences.prefs.copyWith(
            richLyricsEnabled: true,
            lyricsSourceOrder: const [
              LyricsSource.spotify,
              LyricsSource.amllTtml,
              LyricsSource.qqMusic,
              LyricsSource.netease,
              LyricsSource.lrclib,
            ],
            lyricsPreferRich: true,
            lyricsKaraoke: true,
            lyricsAutoTranslate: false,
            lyricsAutoPronunciation: false,
          ),
        );

        final amllGate = Completer<http.Response>();
        final amll = AmllTtmlLyricsSource(
          MockClient((req) {
            if (req.url.path.endsWith('/rich-prog.ttml')) {
              return amllGate.future;
            }
            return Future.value(http.Response('', 404));
          }),
        );

        final api = FakeSpotifyApiService(
          storage.auth,
          lyricsById: const {'rich-prog': _preliminaryLineSynced},
        );
        final resolver = LyricsResolver(
          api.getLyrics,
          amllTtml: amll,
          richLyricsEnabled: () => preferences.prefs.richLyricsEnabled,
          preferRichLyrics: () =>
              preferences.prefs.richLyricsEnabled &&
              preferences.prefs.lyricsPreferRich,
          sourceOrder: () => preferences.prefs.lyricsSourceOrder,
          translationEnabled: () => preferences.prefs.lyricsBilingual,
          pronunciationEnabled: () =>
              preferences.prefs.richLyricsEnabled &&
              preferences.prefs.lyricsAutoPronunciation,
        );
        final spotify = SpotifyProvider(api, storage.library, lyrics: resolver);
        final playback = PlaybackProvider(
          FakeAudioPlayerService(),
          storage.playback,
          audioLoader: FakeTrackAudioSource(),
        );
        final track = _track('rich-prog', 'Lemon');
        playback.positionNotifier.value = const Duration(milliseconds: 1500);

        addTearDown(() {
          if (!amllGate.isCompleted) amllGate.complete(http.Response('', 404));
          playback.dispose();
          spotify.dispose();
          preferences.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: preferences),
              ChangeNotifierProvider.value(value: spotify),
              ChangeNotifierProvider.value(value: playback),
            ],
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                backgroundColor: Colors.black,
                body: LyricsTranslationScope(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: LyricsView(
                          track: track,
                          appleMusicStyle: true,
                        ),
                      ),
                      const Positioned(
                        left: 16,
                        bottom: 24,
                        child: LyricsTranslationButton.player(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );

        // 1. Preliminary LINE_SYNCED renders immediately via LyricLineView.
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(LyricLineView), findsNWidgets(2));
        expect(find.byType(KaraokeLineView), findsNothing);
        expect(find.text('夢ならば'), findsOneWidget);

        // 2. Background AMLL TTML arrives -> upgrades seamlessly to KaraokeLineView
        //    without flashing the loading skeleton.
        amllGate.complete(
          http.Response.bytes(utf8.encode(_sampleTtml), 200),
        );
        await tester.pump();
        expect(find.byType(LyricsLoadingLines), findsNothing);
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(KaraokeLineView), findsNWidgets(2));
        expect(find.byType(LyricLineView), findsNothing);
        expect(find.textContaining('Kenshi Yonezu'), findsOneWidget);
        expect(find.text('歌词来自 AMLL TTML'), findsOneWidget);

        // 3. Turning off Settings -> lyricsKaraoke immediately falls back to LyricLineView.
        preferences.update(preferences.prefs.copyWith(lyricsKaraoke: false));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(KaraokeLineView), findsNothing);
        expect(find.byType(LyricLineView), findsNWidgets(2));
        expect(find.text('夢ならば'), findsOneWidget);

        // 4. Re-enabling lyricsKaraoke switches right back to KaraokeLineView.
        preferences.update(preferences.prefs.copyWith(lyricsKaraoke: true));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.byType(KaraokeLineView), findsNWidgets(2));
        expect(find.byType(LyricLineView), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'lyricsAutoPronunciation setting, per-song override, and ARB-localized popover',
      (tester) async {
        tester.view.physicalSize = const Size(420, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final preferences = PreferencesProvider(storage.preferences);
        preferences.update(
          preferences.prefs.copyWith(
            richLyricsEnabled: true,
            lyricsAutoTranslate: false,
            lyricsAutoPronunciation: false,
            lyricsKaraoke: true,
          ),
        );

        const richSongA = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'ja',
          provider: LyricsProvider.amllTtml,
          alternatives: [
            LyricsAlternative(
              language: 'en',
              lines: ['If only this were a dream'],
            ),
          ],
          lines: [
            LyricLine(
              startTimeMs: 1000,
              endTimeMs: 3500,
              words: '夢ならば',
              translation: '如果只是一场梦',
              pronunciation: 'yume naraba',
              wordTimings: [
                LyricWord(
                  startTimeMs: 1000,
                  endTimeMs: 2000,
                  text: '夢',
                  pronunciation: 'yume',
                ),
                LyricWord(
                  startTimeMs: 2000,
                  endTimeMs: 3500,
                  text: 'ならば',
                  pronunciation: 'naraba',
                ),
              ],
            ),
          ],
        );
        const richSongB = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'ja',
          provider: LyricsProvider.amllTtml,
          alternatives: [
            LyricsAlternative(
              language: 'en',
              lines: ['Shining sea'],
            ),
          ],
          lines: [
            LyricLine(
              startTimeMs: 1000,
              endTimeMs: 3500,
              words: '光る海',
              translation: '闪耀的海',
              pronunciation: 'hikaru umi',
              wordTimings: [
                LyricWord(
                  startTimeMs: 1000,
                  endTimeMs: 2200,
                  text: '光る',
                  pronunciation: 'hikaru',
                ),
                LyricWord(
                  startTimeMs: 2200,
                  endTimeMs: 3500,
                  text: '海',
                  pronunciation: 'umi',
                ),
              ],
            ),
          ],
        );

        final api = FakeSpotifyApiService(
          storage.auth,
          lyricsById: const {'song-a': richSongA, 'song-b': richSongB},
        );
        final spotify = SpotifyProvider(api, storage.library);
        final playback = PlaybackProvider(
          FakeAudioPlayerService(),
          storage.playback,
          audioLoader: FakeTrackAudioSource(),
        );
        final translation = LyricsTranslationController(
          lookup: spotify.fetchLyricsTranslation,
        );
        final currentTrack = ValueNotifier<SpotifyTrack>(_track('song-a', 'A'));
        final currentLocale = ValueNotifier<Locale>(const Locale('en'));

        playback.positionNotifier.value = const Duration(milliseconds: 1500);

        addTearDown(() {
          currentTrack.dispose();
          currentLocale.dispose();
          translation.dispose();
          playback.dispose();
          spotify.dispose();
          preferences.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: preferences),
              ChangeNotifierProvider.value(value: spotify),
              ChangeNotifierProvider.value(value: playback),
              ChangeNotifierProvider.value(value: translation),
            ],
            child: ValueListenableBuilder<Locale>(
              valueListenable: currentLocale,
              builder: (_, locale, _) => MaterialApp(
                locale: locale,
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: Scaffold(
                  backgroundColor: Colors.black,
                  body: ValueListenableBuilder<SpotifyTrack>(
                    valueListenable: currentTrack,
                    builder: (_, track, _) => Stack(
                      children: [
                        Positioned.fill(
                          child: LyricsView(
                            track: track,
                            appleMusicStyle: true,
                          ),
                        ),
                        const Positioned(
                          left: 16,
                          bottom: 24,
                          child: LyricsTranslationButton.player(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.pumpAndSettle();
        expect(translation.pronunciationAvailable, isTrue);
        expect(translation.showPronunciation, isFalse);

        // 1. Turning on lyricsAutoPronunciation automatically enables pronunciation.
        preferences.update(
          preferences.prefs.copyWith(lyricsAutoPronunciation: true),
        );
        await tester.pumpAndSettle();
        expect(translation.showPronunciation, isTrue);

        // 2. Popover uses ARB l10n strings (English locale -> Translation / Pronunciation).
        await tester.tap(find.byType(LyricsTranslationButton));
        await tester.pumpAndSettle();
        expect(find.text('Translation'), findsOneWidget);
        expect(find.text('Pronunciation'), findsOneWidget);

        // 3. Manually turn pronunciation OFF via popover.
        await tester.tap(
          find.byKey(const ValueKey('lyrics-aux-pronunciation-row')),
        );
        await tester.pumpAndSettle();
        expect(translation.showPronunciation, isFalse);

        // Dismiss popover by tapping outside.
        await tester.tapAt(const Offset(350, 100));
        await tester.pumpAndSettle();

        // 4. Unrelated preference change on the same song respects manual toggle OFF.
        preferences.update(preferences.prefs.copyWith(lyricsScale: 1.1));
        await tester.pumpAndSettle();
        expect(translation.showPronunciation, isFalse);

        // 5. Switching to the next song clears per-song override and auto-enables
        //    pronunciation again because lyricsAutoPronunciation is true.
        currentTrack.value = _track('song-b', 'B');
        await tester.pumpAndSettle();
        expect(translation.pronunciationAvailable, isTrue);
        expect(translation.showPronunciation, isTrue);

        // 6. Verify Chinese ARB labels in popover too (zh -> 译文 / 发音).
        currentLocale.value = const Locale('zh');
        await tester.pumpAndSettle();
        await tester.tap(find.byType(LyricsTranslationButton));
        await tester.pumpAndSettle();
        expect(find.text('译文'), findsOneWidget);
        expect(find.text('发音'), findsOneWidget);

        // Toggle translation ON inside popover while keeping pronunciation ON.
        await tester.tap(
          find.byKey(const ValueKey('lyrics-aux-translation-row')),
        );
        await tester.pumpAndSettle();
        expect(translation.showTranslation, isTrue);
        expect(translation.showPronunciation, isTrue);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'LyricsView renders classic LyricLineView when richLyricsEnabled is false and switches live to KaraokeLineView when turned ON',
      (tester) async {
        tester.view.physicalSize = const Size(420, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final preferences = PreferencesProvider(storage.preferences);
        // Default richLyricsEnabled must be false.
        expect(preferences.prefs.richLyricsEnabled, isFalse);
        preferences.update(
          preferences.prefs.copyWith(
            lyricsAutoTranslate: false,
            lyricsAutoPronunciation: true,
          ),
        );

        const richDuet = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'ja',
          provider: LyricsProvider.amllTtml,
          songwriters: ['Kenshi Yonezu'],
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 6000,
              words: '夢ならば',
              translation: '如果只是一场梦',
              pronunciation: 'yume naraba',
              agentId: 'v1',
              alignment: LyricAlignment.start,
              wordTimings: [
                LyricWord(
                  startTimeMs: 0,
                  endTimeMs: 2500,
                  text: '夢',
                  pronunciation: 'yume',
                ),
                LyricWord(
                  startTimeMs: 2500,
                  endTimeMs: 6000,
                  text: 'ならば',
                  pronunciation: 'naraba',
                ),
              ],
              backgroundText: '(echo vocal)',
              backgroundWords: [
                LyricWord(startTimeMs: 3000, endTimeMs: 5500, text: '(echo vocal)'),
              ],
            ),
            LyricLine(
              startTimeMs: 3000,
              endTimeMs: 8000,
              words: 'どれほどよかった',
              translation: '那该有多好',
              pronunciation: 'dorehodo yokatta',
              agentId: 'v2',
              alignment: LyricAlignment.end,
              wordTimings: [
                LyricWord(
                  startTimeMs: 3000,
                  endTimeMs: 8000,
                  text: 'どれほどよかった',
                  pronunciation: 'dorehodo yokatta',
                ),
              ],
            ),
          ],
        );

        final api = FakeSpotifyApiService(
          storage.auth,
          lyricsById: const {'opt-in-live': richDuet},
        );
        final spotify = SpotifyProvider(api, storage.library);
        final playback = PlaybackProvider(
          FakeAudioPlayerService(),
          storage.playback,
          audioLoader: FakeTrackAudioSource(),
        );
        final translation = LyricsTranslationController(
          lookup: spotify.fetchLyricsTranslation,
        );
        final track = _track('opt-in-live', 'Opt-in Live');
        // Overlap region (4000ms is inside line 0 [0..6000] AND line 1 [3000..8000]).
        playback.positionNotifier.value = const Duration(milliseconds: 4000);

        addTearDown(() {
          translation.dispose();
          playback.dispose();
          spotify.dispose();
          preferences.dispose();
        });

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: preferences),
              ChangeNotifierProvider.value(value: spotify),
              ChangeNotifierProvider.value(value: playback),
              ChangeNotifierProvider.value(value: translation),
            ],
            child: MaterialApp(
              locale: const Locale('zh'),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Scaffold(
                backgroundColor: Colors.black,
                body: Stack(
                  children: [
                    Positioned.fill(
                      child: LyricsView(
                        track: track,
                        appleMusicStyle: true,
                        topInset: 96,
                      ),
                    ),
                    const Positioned(
                      left: 16,
                      bottom: 24,
                      child: LyricsTranslationButton.player(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // 1. Classic mode (richLyricsEnabled == false):
        //    - Uses LyricLineView (never KaraokeLineView)
        //    - Strips duet 85% width constraint, x-bg vocals, pronunciation, songwriters
        //    - Keeps LyricsEdgeMask.topClip == 96
        //    - Uses classic single-line timing (only line 1 has distance == 0 at 4000ms)
        expect(find.byType(KaraokeLineView), findsNothing);
        expect(find.byType(LyricLineView), findsNWidgets(2));
        expect(find.byType(FractionallySizedBox), findsNothing);
        expect(find.text('(echo vocal)'), findsNothing);
        expect(find.text('yume naraba'), findsNothing);
        expect(find.textContaining('Kenshi Yonezu'), findsNothing);
        expect(
          tester.widget<LyricsEdgeMask>(find.byType(LyricsEdgeMask)).topClip,
          96.0,
        );
        final classicLines = tester
            .widgetList<LyricLineView>(find.byType(LyricLineView))
            .toList();
        expect(classicLines[0].alignment, LyricAlignment.full);
        expect(classicLines[1].alignment, LyricAlignment.full);
        expect(classicLines[0].distance, isNot(0));
        expect(classicLines[1].distance, 0);

        // LyricsTranslationButton acts as classic single translation toggle (no dual popover!).
        expect(translation.showTranslation, isFalse);
        await tester.tap(find.byType(LyricsTranslationButton));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('lyrics-aux-translation-row')),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('lyrics-aux-pronunciation-row')),
          findsNothing,
        );
        expect(translation.showTranslation, isTrue);
        // Tap again cancels translation directly.
        await tester.tap(find.byType(LyricsTranslationButton));
        await tester.pumpAndSettle();
        expect(translation.showTranslation, isFalse);

        // 2. Live enable richLyricsEnabled -> true:
        //    - Immediately switches to KaraokeLineView with duet 85%, overlap active, songwriters,
        //      auto-pronunciation, and dual Translation / Pronunciation popover!
        preferences.update(preferences.prefs.copyWith(richLyricsEnabled: true));
        await tester.pumpAndSettle();

        expect(find.byType(KaraokeLineView), findsNWidgets(2));
        expect(find.byType(LyricLineView), findsNothing);
        expect(find.byType(FractionallySizedBox), findsNWidgets(2));
        expect(find.textContaining('Kenshi Yonezu'), findsOneWidget);
        final richLines = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(richLines[0].isActive, isTrue);
        expect(richLines[1].isActive, isTrue);
        expect(translation.showPronunciation, isTrue);

        await tester.tap(find.byType(LyricsTranslationButton));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('lyrics-aux-translation-row')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('lyrics-aux-pronunciation-row')),
          findsOneWidget,
        );

        // 3. Live disable richLyricsEnabled -> false:
        //    - Closes dual popover and returns cleanly to classic LyricLineView!
        preferences.update(preferences.prefs.copyWith(richLyricsEnabled: false));
        await tester.pumpAndSettle();
        expect(find.byType(KaraokeLineView), findsNothing);
        expect(find.byType(LyricLineView), findsNWidgets(2));
        expect(
          find.byKey(const ValueKey('lyrics-aux-translation-row')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
