import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/theme/flutify_tokens.dart';
import 'package:flutify_app/ui/screens/player/android_player_scene.dart';
import 'package:flutify_app/ui/screens/player/lyrics/breathing_dots.dart';
import 'package:flutify_app/ui/screens/player/lyrics/karaoke_line_view.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_view_parts.dart';
import 'package:flutify_app/ui/screens/player/lyrics_sheet.dart';
import 'package:flutify_app/ui/screens/player/player_scene_view.dart';
import 'package:flutify_app/ui/widgets/liquid_artwork_background.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_spotify_api_service.dart';
import '../fakes/fake_track_audio_source.dart';

SpotifyLyrics _syllableLyrics(
  List<({int start, int end, String text})> specs, {
  String language = 'en',
}) {
  return SpotifyLyrics(
    syncType: 'SYLLABLE_SYNCED',
    language: language,
    lines: [
      for (final s in specs)
        LyricLine(
          startTimeMs: s.start,
          endTimeMs: s.end,
          words: s.text,
          wordTimings: [
            LyricWord(startTimeMs: s.start, endTimeMs: s.end, text: s.text),
          ],
        ),
    ],
  );
}

Future<int> _maxAlphaInRect(
  WidgetTester tester,
  GlobalKey boundaryKey,
  Rect rect,
) async {
  final boundary =
      boundaryKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await tester.runAsync(() => boundary.toImage(pixelRatio: 1.0));
  expect(image, isNotNull);
  final data = await tester.runAsync(
    () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
  );
  image!.dispose();
  expect(data, isNotNull);
  final bytes = data!.buffer.asUint8List();
  final width = image.width;
  final height = image.height;
  final left = rect.left.floor().clamp(0, width);
  final right = rect.right.ceil().clamp(0, width);
  final top = rect.top.floor().clamp(0, height);
  final bottom = rect.bottom.ceil().clamp(0, height);
  var maxAlpha = 0;
  for (var y = top; y < bottom; y++) {
    for (var x = left; x < right; x++) {
      final a = bytes[(y * width + x) * 4 + 3];
      if (a > maxAlpha) maxAlpha = a;
    }
  }
  return maxAlpha;
}

void main() {
  group('Issue 1: Top header masking & clipping', () {
    for (final mode in ['additive', 'shaderMaskFallback', 'powerSaving']) {
      testWidgets(
        'LyricsView masks all pixels inside [0, topInset] to alpha == 0 ($mode)',
        (tester) async {
          final prevLum = LiquidArtworkBackground.luminance.value;
          addTearDown(() => LiquidArtworkBackground.luminance.value = prevLum);
          // Bright luminance forces ShaderMaskLayer fallback even with karaoke.
          LiquidArtworkBackground.luminance.value = mode == 'shaderMaskFallback'
              ? 0.85
              : 0.15;

          const track = SpotifyTrack(
            id: 'mask-track',
            uri: 'spotify:track:mask-track',
            name: 'Mask Track',
            durationMs: 120000,
          );
          final lyrics = mode == 'shaderMaskFallback'
              ? SpotifyLyrics(
                  syncType: 'LINE_SYNCED',
                  language: 'en',
                  lines: List.generate(
                    16,
                    (i) => LyricLine(
                      startTimeMs: i * 3000,
                      words: 'Scrolled line number $i across the viewport',
                    ),
                  ),
                )
              : _syllableLyrics(
                  List.generate(
                    16,
                    (i) => (
                      start: i * 3000,
                      end: (i + 1) * 3000,
                      text: 'Scrolled syllable line number $i',
                    ),
                  ),
                );

          SharedPreferences.setMockInitialValues({});
          final storage = await StorageService.init();
          final audio = FakeAudioPlayerService();
          final playback = PlaybackProvider(
            audio,
            storage.playback,
            audioLoader: FakeTrackAudioSource(),
          );
          final spotify = SpotifyProvider(
            FakeSpotifyApiService(storage.auth, lyricsById: {track.id: lyrics}),
            storage.library,
          );
          final prefs = PreferencesProvider(storage.preferences);
          prefs.update(prefs.prefs.copyWith(richLyricsEnabled: true));
          addTearDown(playback.dispose);
          addTearDown(spotify.dispose);
          addTearDown(prefs.dispose);

          final boundaryKey = GlobalKey();
          const double topInset = 140.0;

          await tester.pumpWidget(
            MultiProvider(
              providers: [
                ChangeNotifierProvider.value(value: playback),
                ChangeNotifierProvider.value(value: spotify),
                ChangeNotifierProvider.value(value: prefs),
              ],
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                theme: ThemeData.dark().copyWith(
                  extensions: [
                    FlutifyTokens.fallback.copyWith(
                      powerSaving: mode == 'powerSaving',
                    ),
                  ],
                ),
                home: ColoredBox(
                  color: Colors.transparent,
                  child: Center(
                    child: RepaintBoundary(
                      key: boundaryKey,
                      child: const SizedBox(
                        width: 390,
                        height: 760,
                        child: LyricsView(
                          track: track,
                          appleMusicStyle: true,
                          topInset: topInset,
                          bottomInset: 150,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Scroll deep into the song so lines 0..5 sit directly inside [0, 140].
          playback.positionNotifier.value = const Duration(seconds: 21);
          await tester.pumpAndSettle();

          expect(
            tester.widget<LyricsEdgeMask>(find.byType(LyricsEdgeMask)).topClip,
            topInset,
          );

          final headerAlpha = await _maxAlphaInRect(
            tester,
            boundaryKey,
            const Rect.fromLTRB(0, 0, 390, topInset),
          );
          expect(
            headerAlpha,
            0,
            reason: 'No lyric pixel may bleed into [0, topInset] in $mode mode',
          );

          final bodyAlpha = await _maxAlphaInRect(
            tester,
            boundaryKey,
            const Rect.fromLTRB(0, topInset + 40, 390, 560),
          );
          expect(
            bodyAlpha,
            greaterThan(120),
            reason: 'Visible lyrics below topInset must still render brightly',
          );

          await tester.pumpWidget(const SizedBox.shrink());
        },
      );
    }

    testWidgets(
      'PlayerSceneView clips scrolled lyrics strictly below topBar even on ShaderMaskLayer fallback',
      (tester) async {
        final prevLum = LiquidArtworkBackground.luminance.value;
        addTearDown(() => LiquidArtworkBackground.luminance.value = prevLum);
        LiquidArtworkBackground.luminance.value = 0.15;

        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const track = SpotifyTrack(
          id: 'scene-mask',
          uri: 'spotify:track:scene-mask',
          name: 'Scene Mask',
          durationMs: 120000,
        );
        // Line-synced uses LyricLineView (ImageFiltered -> needsCompositing),
        // exercising the exact SingleChildScrollView(Clip.none) + ShaderMaskLayer
        // fallback path that previously bled scrolled-off lines over topBar.
        final lyrics = SpotifyLyrics(
          syncType: 'LINE_SYNCED',
          language: 'en',
          lines: List.generate(
            20,
            (i) => LyricLine(
              startTimeMs: i * 2500,
              words: 'Line $i should never bleed over the top bar',
            ),
          ),
        );

        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final audio = FakeAudioPlayerService();
        final playback = PlaybackProvider(
          audio,
          storage.playback,
          audioLoader: FakeTrackAudioSource(),
        );
        final spotify = SpotifyProvider(
          FakeSpotifyApiService(storage.auth, lyricsById: {track.id: lyrics}),
          storage.library,
        );
        final prefs = PreferencesProvider(storage.preferences);
        addTearDown(playback.dispose);
        addTearDown(spotify.dispose);
        addTearDown(prefs.dispose);

        final sceneKey = GlobalKey();
        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: playback),
              ChangeNotifierProvider.value(value: spotify),
              ChangeNotifierProvider.value(value: prefs),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: ThemeData.dark().copyWith(
                extensions: [FlutifyTokens.fallback],
              ),
              home: RepaintBoundary(
                key: sceneKey,
                child: AndroidPlayerScene(
                  lyricsMode: true,
                  queueMode: false,
                  background: const SizedBox.expand(),
                  lyricsBackground: const SizedBox.expand(),
                  topBar: const SizedBox(height: 60),
                  title: const SizedBox(height: 44),
                  controls: const SizedBox(height: 80),
                  footer: const SizedBox(height: 48),
                  artworkBuilder: (_, size, _) =>
                      SizedBox.square(dimension: size),
                  lyrics: const LyricsView(
                    track: track,
                    appleMusicStyle: true,
                    bottomInset: 24,
                  ),
                  translation: const SizedBox.shrink(),
                  queue: const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Advance deep into the song so 8+ lines have scrolled above the top.
        playback.positionNotifier.value = const Duration(seconds: 25);
        await tester.pumpAndSettle();

        final topBarAlpha = await _maxAlphaInRect(
          tester,
          sceneKey,
          const Rect.fromLTRB(0, 0, 390, 64),
        );
        expect(
          topBarAlpha,
          0,
          reason:
              'Scrolled-off lyrics must never paint over PlayerSceneSlot.top',
        );

        await tester.pumpWidget(const SizedBox.shrink());
        debugDefaultTargetPlatformOverride = null;
      },
    );

    testWidgets(
      'LyricsSheet keeps focused line strictly below header and passes topClip == 140',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const track = SpotifyTrack(
          id: 'sheet-mask',
          uri: 'spotify:track:sheet-mask',
          name: 'Sheet Mask Song',
          durationMs: 120000,
        );
        final lyrics = _syllableLyrics(
          List.generate(
            12,
            (i) => (
              start: i * 3000,
              end: (i + 1) * 3000,
              text: 'LyricsSheet vocal line $i',
            ),
          ),
        );

        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final audio = FakeAudioPlayerService();
        final playback = PlaybackProvider(
          audio,
          storage.playback,
          audioLoader: FakeTrackAudioSource(),
        );
        final spotify = SpotifyProvider(
          FakeSpotifyApiService(storage.auth, lyricsById: {track.id: lyrics}),
          storage.library,
        );
        final library = LibraryProvider(storage.library);
        final prefs = PreferencesProvider(storage.preferences);
        prefs.update(prefs.prefs.copyWith(richLyricsEnabled: true));
        addTearDown(playback.dispose);
        addTearDown(spotify.dispose);
        addTearDown(library.dispose);
        addTearDown(prefs.dispose);

        await playback.playTrack(track);
        audio.stateController.add(PlayerState(false, ProcessingState.ready));

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: playback),
              ChangeNotifierProvider.value(value: spotify),
              ChangeNotifierProvider.value(value: library),
              ChangeNotifierProvider.value(value: prefs),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: ThemeData.dark().copyWith(
                extensions: [FlutifyTokens.fallback],
              ),
              home: const Scaffold(body: LyricsSheet()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        playback.positionNotifier.value = const Duration(seconds: 15);
        await tester.pumpAndSettle();

        final edgeMask = tester.widget<LyricsEdgeMask>(
          find.byType(LyricsEdgeMask),
        );
        expect(edgeMask.topClip, 140.0);

        final lyricsRect = tester.getRect(find.byType(LyricsView));
        final activeRow = find.byType(KaraokeLineView).at(5);
        final activeRect = tester.getRect(activeRow);
        expect(
          activeRect.top,
          greaterThan(lyricsRect.top + 140.0 + 40.0),
          reason:
              'Focused line in LyricsSheet must sit cleanly below topInset + 7% fade',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'PlayerSceneView mounts LyricsView cleanly with ClipRect guard',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        const track = SpotifyTrack(
          id: 'psv-clip',
          uri: 'spotify:track:psv-clip',
          name: 'PSV Clip Track',
          durationMs: 90000,
        );
        final lyrics = _syllableLyrics([
          (start: 0, end: 3000, text: 'First line'),
          (start: 3000, end: 6000, text: 'Second line'),
        ]);

        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final playback = PlaybackProvider(
          FakeAudioPlayerService(),
          storage.playback,
          audioLoader: FakeTrackAudioSource(),
        );
        final spotify = SpotifyProvider(
          FakeSpotifyApiService(storage.auth, lyricsById: {track.id: lyrics}),
          storage.library,
        );
        final library = LibraryProvider(storage.library);
        final prefs = PreferencesProvider(storage.preferences);
        prefs.update(prefs.prefs.copyWith(richLyricsEnabled: true));
        addTearDown(playback.dispose);
        addTearDown(spotify.dispose);
        addTearDown(library.dispose);
        addTearDown(prefs.dispose);

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: playback),
              ChangeNotifierProvider.value(value: spotify),
              ChangeNotifierProvider.value(value: library),
              ChangeNotifierProvider.value(value: prefs),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: ThemeData.dark().copyWith(
                extensions: [FlutifyTokens.fallback],
              ),
              home: const Scaffold(
                body: PlayerSceneView(
                  track: track,
                  playbackContext: PlaybackContext.none,
                  remote: false,
                  initialView: PlayerView.lyrics,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.ancestor(
            of: find.byType(LyricsView),
            matching: find.byType(ClipRect),
          ),
          findsWidgets,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });

  group('Issues 2 & 3: AM 7.0 deadline scheduling, overlap focus & graceful hold', () {
    Future<(FakeAudioPlayerService, PlaybackProvider)> pumpKaraokeLyrics(
      WidgetTester tester,
      SpotifyLyrics lyrics, {
      String id = 'timing-track',
    }) async {
      tester.view.physicalSize = const Size(390, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final track = SpotifyTrack(
        id: id,
        uri: 'spotify:track:$id',
        name: 'Timing Track',
        durationMs: 120000,
      );
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final audio = FakeAudioPlayerService();
      final playback = PlaybackProvider(
        audio,
        storage.playback,
        audioLoader: FakeTrackAudioSource(),
      );
      final spotify = SpotifyProvider(
        FakeSpotifyApiService(storage.auth, lyricsById: {id: lyrics}),
        storage.library,
      );
      final prefs = PreferencesProvider(storage.preferences);
      prefs.update(prefs.prefs.copyWith(richLyricsEnabled: true));
      addTearDown(playback.dispose);
      addTearDown(spotify.dispose);
      addTearDown(prefs.dispose);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: playback),
            ChangeNotifierProvider.value(value: spotify),
            ChangeNotifierProvider.value(value: prefs),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            theme: ThemeData.dark().copyWith(
              extensions: [FlutifyTokens.fallback],
            ),
            home: Scaffold(
              body: LyricsView(track: track, appleMusicStyle: true),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return (audio, playback);
    }

    testWidgets(
      'deadline timer triggers line scroll on time between positionNotifier ticks before line 2 word highlight',
      (tester) async {
        // Back-to-back syllable lines: line 2 starts at 1600ms -> dynamic lead
        // = 480ms -> trigger at 1120ms, leading line 2 word highlight (1500ms)
        // by 380ms even when positionNotifier never ticks after 0ms.
        final lyrics = _syllableLyrics([
          (start: 0, end: 1600, text: 'First lyric line singing now'),
          (
            start: 1600,
            end: 3600,
            text: 'Second lyric line enters right on cue',
          ),
          (start: 3600, end: 5600, text: 'Third lyric line follows after'),
        ]);
        final (audio, playback) = await pumpKaraokeLyrics(
          tester,
          lyrics,
          id: 'deadline-1',
        );

        final scrollable = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(LyricsView),
            matching: find.byType(Scrollable),
          ),
        );
        final initialPixels = scrollable.position.pixels;

        // Start playback at t = 0ms; do NOT emit any further positionNotifier ticks.
        playback.positionNotifier.value = Duration.zero;
        audio.stateController.add(PlayerState(true, ProcessingState.ready));
        await tester.pump();

        // Advance to t = 1000ms (< 1120ms trigger): line 1 still inactive.
        await tester.pump(const Duration(milliseconds: 1000));
        var rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isTrue);
        expect(rows[1].isActive, isFalse);
        expect(scrollable.position.pixels, closeTo(initialPixels, 0.5));

        // Advance to t = 1200ms (> 1120ms scroll trigger, BEFORE 1500ms word sweep).
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pump(); // allow post-frame _scrollToActive
        expect(playback.positionNotifier.value, Duration.zero);

        rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(
          rows[1].isActive,
          isTrue,
          reason:
              'Deadline timer must activate line 2 at 1120ms without waiting on positionNotifier',
        );
        expect(
          rows[0].isActive,
          isFalse,
          reason:
              'Back-to-back line 1 hands focus to line 2 at its 1120ms lookahead '
              'and catches up its last syllables while scrolling away',
        );
        expect(
          scrollable.position.pixels,
          greaterThan(initialPixels + 10),
          reason:
              'Scroll must already advance to line 2 before its -100ms word highlight at 1500ms',
        );

        // Past line 1 endTimeMs (1600ms -> t = 1700ms): still handed off.
        await tester.pump(const Duration(milliseconds: 500));
        rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isFalse);
        expect(rows[1].isActive, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'back-to-back line finishes its highlight while scrolling away, not after',
      (tester) async {
        // Fast singing: line 1's only word runs to 1600ms where line 2 starts,
        // so line 2 takes focus at its 1120ms lookahead with 480ms of line 1
        // still unsung. Line 1 must be fully lit within the 250ms exit
        // catch-up instead of sweeping in real time above the focus slot.
        final lyrics = SpotifyLyrics(
          syncType: 'SYLLABLE_SYNCED',
          language: 'en',
          lines: [
            for (final (start, end) in [(0, 1600), (1600, 3200), (3200, 4800)])
              LyricLine(
                startTimeMs: start,
                endTimeMs: end,
                words: 'AAAAAA',
                wordTimings: [
                  LyricWord(startTimeMs: start, endTimeMs: end, text: 'AAAAAA'),
                ],
              ),
          ],
        );
        tester.view.physicalSize = const Size(390, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const track = SpotifyTrack(
          id: 'handoff-track',
          uri: 'spotify:track:handoff-track',
          name: 'Handoff Track',
          durationMs: 120000,
        );
        SharedPreferences.setMockInitialValues({});
        final storage = await StorageService.init();
        final audio = FakeAudioPlayerService();
        final playback = PlaybackProvider(
          audio,
          storage.playback,
          audioLoader: FakeTrackAudioSource(),
        );
        final spotify = SpotifyProvider(
          FakeSpotifyApiService(storage.auth, lyricsById: {track.id: lyrics}),
          storage.library,
        );
        final prefs = PreferencesProvider(storage.preferences);
        prefs.update(prefs.prefs.copyWith(richLyricsEnabled: true));
        addTearDown(playback.dispose);
        addTearDown(spotify.dispose);
        addTearDown(prefs.dispose);
        final boundaryKey = GlobalKey();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: playback),
              ChangeNotifierProvider.value(value: spotify),
              ChangeNotifierProvider.value(value: prefs),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              theme: ThemeData.dark().copyWith(
                extensions: [FlutifyTokens.fallback],
              ),
              home: Center(
                child: RepaintBoundary(
                  key: boundaryKey,
                  child: const SizedBox(
                    width: 390,
                    height: 800,
                    child: LyricsView(track: track, appleMusicStyle: true),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        playback.positionNotifier.value = Duration.zero;
        audio.stateController.add(PlayerState(true, ProcessingState.ready));
        await tester.pump();
        // 1120ms handoff + 260ms (past the 250ms catch-up), in frames.
        for (var t = 0; t < 1380; t += 20) {
          await tester.pump(const Duration(milliseconds: 20));
        }

        final rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isFalse);
        expect(rows[1].isActive, isTrue);

        // Compare the left and right ends of line 1's glyphs: any top-edge
        // fade scales both equally, an unfinished sweep leaves the right dim.
        final row = tester.getRect(find.byType(KaraokeLineView).at(0));
        final origin = tester.getTopLeft(find.byKey(boundaryKey));
        final band = row.shift(-origin);
        final boundary =
            boundaryKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = await tester.runAsync(
          () => boundary.toImage(pixelRatio: 1.0),
        );
        final data = await tester.runAsync(
          () => image!.toByteData(format: ui.ImageByteFormat.rawRgba),
        );
        final width = image!.width;
        image.dispose();
        final bytes = data!.buffer.asUint8List();
        int columnAlpha(int x) {
          var a = 0;
          for (var y = band.top.floor(); y < band.bottom.ceil(); y++) {
            a = math.max(a, bytes[(y * width + x) * 4 + 3]);
          }
          return a;
        }

        final columns = [
          for (var x = band.left.floor(); x < band.right.ceil(); x++)
            if (columnAlpha(x) > 20) x,
        ];
        expect(columns, isNotEmpty);
        final left = columnAlpha(columns.first + 2);
        final right = columnAlpha(columns.last - 2);
        expect(
          right,
          greaterThan(left * 0.9),
          reason:
              'Line 1 must be fully lit (left $left vs right $right) once it '
              'has handed focus to line 2',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'overlapping lines (line1.end > line2.start) immediately scroll focus to line2 on lookahead',
      (tester) async {
        // Line 1: 0..5000ms, Line 2: 3000..7000ms (2s overlap!).
        // Line 2 lead = 480ms -> triggers at 2520ms while Line 1 still has 2.48s left.
        final lyrics = _syllableLyrics([
          (start: 0, end: 5000, text: 'Long overlapping first vocal line'),
          (
            start: 3000,
            end: 7000,
            text: 'Second overlapping vocal line enters',
          ),
          (start: 7000, end: 10000, text: 'Third vocal line'),
        ]);
        final (_, playback) = await pumpKaraokeLyrics(
          tester,
          lyrics,
          id: 'overlap-1',
        );

        final line0Finder = find.byType(KaraokeLineView).at(0);
        final line1Finder = find.byType(KaraokeLineView).at(1);
        final focusAnchorY = tester.getTopLeft(line0Finder).dy;

        // At t = 2600ms (inside line 2's 2520ms lookahead, long before line 1's 5000ms end):
        playback.positionNotifier.value = const Duration(milliseconds: 2600);
        await tester.pumpAndSettle();

        final rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isTrue);
        expect(rows[1].isActive, isTrue);
        expect(
          tester.getTopLeft(line1Finder).dy,
          closeTo(focusAnchorY, 3.0),
          reason:
              'Overlapping line 2 must immediately scroll into the focus slot instead of waiting for line 1 to finish at 5000ms',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'short inter-line breath (< 7000ms) holds line 1 gracefully lit until line 2 lookahead handoff',
      (tester) async {
        // Line 1: 1000..2200ms, Line 2: 4500..6000ms -> 2300ms breath (< 7000ms).
        // Dynamic syllable lead for gap >= 750ms is 750ms -> Line 2 trigger = 3750ms.
        final lyrics = _syllableLyrics([
          (start: 1000, end: 2200, text: 'Short breath first line'),
          (start: 4500, end: 6000, text: 'Next line after brief pause'),
        ]);
        final (_, playback) = await pumpKaraokeLyrics(
          tester,
          lyrics,
          id: 'short-gap-1',
        );

        // Singing line 1 (1500ms).
        playback.positionNotifier.value = const Duration(milliseconds: 1500);
        await tester.pumpAndSettle();
        var rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isTrue);
        expect(rows[1].isActive, isFalse);

        // Middle of the 2300ms silent breath (3000ms: past 2200ms end, before 3750ms trigger).
        playback.positionNotifier.value = const Duration(milliseconds: 3000);
        await tester.pumpAndSettle();
        rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(
          rows[0].isActive,
          isTrue,
          reason:
              'AM 7.0 (< 7000ms breath) holds line 1 gracefully lit until line 2 arrives',
        );
        expect(rows[1].isActive, isFalse);
        expect(find.byType(BreathingDots), findsNothing);

        // Enter line 2 lookahead (3800ms >= 3750ms): line 1 deactivates & line 2 scrolls in.
        playback.positionNotifier.value = const Duration(milliseconds: 3800);
        await tester.pumpAndSettle();
        rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isFalse);
        expect(rows[1].isActive, isTrue);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'disposing LyricsView while deadline timer is pending leaves zero pending timers',
      (tester) async {
        final lyrics = _syllableLyrics([
          (start: 0, end: 4000, text: 'First line'),
          (start: 4000, end: 8000, text: 'Second line'),
        ]);
        final (audio, playback) = await pumpKaraokeLyrics(
          tester,
          lyrics,
          id: 'dispose-timer',
        );
        playback.positionNotifier.value = Duration.zero;
        audio.stateController.add(PlayerState(true, ProcessingState.ready));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 200));

        // Disposing mid-countdown must cancel _deadlineTimer cleanly.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'KaraokeLineView absorbs negative audio drift smoothly without staying permanently fast',
      (tester) async {
        const line = LyricLine(
          startTimeMs: 0,
          endTimeMs: 4000,
          words: 'Smooth pacing across audio jitter',
          wordTimings: [
            LyricWord(startTimeMs: 0, endTimeMs: 1000, text: 'Smooth'),
            LyricWord(
              startTimeMs: 1000,
              endTimeMs: 1050,
              text: ' ',
              isWhitespace: true,
            ),
            LyricWord(startTimeMs: 1050, endTimeMs: 2500, text: 'pacing'),
            LyricWord(
              startTimeMs: 2500,
              endTimeMs: 2550,
              text: ' ',
              isWhitespace: true,
            ),
            LyricWord(startTimeMs: 2550, endTimeMs: 4000, text: 'jitter'),
          ],
        );
        final position = ValueNotifier<Duration>(Duration.zero);
        addTearDown(position.dispose);

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData.dark().copyWith(
              extensions: [FlutifyTokens.fallback],
            ),
            home: Scaffold(
              body: SizedBox(
                width: 360,
                child: KaraokeLineView(
                  line: line,
                  position: position,
                  isPlaying: true,
                  isActive: true,
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        // Extrapolate 200ms forward, then report a lagging audio tick at 120ms
        // (-80ms drift). Repeated lagging ticks must converge cleanly without
        // errors or runaway +200ms lead.
        await tester.pump(const Duration(milliseconds: 200));
        position.value = const Duration(milliseconds: 120);
        await tester.pump(const Duration(milliseconds: 160));
        position.value = const Duration(milliseconds: 280);
        await tester.pump(const Duration(milliseconds: 160));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'tapping a lyric line resets stopwatch and reschedules deadline without overshooting',
      (tester) async {
        // Line 0: 0..800ms, Line 1: 800..2200ms (lead = 480ms -> trigger = 320ms).
        // If _seekToLine did not reset _anchorStopwatch after >320ms of real
        // elapsed time without a positionNotifier tick, tapping Line 0 would
        // overshoot straight into Line 1.
        final lyrics = _syllableLyrics([
          (start: 0, end: 800, text: 'Tap back to first line'),
          (start: 800, end: 2200, text: 'Second line after short lead'),
          (start: 2200, end: 4000, text: 'Third line'),
        ]);
        final (audio, playback) = await pumpKaraokeLyrics(
          tester,
          lyrics,
          id: 'tap-stopwatch-reset',
        );

        playback.positionNotifier.value = Duration.zero;
        audio.stateController.add(PlayerState(true, ProcessingState.ready));
        await tester.pump();

        // Advance both real wall-clock (>= 400ms > 320ms trigger) and fake
        // async clock (1000ms) with ZERO positionNotifier ticks so Line 1 is
        // active and _anchorStopwatch has accumulated > 400ms.
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 420)),
        );
        await tester.pump(const Duration(milliseconds: 1000));
        await tester.pump();

        var rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isFalse);
        expect(rows[1].isActive, isTrue);

        // Tap Line 0 via its GestureDetector / onTap callback (simulating user
        // tapping line 0 back to 0ms while positionNotifier is still 0ms).
        tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .first
            .onTap!();
        await tester.pump();

        rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(
          rows[0].isActive,
          isTrue,
          reason: 'Tapped line 0 must immediately reactivate at 0ms',
        );
        expect(
          rows[1].isActive,
          isFalse,
          reason:
              'Stopwatch must reset on tap so _extrapolatedRawMs does not overshoot into line 1',
        );

        // Rescheduled deadline timer must trigger Line 1 again at 320ms.
        await tester.pump(const Duration(milliseconds: 350));
        await tester.pump();
        rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(
          rows[1].isActive,
          isTrue,
          reason: '_seekToLine must reschedule the next deadline immediately',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets(
      'nested overlapping lines keep inner line lit and never scroll backward when inner line ends',
      (tester) async {
        // Sustained outer line 0 (0..10000ms) wraps inner line 1 (2000..4000ms)
        // followed by line 2 (5500..8000ms, 1500ms < 7000ms breath; trigger 4750ms).
        final lyrics = _syllableLyrics([
          (start: 0, end: 10000, text: 'Sustained outer vocal line zero'),
          (start: 2000, end: 4000, text: 'Inner overlapping vocal line one'),
          (start: 5500, end: 8000, text: 'Following vocal line two'),
        ]);
        final (_, playback) = await pumpKaraokeLyrics(
          tester,
          lyrics,
          id: 'nested-overlap-1',
        );

        final line0Finder = find.byType(KaraokeLineView).at(0);
        final line1Finder = find.byType(KaraokeLineView).at(1);
        final line2Finder = find.byType(KaraokeLineView).at(2);
        final focusAnchorY = tester.getTopLeft(line0Finder).dy;

        // At t = 2500ms: both line 0 & line 1 active, focus scrolled to line 1.
        playback.positionNotifier.value = const Duration(milliseconds: 2500);
        await tester.pumpAndSettle();
        var rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isTrue);
        expect(rows[1].isActive, isTrue);
        expect(rows[2].isActive, isFalse);
        expect(tester.getTopLeft(line1Finder).dy, closeTo(focusAnchorY, 3.0));

        // At t = 4200ms (after line 1 ended at 4000ms, before line 2 trigger at
        // 4750ms, while line 0 is still active until 10000ms):
        // Line 1 must stay held lit and focus must NOT jump backward to line 0.
        playback.positionNotifier.value = const Duration(milliseconds: 4200);
        await tester.pumpAndSettle();
        rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isTrue);
        expect(
          rows[1].isActive,
          isTrue,
          reason:
              'Inner line 1 must stay held across <7000ms breath even while outer line 0 continues',
        );
        expect(rows[2].isActive, isFalse);
        expect(
          tester.getTopLeft(line1Finder).dy,
          closeTo(focusAnchorY, 3.0),
          reason:
              'Scroll focus must stay monotonically on line 1 (never jump back to line 0)',
        );

        // At t = 4850ms (past line 2's 4750ms trigger): line 1 deactivates and
        // scroll advances monotonically 1 -> 2.
        playback.positionNotifier.value = const Duration(milliseconds: 4850);
        await tester.pumpAndSettle();
        rows = tester
            .widgetList<KaraokeLineView>(find.byType(KaraokeLineView))
            .toList();
        expect(rows[0].isActive, isTrue);
        expect(rows[1].isActive, isFalse);
        expect(rows[2].isActive, isTrue);
        expect(
          tester.getTopLeft(line2Finder).dy,
          closeTo(focusAnchorY, 3.0),
          reason: 'Focus must advance directly from line 1 to line 2',
        );

        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  });
}
