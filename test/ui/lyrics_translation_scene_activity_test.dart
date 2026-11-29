import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/lyrics/lyrics_translation.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/player/android_player_scene.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_translation_controls.dart';
import 'package:flutify_app/ui/screens/player/player_lyrics_motion.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lyrics = SpotifyLyrics(
  language: 'ja',
  lines: [
    LyricLine(
      startTimeMs: 0,
      words: '夢ならば',
      translation: '如果只是一场梦',
      pronunciation: 'yume naraba',
    ),
    LyricLine(
      startTimeMs: 4000,
      words: 'どれほどよかった',
      translation: '那该有多好',
      pronunciation: 'dorehodo yokatta',
    ),
  ],
);

/// The popover lives in the root overlay, outside the scene's pointer
/// tracking; the toggle variant sits in the card footer instead.
Future<({LyricsTranslationController translation, List<bool> visibility})>
_pumpScene(WidgetTester tester, {required bool footerToggle}) async {
  tester.view.physicalSize = const Size(390, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final storage = await StorageService.init();
  final preferences = PreferencesProvider(storage.preferences);
  preferences.update(
    preferences.prefs.copyWith(
      richLyricsEnabled: true,
      lyricsAutoTranslate: false,
      lyricsAutoPronunciation: false,
    ),
  );
  final translation = LyricsTranslationController()
    ..configure(_lyrics, preferences.prefs, 'zh');
  addTearDown(() {
    translation.dispose();
    preferences.dispose();
  });
  expect(translation.pronunciationAvailable, isTrue);
  expect(translation.canTranslate, isTrue);

  final visibility = <bool>[];
  await tester.pumpWidget(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: preferences),
        ChangeNotifierProvider.value(value: translation),
      ],
      child: MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 800),
            disableAnimations: true,
          ),
          child: Material(
            child: AndroidPlayerScene(
              lyricsMode: true,
              queueMode: false,
              onControlsVisibleChanged: visibility.add,
              background: const ColoredBox(color: Colors.indigo),
              lyricsBackground: const ColoredBox(color: Colors.teal),
              topBar: const SizedBox(height: 56),
              title: const SizedBox(height: 56),
              controls: const SizedBox(height: 100),
              footer: SizedBox(
                height: 48,
                child: footerToggle
                    ? const Align(child: LyricsTranslationToggle())
                    : null,
              ),
              artworkBuilder: (context, size, progress) =>
                  const ColoredBox(color: Colors.blue),
              lyrics: const SizedBox.expand(),
              translation: footerToggle
                  ? const SizedBox(width: 48, height: 48)
                  : const LyricsTranslationButton.player(),
              queue: const SizedBox.expand(),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return (translation: translation, visibility: visibility);
}

Finder _controlButton(bool footerToggle) => find.descendant(
  of: find.byType(
    footerToggle ? LyricsTranslationToggle : LyricsTranslationButton,
  ),
  matching: find.byType(IconButton),
);

void main() {
  const almostIdle = Duration(milliseconds: 3000);
  final remaining = PlayerLyricsMotion.idleDelay - almostIdle;

  for (final footerToggle in [false, true]) {
    final variant = footerToggle ? 'footer toggle' : 'lyrics chip';

    testWidgets(
      'choosing translation or pronunciation restarts the card fold timer '
      '($variant)',
      (tester) async {
        final scene = await _pumpScene(tester, footerToggle: footerToggle);
        final translation = scene.translation;

        await tester.tap(_controlButton(footerToggle));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
        final pronunciationRow = find.byKey(
          const ValueKey('lyrics-aux-pronunciation-row'),
        );
        final translationRow = find.byKey(
          const ValueKey('lyrics-aux-translation-row'),
        );
        expect(pronunciationRow, findsOneWidget);

        await tester.pump(almostIdle - const Duration(milliseconds: 300));
        await tester.tap(pronunciationRow);
        await tester.pump();
        expect(translation.showPronunciation, isTrue);

        await tester.pump(almostIdle);
        expect(
          scene.visibility,
          isEmpty,
          reason: 'selecting pronunciation must restart the fold timer',
        );

        await tester.tap(translationRow);
        await tester.pump();
        expect(translation.showTranslation, isTrue);

        await tester.pump(almostIdle);
        expect(
          scene.visibility,
          isEmpty,
          reason: 'selecting translation must restart the fold timer',
        );

        await tester.pump(remaining);
        await tester.pump();
        expect(scene.visibility, [false]);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'activating the translation button without a pointer restarts the '
      'card fold timer ($variant)',
      (tester) async {
        final scene = await _pumpScene(tester, footerToggle: footerToggle);

        await tester.pump(almostIdle);
        // Keyboard / accessibility activation bypasses the scene's pointer
        // tracking; invoke the button directly to model it.
        tester.widget<IconButton>(_controlButton(footerToggle)).onPressed!();
        await tester.pump();

        await tester.pump(almostIdle);
        expect(
          scene.visibility,
          isEmpty,
          reason: 'pressing the translation button must restart the timer',
        );

        await tester.pump(remaining);
        await tester.pump();
        expect(scene.visibility, [false]);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
