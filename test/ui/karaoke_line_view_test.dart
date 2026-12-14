import 'dart:ui' show lerpDouble;

import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/lyrics/lyrics_translation.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/lyrics/apple_music_motion.dart';
import 'package:flutify_app/ui/screens/player/lyrics/breathing_dots.dart';
import 'package:flutify_app/ui/screens/player/lyrics/karaoke_line_view.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyric_line_view.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_translation_controls.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view_parts.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_background.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';

void main() {
  group('AppleMusicMotion 7.0 constants & decoupled curves', () {
    test(
      'dynamic syllable duration & lead maps [200, 750]ms to [480, 750]ms',
      () {
        expect(AppleMusicMotion.wordLeadMs, 100);
        expect(AppleMusicMotion.dynamicSyllableDurationMs(0), 480);
        expect(AppleMusicMotion.dynamicSyllableDurationMs(200), 480);
        expect(AppleMusicMotion.dynamicSyllableDurationMs(475), 615);
        expect(AppleMusicMotion.dynamicSyllableDurationMs(750), 750);
        expect(AppleMusicMotion.dynamicSyllableDurationMs(2000), 750);
        expect(
          AppleMusicMotion.lineLeadMs(isSyllable: false, exitingGap: false),
          500,
        );
        expect(
          AppleMusicMotion.lineLeadMs(isSyllable: false, exitingGap: true),
          1300,
        );
        expect(AppleMusicMotion.floatMinDurationMs, 1000);
        expect(AppleMusicMotion.floatSettleDurationMs, 600);
        expect(AppleMusicMotion.browsingInactiveAlpha, 0.45);
        expect(AppleMusicMotion.bgVocalActiveAlpha, 0.35);
        expect(AppleMusicMotion.featherWidthDp, 30.0);
        expect(AppleMusicMotion.syllableLiftDp, -2.0);
        expect(AppleMusicMotion.duetMaxWidthFactor, 0.85);
      },
    );

    test(
      'decoupled Activate and Deactivate curves match Apple Music 7.0 exact timings',
      () {
        // Activate: Scale delay 150ms, dur 500ms (moveCurve); Alpha delay 250ms, dur 250ms (focusCurve)
        expect(AppleMusicMotion.activateScale(0), closeTo(0.98, 1e-6));
        expect(AppleMusicMotion.activateScale(150), closeTo(0.98, 1e-6));
        expect(
          AppleMusicMotion.activateScale(200),
          closeTo(
            lerpDouble(
              0.98,
              1.0,
              AppleMusicMotion.moveCurve.transform(50 / 500),
            )!,
            1e-6,
          ),
        );
        expect(AppleMusicMotion.activateAlpha(200), closeTo(0.18, 1e-6));
        expect(AppleMusicMotion.activateAlpha(250), closeTo(0.18, 1e-6));
        expect(
          AppleMusicMotion.activateAlpha(375),
          closeTo(
            lerpDouble(0.18, 0.94, AppleMusicMotion.focusCurve.transform(0.5))!,
            1e-6,
          ),
        );
        expect(AppleMusicMotion.activateAlpha(500), closeTo(0.94, 1e-6));
        expect(AppleMusicMotion.activateScale(650), closeTo(1.00, 1e-6));

        // Deactivate: Scale delay 50ms, dur 350ms (moveCurve); Alpha delay 250ms, dur 350ms (focusCurve)
        expect(AppleMusicMotion.deactivateScale(50), closeTo(1.00, 1e-6));
        expect(
          AppleMusicMotion.deactivateScale(225),
          closeTo(
            lerpDouble(1.0, 0.98, AppleMusicMotion.moveCurve.transform(0.5))!,
            1e-6,
          ),
        );
        expect(AppleMusicMotion.deactivateScale(400), closeTo(0.98, 1e-6));
        expect(AppleMusicMotion.deactivateAlpha(250), closeTo(0.94, 1e-6));
        expect(
          AppleMusicMotion.deactivateAlpha(425),
          closeTo(
            lerpDouble(0.94, 0.18, AppleMusicMotion.focusCurve.transform(0.5))!,
            1e-6,
          ),
        );
        expect(AppleMusicMotion.deactivateAlpha(600), closeTo(0.18, 1e-6));
      },
    );
  });

  group('LyricLineView decoupled Activate / Deactivate & browsing alpha', () {
    testWidgets(
      'Activate & Deactivate animate Scale and Alpha on decoupled timelines',
      (tester) async {
        Widget host(int distance) => MaterialApp(
          home: Scaffold(
            body: LyricLineView(
              text: 'Decoupled motion',
              distance: distance,
              appleMusicStyle: true,
            ),
          ),
        );

        double textAlpha() =>
            tester.widget<Text>(find.text('Decoupled motion')).style!.color!.a;
        double lineScale() => tester
            .widget<Transform>(
              find.descendant(
                of: find.byType(LyricLineView),
                matching: find.byType(Transform),
              ),
            )
            .transform
            .entry(0, 0);

        await tester.pumpWidget(host(1));
        expect(textAlpha(), closeTo(0.18, 1e-3));
        expect(lineScale(), closeTo(0.98, 1e-3));

        // Switch to Active (distance 0)
        await tester.pumpWidget(host(0));
        await tester.pump();
        // At 200ms: Scale has already been rising for 50ms, Alpha is still delayed at 0.18!
        await tester.pump(const Duration(milliseconds: 200));
        expect(textAlpha(), closeTo(0.18, 1e-3));
        expect(lineScale(), closeTo(AppleMusicMotion.activateScale(200), 1e-3));
        // At 375ms: both Scale and Alpha are mid-flight on their own curves!
        await tester.pump(const Duration(milliseconds: 175));
        expect(textAlpha(), closeTo(AppleMusicMotion.activateAlpha(375), 1e-3));
        expect(lineScale(), closeTo(AppleMusicMotion.activateScale(375), 1e-3));
        // At 650ms: both settled.
        await tester.pump(const Duration(milliseconds: 275));
        expect(textAlpha(), closeTo(0.94, 1e-3));
        expect(lineScale(), closeTo(1.00, 1e-3));

        // Switch to Inactive (distance 1)
        await tester.pumpWidget(host(1));
        await tester.pump();
        // At 200ms: Scale already shrinking for 150ms, Alpha still held at 0.94!
        await tester.pump(const Duration(milliseconds: 200));
        expect(textAlpha(), closeTo(0.94, 1e-3));
        expect(
          lineScale(),
          closeTo(AppleMusicMotion.deactivateScale(200), 1e-3),
        );
        // At 425ms: Scale settled at 0.98, Alpha halfway down!
        await tester.pump(const Duration(milliseconds: 225));
        expect(lineScale(), closeTo(0.98, 1e-3));
        expect(
          textAlpha(),
          closeTo(AppleMusicMotion.deactivateAlpha(425), 1e-3),
        );
        // At 600ms: fully settled.
        await tester.pump(const Duration(milliseconds: 200));
        expect(textAlpha(), closeTo(0.18, 1e-3));
        expect(lineScale(), closeTo(0.98, 1e-3));
      },
    );

    testWidgets(
      'browsing lifts inactive lines to 0.45 / 0.98 while keeping active at 0.94 / 1.0',
      (tester) async {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  LyricLineView(
                    text: 'Active line',
                    distance: 0,
                    focusAll: true,
                    isBrowsing: true,
                    appleMusicStyle: true,
                  ),
                  LyricLineView(
                    text: 'Inactive line',
                    distance: 1,
                    focusAll: true,
                    isBrowsing: true,
                    appleMusicStyle: true,
                  ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final activeText = tester.widget<Text>(find.text('Active line'));
        final inactiveText = tester.widget<Text>(find.text('Inactive line'));
        expect(activeText.style!.color!.a, closeTo(0.94, 1e-3));
        expect(inactiveText.style!.color!.a, closeTo(0.45, 1e-3));

        final transforms = tester
            .widgetList<Transform>(find.byType(Transform))
            .toList();
        expect(transforms[0].transform.entry(0, 0), closeTo(1.0, 1e-3));
        expect(transforms[1].transform.entry(0, 0), closeTo(0.98, 1e-3));
      },
    );

    testWidgets('Apple style translation does not shift main lyric upward', (
      tester,
    ) async {
      Future<void> pumpWithProgress(double p) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LyricLineView(
                text: 'Anchor stays still',
                translation: '译文展开主行不跳动',
                translationProgress: p,
                distance: 0,
                appleMusicStyle: true,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpWithProgress(0);
      final beforeY = tester.getTopLeft(find.text('Anchor stays still')).dy;
      await pumpWithProgress(1);
      final afterY = tester.getTopLeft(find.text('Anchor stays still')).dy;
      expect(afterY, closeTo(beforeY, 0.01));
    });
  });

  group('LyricsView rich karaoke, duet, bg vocals, endTimeMs gaps & popover', () {
    Future<
      ({PlaybackProvider playback, LyricsTranslationController translation})
    >
    mountRichLyrics(
      WidgetTester tester, {
      required SpotifyLyrics lyrics,
      bool karaokeEnabled = true,
      bool autoTranslate = false,
      bool includeButton = false,
      Locale locale = const Locale('zh'),
    }) async {
      tester.view.physicalSize = const Size(420, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final playback = PlaybackProvider(
        FakeAudioPlayerService(),
        storage.playback,
        audioLoader: FakeTrackAudioSource(),
      );
      final preferences = PreferencesProvider(storage.preferences);
      preferences.update(
        preferences.prefs.copyWith(
          richLyricsEnabled: true,
          lyricsAutoTranslate: autoTranslate,
        ),
      );
      final translation = LyricsTranslationController();
      final spotify = SpotifyProvider(
        FakeSpotifyApiService(storage.auth, lyricsById: {'rich-1': lyrics}),
        storage.library,
      );
      addTearDown(playback.dispose);
      addTearDown(preferences.dispose);
      addTearDown(translation.dispose);
      addTearDown(spotify.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: playback),
            ChangeNotifierProvider.value(value: preferences),
            ChangeNotifierProvider.value(value: spotify),
            ChangeNotifierProvider.value(value: translation),
          ],
          child: MaterialApp(
            locale: locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              backgroundColor: Colors.black,
              body: Stack(
                children: [
                  Positioned.fill(
                    child: LyricsView(
                      track: const SpotifyTrack(
                        id: 'rich-1',
                        uri: 'spotify:track:rich-1',
                        name: 'Rich Song',
                      ),
                      appleMusicStyle: true,
                      karaokeEnabled: karaokeEnabled,
                    ),
                  ),
                  if (includeButton)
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
      return (playback: playback, translation: translation);
    }

    testWidgets(
      'karaoke renders duet 85% width, collapses bg vocals when inactive, and shows songwriters',
      (tester) async {
        const rich = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'en',
          provider: LyricsProvider.amllTtml,
          songwriters: ['Elena Vance', 'Aoi Takahashi'],
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 4000,
              words: 'Left vocalist singing',
              agentId: 'v1',
              alignment: LyricAlignment.start,
              wordTimings: [
                LyricWord(startTimeMs: 0, endTimeMs: 1200, text: 'Left'),
                LyricWord(
                  startTimeMs: 1200,
                  endTimeMs: 1300,
                  text: ' ',
                  isWhitespace: true,
                ),
                LyricWord(startTimeMs: 1300, endTimeMs: 2600, text: 'vocalist'),
                LyricWord(
                  startTimeMs: 2600,
                  endTimeMs: 2700,
                  text: ' ',
                  isWhitespace: true,
                ),
                LyricWord(startTimeMs: 2700, endTimeMs: 4000, text: 'singing'),
              ],
              backgroundText: '(soft echo)',
              backgroundWords: [
                LyricWord(
                  startTimeMs: 2000,
                  endTimeMs: 3900,
                  text: '(soft echo)',
                ),
              ],
            ),
            LyricLine(
              startTimeMs: 4500,
              endTimeMs: 9000,
              words: 'Right vocalist replies',
              agentId: 'v2',
              alignment: LyricAlignment.end,
              wordTimings: [
                LyricWord(startTimeMs: 4500, endTimeMs: 5800, text: 'Right'),
                LyricWord(
                  startTimeMs: 5800,
                  endTimeMs: 5900,
                  text: ' ',
                  isWhitespace: true,
                ),
                LyricWord(startTimeMs: 5900, endTimeMs: 7200, text: 'vocalist'),
                LyricWord(
                  startTimeMs: 7200,
                  endTimeMs: 7300,
                  text: ' ',
                  isWhitespace: true,
                ),
                LyricWord(startTimeMs: 7300, endTimeMs: 9000, text: 'replies'),
              ],
              backgroundText: '(background harmony)',
              backgroundWords: [
                LyricWord(
                  startTimeMs: 7000,
                  endTimeMs: 8800,
                  text: '(background harmony)',
                ),
              ],
            ),
          ],
        );

        final app = await mountRichLyrics(tester, lyrics: rich);
        expect(find.byType(KaraokeLineView), findsNWidgets(2));
        expect(find.byType(LyricsEdgeMask), findsOneWidget);
        expect(
          tester.widget<LyricsEdgeMask>(find.byType(LyricsEdgeMask)).additive,
          isTrue,
        );
        expect(find.textContaining('Elena Vance'), findsOneWidget);

        // Duet lines constrain width to 85% via FractionallySizedBox.
        final boxes = tester
            .widgetList<FractionallySizedBox>(find.byType(FractionallySizedBox))
            .toList();
        expect(boxes, hasLength(2));
        expect(boxes[0].widthFactor, closeTo(0.85, 1e-6));
        expect(boxes[1].widthFactor, closeTo(0.85, 1e-6));

        // Right-aligned duet line sits flush with the right edge of its container.
        final line0Rect = tester.getRect(
          find.byType(FractionallySizedBox).at(0),
        );
        final line1Rect = tester.getRect(
          find.byType(FractionallySizedBox).at(1),
        );
        expect(line1Rect.right, greaterThan(line0Rect.right));

        // At t = 0: Line 0 is active (bg expanded), Line 1 is inactive (bg collapsed to 0!).
        final line1HeightInactive = tester
            .getSize(find.byType(KaraokeLineView).at(1))
            .height;

        // Move to Line 1 (t = 5000ms): Line 1 expands its bg vocals, Line 0 collapses its bg!
        app.playback.positionNotifier.value = const Duration(
          milliseconds: 5000,
        );
        await tester.pumpAndSettle();
        final line1HeightActive = tester
            .getSize(find.byType(KaraokeLineView).at(1))
            .height;
        expect(
          line1HeightActive,
          greaterThan(line1HeightInactive + 20),
          reason:
              'Background vocals must collapse when inactive and expand when active',
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'endTimeMs >= 7000ms gap without blank lines unfocuses line and shows right-aligned BreathingDots',
      (tester) async {
        const gapLyrics = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'en',
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 4000,
              words: 'Before instrumental solo',
              wordTimings: [
                LyricWord(
                  startTimeMs: 0,
                  endTimeMs: 4000,
                  text: 'Before instrumental solo',
                ),
              ],
            ),
            // 8000ms gap: 4000 -> 12000, NO blank line!
            LyricLine(
              startTimeMs: 12000,
              endTimeMs: 16000,
              words: 'After solo on right',
              agentId: 'v2',
              alignment: LyricAlignment.end,
              wordTimings: [
                LyricWord(
                  startTimeMs: 12000,
                  endTimeMs: 16000,
                  text: 'After solo on right',
                ),
              ],
            ),
          ],
        );

        final app = await mountRichLyrics(tester, lyrics: gapLyrics);
        // Active at t = 1000ms: no BreathingDots
        app.playback.positionNotifier.value = const Duration(
          milliseconds: 1000,
        );
        await tester.pumpAndSettle();
        expect(find.byType(BreathingDots), findsNothing);
        expect(
          tester
              .widget<KaraokeLineView>(find.byType(KaraokeLineView).at(0))
              .isActive,
          isTrue,
        );

        // Inside gap at t = 7000ms: Line 0 is unfocused AND BreathingDots appear aligned right!
        app.playback.positionNotifier.value = const Duration(
          milliseconds: 7000,
        );
        await tester.pumpAndSettle();
        expect(find.byType(BreathingDots), findsOneWidget);
        expect(
          tester.widget<BreathingDots>(find.byType(BreathingDots)).alignEnd,
          isTrue,
        );
        expect(
          tester
              .widget<KaraokeLineView>(find.byType(KaraokeLineView).at(0))
              .isActive,
          isFalse,
        );

        // At t = 12500ms: BreathingDots gone, Line 1 active!
        app.playback.positionNotifier.value = const Duration(
          milliseconds: 12500,
        );
        await tester.pumpAndSettle();
        expect(find.byType(BreathingDots), findsNothing);
        expect(
          tester
              .widget<KaraokeLineView>(find.byType(KaraokeLineView).at(1))
              .isActive,
          isTrue,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'overlapping [startTimeMs, endTimeMs] ranges activate multiple lines simultaneously',
      (tester) async {
        const overlapLyrics = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'en',
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 6000,
              words: 'First voice holds',
              alignment: LyricAlignment.start,
              wordTimings: [
                LyricWord(
                  startTimeMs: 0,
                  endTimeMs: 6000,
                  text: 'First voice holds',
                ),
              ],
            ),
            LyricLine(
              startTimeMs: 3000,
              endTimeMs: 8000,
              words: 'Second voice enters',
              alignment: LyricAlignment.end,
              wordTimings: [
                LyricWord(
                  startTimeMs: 3000,
                  endTimeMs: 8000,
                  text: 'Second voice enters',
                ),
              ],
            ),
          ],
        );

        final app = await mountRichLyrics(tester, lyrics: overlapLyrics);
        app.playback.positionNotifier.value = const Duration(
          milliseconds: 4000,
        );
        await tester.pumpAndSettle();
        final views = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(views[0].isActive, isTrue);
        expect(views[1].isActive, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'dual Translation / Pronunciation LiquidGlass popover toggles both tracks independently',
      (tester) async {
        const bilingualRubyLyrics = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'ja',
          provider: LyricsProvider.amllTtml,
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 5000,
              words: '夜空の光',
              pronunciation: 'yozora no hikari',
              translation: '夜空之光',
              wordTimings: [
                LyricWord(
                  startTimeMs: 0,
                  endTimeMs: 2500,
                  text: '夜空',
                  pronunciation: 'yozora',
                ),
                LyricWord(
                  startTimeMs: 2500,
                  endTimeMs: 3200,
                  text: 'の',
                  pronunciation: 'no',
                ),
                LyricWord(
                  startTimeMs: 3200,
                  endTimeMs: 5000,
                  text: '光',
                  pronunciation: 'hikari',
                ),
              ],
            ),
          ],
        );

        final app = await mountRichLyrics(
          tester,
          lyrics: bilingualRubyLyrics,
          includeButton: true,
        );
        expect(app.translation.pronunciationAvailable, isTrue);
        expect(app.translation.showTranslation, isFalse);
        expect(app.translation.showPronunciation, isFalse);

        // Tap button -> opens popover with both `译文` and `发音` rows!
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
        expect(find.text('译文'), findsOneWidget);
        expect(find.text('发音'), findsOneWidget);

        // Toggle Pronunciation ON
        await tester.tap(
          find.byKey(const ValueKey('lyrics-aux-pronunciation-row')),
        );
        await tester.pumpAndSettle();
        expect(app.translation.showPronunciation, isTrue);
        expect(app.translation.showTranslation, isFalse);

        // Toggle Translation ON
        await tester.tap(
          find.byKey(const ValueKey('lyrics-aux-translation-row')),
        );
        await tester.pumpAndSettle();
        expect(app.translation.showTranslation, isTrue);
        expect(find.text('夜空之光'), findsOneWidget);

        // Dismiss popover by tapping outside
        await tester.tapAt(const Offset(200, 100));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('lyrics-aux-translation-row')),
          findsNothing,
        );

        // Button remains highlighted while either track is active!
        final btn = tester.widget<IconButton>(
          find.descendant(
            of: find.byType(LyricsTranslationButton),
            matching: find.byType(IconButton),
          ),
        );
        expect(btn.isSelected, isTrue);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'karaokeEnabled: false falls back cleanly to LyricLineView while preserving pronunciation',
      (tester) async {
        const syllable = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'ja',
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 5000,
              words: '青い光',
              pronunciation: 'aoi hikari',
              translation: '蔚蓝微光',
              wordTimings: [
                LyricWord(startTimeMs: 0, endTimeMs: 2500, text: '青い'),
                LyricWord(startTimeMs: 2500, endTimeMs: 5000, text: '光'),
              ],
            ),
          ],
        );

        final app = await mountRichLyrics(
          tester,
          lyrics: syllable,
          karaokeEnabled: false,
        );
        expect(find.byType(KaraokeLineView), findsNothing);
        expect(find.byType(LyricLineView), findsOneWidget);

        app.translation.togglePronunciation();
        await tester.pumpAndSettle();
        expect(find.text('aoi hikari'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'background vocal collapse above active line reflows without scroll jumps',
      (tester) async {
        const bgLyrics = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'en',
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 4000,
              words: 'Opening line with background chorus',
              wordTimings: [
                LyricWord(
                  startTimeMs: 0,
                  endTimeMs: 4000,
                  text: 'Opening line with background chorus',
                ),
              ],
              backgroundText: '(echoing softly in the distance)',
              backgroundWords: [
                LyricWord(
                  startTimeMs: 1500,
                  endTimeMs: 3900,
                  text: '(echoing softly in the distance)',
                ),
              ],
            ),
            LyricLine(
              startTimeMs: 4500,
              endTimeMs: 9000,
              words: 'Second line stays anchored cleanly',
              wordTimings: [
                LyricWord(
                  startTimeMs: 4500,
                  endTimeMs: 9000,
                  text: 'Second line stays anchored cleanly',
                ),
              ],
            ),
            LyricLine(
              startTimeMs: 9500,
              endTimeMs: 14000,
              words: 'Third line below',
              wordTimings: [
                LyricWord(
                  startTimeMs: 9500,
                  endTimeMs: 14000,
                  text: 'Third line below',
                ),
              ],
            ),
          ],
        );

        final app = await mountRichLyrics(tester, lyrics: bgLyrics);
        // Move to Line 1 so Line 0's bg vocal collapses while Line 1 settles at focus anchor.
        app.playback.positionNotifier.value = const Duration(
          milliseconds: 5000,
        );
        await tester.pumpAndSettle();
        final settledY = tester
            .getTopLeft(find.byType(KaraokeLineView).at(1))
            .dy;
        // Focus position is 16% of 800px = 128 - 2 = 126dp.
        expect(settledY, closeTo(800 * 0.16 - 2, 2.0));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'powerSaving disables additive BlendMode.plus compositing cleanly',
      (tester) async {
        const simple = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'en',
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 4000,
              words: 'Glow word shine',
              wordTimings: [
                LyricWord(startTimeMs: 0, endTimeMs: 1500, text: 'Glow'),
                LyricWord(
                  startTimeMs: 1500,
                  endTimeMs: 1600,
                  text: ' ',
                  isWhitespace: true,
                ),
                LyricWord(startTimeMs: 1600, endTimeMs: 3600, text: 'shine'),
              ],
            ),
          ],
        );

        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final playback = PlaybackProvider(
          FakeAudioPlayerService(),
          storage.playback,
          audioLoader: FakeTrackAudioSource(),
        );
        final spotify = SpotifyProvider(
          FakeSpotifyApiService(storage.auth, lyricsById: {'ps-1': simple}),
          storage.library,
        );
        addTearDown(playback.dispose);
        addTearDown(spotify.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: playback),
              ChangeNotifierProvider.value(value: spotify),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              theme: ThemeData.dark().copyWith(
                extensions: [
                  FlutifyTokens.fallback.copyWith(powerSaving: true),
                ],
              ),
              home: const Scaffold(
                body: LyricsView(
                  track: SpotifyTrack(
                    id: 'ps-1',
                    uri: 'spotify:track:ps-1',
                    name: 'Power Saving',
                  ),
                  appleMusicStyle: true,
                  richLyricsOverride: true,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<LyricsEdgeMask>(find.byType(LyricsEdgeMask)).additive,
          isFalse,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'live luminance & powerSaving flips update compositing bits without crashing',
      (tester) async {
        const simple = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'en',
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 4000,
              words: 'Dynamic backdrop compositing',
              wordTimings: [
                LyricWord(startTimeMs: 0, endTimeMs: 1200, text: 'Dynamic'),
                LyricWord(
                  startTimeMs: 1200,
                  endTimeMs: 1300,
                  text: ' ',
                  isWhitespace: true,
                ),
                LyricWord(startTimeMs: 1300, endTimeMs: 2600, text: 'backdrop'),
                LyricWord(
                  startTimeMs: 2600,
                  endTimeMs: 2700,
                  text: ' ',
                  isWhitespace: true,
                ),
                LyricWord(
                  startTimeMs: 2700,
                  endTimeMs: 4000,
                  text: 'compositing',
                ),
              ],
            ),
          ],
        );

        final prevLuminance = LiquidArtworkBackground.luminance.value;
        addTearDown(
          () => LiquidArtworkBackground.luminance.value = prevLuminance,
        );
        LiquidArtworkBackground.luminance.value = 0.2;

        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final playback = PlaybackProvider(
          FakeAudioPlayerService(),
          storage.playback,
          audioLoader: FakeTrackAudioSource(),
        );
        final spotify = SpotifyProvider(
          FakeSpotifyApiService(storage.auth, lyricsById: {'dyn-1': simple}),
          storage.library,
        );
        final powerSaving = ValueNotifier<bool>(false);
        addTearDown(playback.dispose);
        addTearDown(spotify.dispose);
        addTearDown(powerSaving.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: playback),
              ChangeNotifierProvider.value(value: spotify),
            ],
            child: ValueListenableBuilder<bool>(
              valueListenable: powerSaving,
              builder: (_, ps, _) => MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                theme: ThemeData.dark().copyWith(
                  extensions: [
                    FlutifyTokens.fallback.copyWith(powerSaving: ps),
                  ],
                ),
                home: const Scaffold(
                  body: LyricsView(
                    track: SpotifyTrack(
                      id: 'dyn-1',
                      uri: 'spotify:track:dyn-1',
                      name: 'Dynamic Compositing',
                    ),
                    appleMusicStyle: true,
                    richLyricsOverride: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          tester.widget<LyricsEdgeMask>(find.byType(LyricsEdgeMask)).additive,
          isTrue,
        );

        // Flip luminance dark -> bright -> dark on live mounted LyricsView.
        LiquidArtworkBackground.luminance.value = 0.8;
        await tester.pumpAndSettle();
        expect(
          tester.widget<LyricsEdgeMask>(find.byType(LyricsEdgeMask)).additive,
          isFalse,
        );
        LiquidArtworkBackground.luminance.value = 0.2;
        await tester.pumpAndSettle();
        expect(
          tester.widget<LyricsEdgeMask>(find.byType(LyricsEdgeMask)).additive,
          isTrue,
        );

        // Flip powerSaving false -> true -> false on live mounted LyricsView.
        powerSaving.value = true;
        await tester.pumpAndSettle();
        expect(
          tester.widget<LyricsEdgeMask>(find.byType(LyricsEdgeMask)).additive,
          isFalse,
        );
        powerSaving.value = false;
        await tester.pumpAndSettle();
        expect(
          tester.widget<LyricsEdgeMask>(find.byType(LyricsEdgeMask)).additive,
          isTrue,
        );

        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('LyricsTranslationController pronunciation & backward compatibility', () {
    test(
      'detects word-level and line-level pronunciation and supports autoPronunciation',
      () {
        final controller = LyricsTranslationController();
        addTearDown(controller.dispose);
        const query = LyricsQuery(
          trackId: 'jp-1',
          title: 'Yozora',
          artist: 'Aoi',
        );
        const withWordPron = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'ja',
          lines: [
            LyricLine(
              startTimeMs: 0,
              endTimeMs: 3000,
              words: '夜空',
              wordTimings: [
                LyricWord(
                  startTimeMs: 0,
                  endTimeMs: 3000,
                  text: '夜空',
                  pronunciation: 'yozora',
                ),
              ],
            ),
          ],
        );
        controller.autoPronunciation = true;
        controller.configure(
          withWordPron,
          AppPreferences.defaults,
          'zh-CN',
          query: query,
        );
        expect(controller.pronunciationAvailable, isTrue);
        expect(controller.showPronunciation, isTrue);
        controller.togglePronunciation();
        expect(controller.showPronunciation, isFalse);

        // Switching to a new song without pronunciation resets cleanly.
        controller.configure(
          const SpotifyLyrics(
            language: 'en',
            lines: [LyricLine(startTimeMs: 0, words: 'Hello')],
          ),
          AppPreferences.defaults,
          'zh-CN',
          query: const LyricsQuery(
            trackId: 'en-1',
            title: 'Hello',
            artist: 'A',
          ),
        );
        expect(controller.pronunciationAvailable, isFalse);
        expect(controller.showPronunciation, isFalse);
      },
    );
  });

  test('CJK 逐字与拉丁文同样超前扫光：行尾字在唱完时已全亮', () {
    const feather = 0.1;
    expect(
      karaokeOverhangFraction(
        charCount: 1,
        isLastInRun: true,
        feather: feather,
      ),
      feather,
    );
    expect(
      karaokeOverhangFraction(
        charCount: 1,
        isLastInRun: false,
        feather: feather,
      ),
      feather * 0.5,
    );
    expect(
      karaokeOverhangFraction(
        charCount: 6,
        isLastInRun: false,
        feather: feather,
      ),
      feather * 0.25,
    );
  });
}
