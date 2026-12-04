import 'dart:async';

import 'package:flutify_app/core/theme/flutify_tokens.dart';
import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/models/lyrics_source.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/lyrics/amll_ttml_source.dart';
import 'package:flutify_app/services/lyrics/lyrics_resolver.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/player/lyrics/lyric_line_view.dart';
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

SpotifyLyrics _lineSynced(String prefix) => SpotifyLyrics(
  syncType: 'LINE_SYNCED',
  provider: LyricsProvider.spotify,
  lines: [
    LyricLine(startTimeMs: 1000, words: '$prefix first line'),
    LyricLine(startTimeMs: 4000, words: '$prefix second line'),
  ],
);

final _upgradedA = SpotifyLyrics(
  syncType: 'SYLLABLE_SYNCED',
  provider: LyricsProvider.amllTtml,
  lines: [
    for (var i = 0; i < 6; i++)
      LyricLine(
        startTimeMs: 1000 + i * 3000,
        endTimeMs: 3000 + i * 3000,
        words: 'A line $i',
        wordTimings: [
          LyricWord(
            startTimeMs: 1000 + i * 3000,
            endTimeMs: 3000 + i * 3000,
            text: 'A line $i',
          ),
        ],
      ),
  ],
);

/// 后台富歌词升级只影响升级的那首歌：正在显示别的歌时，歌词视图不能被整体重置。
void main() {
  testWidgets('另一首歌后台升级完成时，当前歌词视图不重新加载', (tester) async {
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    final audio = FakeAudioPlayerService();
    final playback = PlaybackProvider(
      audio,
      storage.playback,
      audioLoader: FakeTrackAudioSource(),
    );
    final amllGate = Completer<void>();
    final amll = AmllTtmlLyricsSource(
      MockClient((req) async {
        if (req.url.path.contains('trackA')) {
          await amllGate.future;
          return http.Response('<tt/>', 200);
        }
        return http.Response('', 404);
      }),
      parser: (_) => _upgradedA,
    );
    final spotify = SpotifyProvider(
      FakeSpotifyApiService(storage.auth),
      storage.library,
      lyrics: LyricsResolver(
        (id) async => _lineSynced(id == 'trackA' ? 'A' : 'B'),
        amllTtml: amll,
        sourceOrder: () => const [LyricsSource.spotify, LyricsSource.amllTtml],
        preferRichLyrics: () => true,
        translationEnabled: () => false,
      ),
    );
    final prefs = PreferencesProvider(storage.preferences);
    prefs.update(prefs.prefs.copyWith(richLyricsEnabled: true));
    addTearDown(playback.dispose);
    addTearDown(spotify.dispose);
    addTearDown(prefs.dispose);

    // 先放过 A：逐行首帧已发出，AMLL 升级还挂着
    const queryA = LyricsQuery(
      trackId: 'trackA',
      title: 'Song A',
      artist: 'Artist',
      album: '',
      durationMs: 120000,
    );
    final firstA = await tester.runAsync(() => spotify.fetchLyrics(queryA));
    expect(firstA!.isSyllableSynced, isFalse);
    final generationA = spotify.lyricsGenerationFor('trackA');

    const trackB = SpotifyTrack(
      id: 'trackB',
      uri: 'spotify:track:trackB',
      name: 'Song B',
      durationMs: 120000,
    );
    final generationB = spotify.lyricsGenerationFor('trackB');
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
          home: const Scaffold(
            body: LyricsView(track: trackB, appleMusicStyle: true),
          ),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    await tester.pumpAndSettle();
    expect(find.text('B first line'), findsOneWidget);
    final lineStateBefore = tester.state(find.byType(LyricLineView).first);

    // A 的升级完成：只有 A 的代数变化
    amllGate.complete();
    await tester.runAsync(() async {
      while (spotify.lyricsGenerationFor('trackA') == generationA) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(spotify.cachedLyrics('trackA')?.isSyllableSynced, isTrue);
    expect(spotify.lyricsGenerationFor('trackB'), generationB);

    await tester.pump();
    expect(find.byType(LyricsLoadingLines), findsNothing);
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.text('B first line'), findsOneWidget);
    // 行 widget 的 State 还是同一个：没有重建 GlobalKey、没有重播入场动画
    expect(
      identical(
        tester.state(find.byType(LyricLineView).first),
        lineStateBefore,
      ),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
