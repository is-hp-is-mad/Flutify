import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/models/lyrics_source.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/lyrics/lrclib_client.dart';
import 'package:flutify_app/services/lyrics/lrclib_lyrics_source.dart';
import 'package:flutify_app/services/lyrics/lyrics_resolver.dart';
import 'package:flutify_app/services/lyrics/lyrics_translation.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyrics_translation_controls.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _query = LyricsQuery(trackId: 'paper-stars', title: 'Paper Stars');

const _official = SpotifyLyrics(
  language: 'en',
  lines: [
    LyricLine(startTimeMs: 1000, words: 'Paper stars'),
    LyricLine(startTimeMs: 4000, words: 'Draw a circle'),
  ],
);

const _lrclib = SpotifyLyrics(
  language: 'en',
  provider: LyricsProvider.lrclib,
  lines: [
    LyricLine(startTimeMs: 1200, words: 'Paper stars (lrclib)'),
    LyricLine(startTimeMs: 4200, words: 'Draw a circle (lrclib)'),
  ],
);

class _FakeLrclib extends LrclibLyricsSource {
  _FakeLrclib()
    : super(
        LrclibClient(
          MockClient((_) async => throw StateError('unexpected HTTP')),
        ),
      );

  @override
  Future<LrclibLookup> find(LyricsQuery query) async =>
      const LrclibLookup(_lrclib);
}

void main() {
  for (final footerToggle in [false, true]) {
    final variant = footerToggle ? 'footer toggle' : 'lyrics chip';

    testWidgets('lyrics menu switches and remembers the source ($variant)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final storage = await StorageService.init();
      final preferences = PreferencesProvider(storage.preferences);
      preferences.update(
        preferences.prefs.copyWith(lyricsAutoTranslate: false),
      );
      final api = SpotifyApiService(
        storage.auth,
        MockClient((_) async => http.Response('{}', 404)),
      );
      final spotify = SpotifyProvider(
        api,
        storage.library,
        lyrics: LyricsResolver((_) async => _official, fallback: _FakeLrclib()),
      );
      final translation = LyricsTranslationController();
      final lyrics = await tester.runAsync(() => spotify.fetchLyrics(_query));
      translation.configure(lyrics, preferences.prefs, 'zh', query: _query);
      addTearDown(() {
        translation.dispose();
        spotify.dispose();
        preferences.dispose();
      });

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: preferences),
            ChangeNotifierProvider.value(value: spotify),
            ChangeNotifierProvider.value(value: translation),
          ],
          child: MaterialApp(
            locale: const Locale('zh'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: MediaQuery(
              data: const MediaQueryData(
                size: Size(800, 600),
                disableAnimations: true,
              ),
              child: Scaffold(
                backgroundColor: Colors.black,
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: footerToggle
                      ? const LyricsTranslationToggle()
                      : const LyricsTranslationButton.player(),
                ),
              ),
            ),
          ),
        ),
      );

      // Classic lyrics (rich off) used to toggle translation directly; with
      // several sources the button opens the menu instead.
      await tester.tap(
        find.descendant(
          of: find.byType(
            footerToggle ? LyricsTranslationToggle : LyricsTranslationButton,
          ),
          matching: find.byType(IconButton),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('lyrics-aux-translation-row')),
        findsOneWidget,
      );
      expect(find.text('自动 · Spotify'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('lyrics-aux-source-row')));
      await tester.pumpAndSettle();
      final lrclibRow = find.byKey(const ValueKey('lyrics-source-lrclib'));
      expect(lrclibRow, findsOneWidget);
      expect(
        find.byKey(const ValueKey('lyrics-source-spotify')),
        findsOneWidget,
      );
      expect(find.text('正在使用 · 逐行'), findsOneWidget);

      await tester.runAsync(() async {
        await tester.tap(lrclibRow);
        await Future<void>.delayed(const Duration(milliseconds: 50));
      });
      await tester.pumpAndSettle();
      expect(spotify.lyricsSourceFor(_query.trackId), LyricsSource.lrclib);
      expect(
        spotify.cachedLyrics(_query.trackId)?.provider,
        LyricsProvider.lrclib,
      );
      expect(storage.library.lyricsSourcePins, {_query.trackId: 'lrclib'});

      await tester.tap(find.byKey(const ValueKey('lyrics-source-back')));
      await tester.pumpAndSettle();
      expect(find.text('LRCLIB'), findsOneWidget);

      // Close the root-overlay menu before tearing down its providers.
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    });
  }

  testWidgets('the lyrics menu closes when the track changes', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final preferences = PreferencesProvider(storage.preferences);
    preferences.update(preferences.prefs.copyWith(lyricsAutoTranslate: false));
    final api = SpotifyApiService(
      storage.auth,
      MockClient((_) async => http.Response('{}', 404)),
    );
    final spotify = SpotifyProvider(
      api,
      storage.library,
      lyrics: LyricsResolver((_) async => _official, fallback: _FakeLrclib()),
    );
    final translation = LyricsTranslationController();
    final lyrics = await tester.runAsync(() => spotify.fetchLyrics(_query));
    translation.configure(lyrics, preferences.prefs, 'zh', query: _query);
    addTearDown(() {
      translation.dispose();
      spotify.dispose();
      preferences.dispose();
    });

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: preferences),
          ChangeNotifierProvider.value(value: spotify),
          ChangeNotifierProvider.value(value: translation),
        ],
        child: MaterialApp(
          locale: const Locale('zh'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MediaQuery(
            data: MediaQueryData(size: Size(800, 600), disableAnimations: true),
            child: Scaffold(
              backgroundColor: Colors.black,
              body: Align(
                alignment: Alignment.bottomCenter,
                child: LyricsTranslationButton.player(),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(
      find.descendant(
        of: find.byType(LyricsTranslationButton),
        matching: find.byType(IconButton),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('lyrics-aux-source-row')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lyrics-source-lrclib')), findsOneWidget);

    // Skip to the next track: the menu still lists the previous track's
    // sources, so it must close rather than pick a source for the previous
    // track
    const next = LyricsQuery(trackId: 'next-song', title: 'Next Song');
    translation.configure(lyrics, preferences.prefs, 'zh', query: next);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('lyrics-source-lrclib')), findsNothing);
    expect(find.byKey(const ValueKey('lyrics-aux-source-row')), findsNothing);
    expect(spotify.lyricsSourceFor(_query.trackId), isNull);
  });
}
