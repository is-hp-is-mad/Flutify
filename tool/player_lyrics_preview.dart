// Offline visual showcase for Apple Music 7.0 rich karaoke & lyrics motion.
// Not imported by the production entry point.
import 'dart:async';

import 'package:flutify_app/core/theme/md3e_theme.dart';
import 'package:flutify_app/l10n/l10n.dart';
import 'package:flutify_app/models/album.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/artist.dart';
import 'package:flutify_app/models/image.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/library_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/providers/spotify_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/ui/screens/player/full_player_sheet.dart';
import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../test/fakes/fake_audio_player_service.dart';
import '../test/fakes/fake_spotify_api_service.dart';
import '../test/fakes/fake_track_audio_source.dart';

/// Builds a rich Apple Music 7.0 showcase lyric fixture exercising:
/// - syllable-synced word sweep + `-2dp` spring lift
/// - sustained-word (`>= 1200ms`, `<= 7 chars`) glow & kerning
/// - duet left (`start`) / right (`end`) + overlapping chorus
/// - collapsible background vocals (`x-bg`) with syllable timings
/// - Japanese word-level romaji pronunciation ruby + Chinese translation
/// - true `endTimeMs`-based `8s` instrumental gap (no blank placeholder line)
/// - songwriters credits footer
SpotifyLyrics buildRichShowcaseLyrics() {
  return const SpotifyLyrics(
    syncType: 'SYLLABLE_SYNCED',
    language: 'ja',
    provider: LyricsProvider.amllTtml,
    translationProvider: LyricsProvider.amllTtml,
    songwriters: ['Aoi Takahashi', 'Elena Vance', 'Flutify Studio'],
    lines: [
      LyricLine(
        startTimeMs: 1200,
        endTimeMs: 6800,
        words: '夜空に溶ける青い光',
        pronunciation: 'yozora ni tokeru aoi hikari',
        translation: '融化在夜空中的蔚蓝微光',
        agentId: 'v1',
        alignment: LyricAlignment.start,
        wordTimings: [
          LyricWord(
            startTimeMs: 1200,
            endTimeMs: 2400,
            text: '夜空',
            pronunciation: 'yozora',
          ),
          LyricWord(
            startTimeMs: 2400,
            endTimeMs: 3000,
            text: 'に',
            pronunciation: 'ni',
          ),
          LyricWord(
            startTimeMs: 3000,
            endTimeMs: 4400,
            text: '溶ける',
            pronunciation: 'tokeru',
          ),
          LyricWord(
            startTimeMs: 4400,
            endTimeMs: 5400,
            text: '青い',
            pronunciation: 'aoi',
          ),
          LyricWord(
            startTimeMs: 5400,
            endTimeMs: 6800,
            text: '光',
            pronunciation: 'hikari',
          ),
        ],
        backgroundText: '(静かに揺れて)',
        backgroundPronunciation: 'shizuka ni yurete',
        backgroundTranslation: '（轻柔地摇曳）',
        backgroundWords: [
          LyricWord(startTimeMs: 4600, endTimeMs: 5500, text: '(静かに'),
          LyricWord(
            startTimeMs: 5500,
            endTimeMs: 5600,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 5600, endTimeMs: 6700, text: '揺れて)'),
        ],
      ),
      LyricLine(
        startTimeMs: 7100,
        endTimeMs: 13200,
        words: 'Let the midnight glow shine',
        translation: '让午夜流光璀璨绽放',
        agentId: 'v2',
        alignment: LyricAlignment.end,
        wordTimings: [
          LyricWord(startTimeMs: 7100, endTimeMs: 7700, text: 'Let'),
          LyricWord(
            startTimeMs: 7700,
            endTimeMs: 7800,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 7800, endTimeMs: 8300, text: 'the'),
          LyricWord(
            startTimeMs: 8300,
            endTimeMs: 8400,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 8400, endTimeMs: 9600, text: 'midnight'),
          LyricWord(
            startTimeMs: 9600,
            endTimeMs: 9700,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 9700, endTimeMs: 11200, text: 'glow'),
          LyricWord(
            startTimeMs: 11200,
            endTimeMs: 11300,
            text: ' ',
            isWhitespace: true,
          ),
          // Sustained >= 1800ms, 5 chars -> baseline 1.14x glow + outward kerning
          LyricWord(startTimeMs: 11300, endTimeMs: 13200, text: 'shine'),
        ],
        backgroundText: '(shine on through the night)',
        backgroundWords: [
          LyricWord(startTimeMs: 11400, endTimeMs: 12000, text: '(shine'),
          LyricWord(
            startTimeMs: 12000,
            endTimeMs: 12100,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 12100, endTimeMs: 12500, text: 'on'),
          LyricWord(
            startTimeMs: 12500,
            endTimeMs: 12600,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 12600, endTimeMs: 13200, text: 'through)'),
        ],
      ),
      // Overlapping duet lines: v1 and v2 sing together from 14800..17600
      LyricLine(
        startTimeMs: 13600,
        endTimeMs: 17600,
        words: '君の声が響く',
        pronunciation: 'kimi no koe ga hibiku',
        translation: '你的声音在耳畔回响',
        agentId: 'v1',
        alignment: LyricAlignment.start,
        wordTimings: [
          LyricWord(
            startTimeMs: 13600,
            endTimeMs: 14500,
            text: '君',
            pronunciation: 'kimi',
          ),
          LyricWord(
            startTimeMs: 14500,
            endTimeMs: 15000,
            text: 'の',
            pronunciation: 'no',
          ),
          LyricWord(
            startTimeMs: 15000,
            endTimeMs: 16000,
            text: '声',
            pronunciation: 'koe',
          ),
          LyricWord(
            startTimeMs: 16000,
            endTimeMs: 16500,
            text: 'が',
            pronunciation: 'ga',
          ),
          LyricWord(
            startTimeMs: 16500,
            endTimeMs: 17600,
            text: '響く',
            pronunciation: 'hibiku',
          ),
        ],
      ),
      LyricLine(
        startTimeMs: 15200,
        endTimeMs: 19600,
        words: 'Echoing forever',
        translation: '永不消散的回声',
        agentId: 'v2',
        alignment: LyricAlignment.end,
        wordTimings: [
          LyricWord(startTimeMs: 15200, endTimeMs: 17400, text: 'Echoing'),
          LyricWord(
            startTimeMs: 17400,
            endTimeMs: 17500,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 17500, endTimeMs: 19600, text: 'forever'),
        ],
      ),
      // True endTimeMs-based 8.4s instrumental gap (19600 -> 28000, NO blank line!)
      // BreathingDots appear right before this right-aligned vocal!
      LyricLine(
        startTimeMs: 28000,
        endTimeMs: 34200,
        words: 'We follow every silver dream',
        translation: '我们追随每一道银色梦境',
        agentId: 'v2',
        alignment: LyricAlignment.end,
        wordTimings: [
          LyricWord(startTimeMs: 28000, endTimeMs: 28600, text: 'We'),
          LyricWord(
            startTimeMs: 28600,
            endTimeMs: 28700,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 28700, endTimeMs: 29800, text: 'follow'),
          LyricWord(
            startTimeMs: 29800,
            endTimeMs: 29900,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 29900, endTimeMs: 31000, text: 'every'),
          LyricWord(
            startTimeMs: 31000,
            endTimeMs: 31100,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 31100, endTimeMs: 32400, text: 'silver'),
          LyricWord(
            startTimeMs: 32400,
            endTimeMs: 32500,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 32500, endTimeMs: 34200, text: 'dream'),
        ],
      ),
      // Full-width chorus (`LyricAlignment.full`)
      LyricLine(
        startTimeMs: 34600,
        endTimeMs: 42500,
        words: 'この瞬間を抱きしめて Stay',
        pronunciation: 'kono shunkan wo dakishimete Stay',
        translation: '紧紧拥抱此刻 留在这里',
        alignment: LyricAlignment.full,
        wordTimings: [
          LyricWord(
            startTimeMs: 34600,
            endTimeMs: 35600,
            text: 'この',
            pronunciation: 'kono',
          ),
          LyricWord(
            startTimeMs: 35600,
            endTimeMs: 37200,
            text: '瞬間',
            pronunciation: 'shunkan',
          ),
          LyricWord(
            startTimeMs: 37200,
            endTimeMs: 37900,
            text: 'を',
            pronunciation: 'wo',
          ),
          LyricWord(
            startTimeMs: 37900,
            endTimeMs: 40300,
            text: '抱きしめて',
            pronunciation: 'dakishimete',
          ),
          LyricWord(
            startTimeMs: 40300,
            endTimeMs: 40450,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 40450, endTimeMs: 42500, text: 'Stay'),
        ],
        backgroundText: '(oh stay with me)',
        backgroundWords: [
          LyricWord(startTimeMs: 40500, endTimeMs: 41000, text: '(oh'),
          LyricWord(
            startTimeMs: 41000,
            endTimeMs: 41100,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 41100, endTimeMs: 41800, text: 'stay'),
          LyricWord(
            startTimeMs: 41800,
            endTimeMs: 41900,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 41900, endTimeMs: 42500, text: 'with me)'),
        ],
      ),
      LyricLine(
        startTimeMs: 43100,
        endTimeMs: 52000,
        words: '城市渐渐染上星河的蓝',
        translation: 'The city gently tints with starlight blue',
        alignment: LyricAlignment.start,
        wordTimings: [
          LyricWord(startTimeMs: 43100, endTimeMs: 44600, text: '城市'),
          LyricWord(startTimeMs: 44600, endTimeMs: 46200, text: '渐渐'),
          LyricWord(startTimeMs: 46200, endTimeMs: 47800, text: '染上'),
          LyricWord(startTimeMs: 47800, endTimeMs: 49900, text: '星河的'),
          LyricWord(startTimeMs: 49900, endTimeMs: 52000, text: '蓝'),
        ],
      ),
      LyricLine(
        startTimeMs: 52600,
        endTimeMs: 62000,
        words: 'There is still a little room to dream',
        translation: '还留有一点做梦的空间',
        alignment: LyricAlignment.full,
        wordTimings: [
          LyricWord(startTimeMs: 52600, endTimeMs: 53400, text: 'There'),
          LyricWord(
            startTimeMs: 53400,
            endTimeMs: 53500,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 53500, endTimeMs: 54100, text: 'is'),
          LyricWord(
            startTimeMs: 54100,
            endTimeMs: 54200,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 54200, endTimeMs: 55200, text: 'still'),
          LyricWord(
            startTimeMs: 55200,
            endTimeMs: 55300,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 55300, endTimeMs: 55900, text: 'a'),
          LyricWord(
            startTimeMs: 55900,
            endTimeMs: 56000,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 56000, endTimeMs: 57200, text: 'little'),
          LyricWord(
            startTimeMs: 57200,
            endTimeMs: 57300,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 57300, endTimeMs: 58600, text: 'room'),
          LyricWord(
            startTimeMs: 58600,
            endTimeMs: 58700,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 58700, endTimeMs: 59500, text: 'to'),
          LyricWord(
            startTimeMs: 59500,
            endTimeMs: 59600,
            text: ' ',
            isWhitespace: true,
          ),
          LyricWord(startTimeMs: 59600, endTimeMs: 62000, text: 'dream'),
        ],
      ),
    ],
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // This offline fixture must never read or modify an installed account's prefs.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({});
  final storage = await StorageService.init();
  const album = SpotifyAlbum(
    id: 'preview',
    name: 'Apple Music 7.0 Motion Study',
    images: [
      SpotifyImage(url: 'http://127.0.0.1:8766/flutify_logo_1024.png'),
    ],
  );
  const richTrack = SpotifyTrack(
    id: 'lyrics-scene-preview',
    uri: 'spotify:track:lyrics-scene-preview',
    name: '夜光与回声 · Luminous Echoes',
    artists: [
      SpotifyArtist(id: 'preview-1', name: 'Aoi Takahashi'),
      SpotifyArtist(id: 'preview-2', name: 'Elena Vance'),
    ],
    album: album,
    durationMs: 65000,
  );
  const lineSyncedTrack = SpotifyTrack(
    id: 'lyrics-line-synced-preview',
    uri: 'spotify:track:lyrics-line-synced-preview',
    name: '渐入夜色 · Into the Evening (Line-Synced)',
    artists: [SpotifyArtist(id: 'preview', name: 'Flutify Studio')],
    album: album,
    durationMs: 65000,
  );

  final richLyrics = buildRichShowcaseLyrics();
  const lineSyncedLyrics = SpotifyLyrics(
    language: 'en',
    songwriters: ['Flutify Studio'],
    lines: [
      LyricLine(startTimeMs: 8000, words: 'The city settles into blue'),
      LyricLine(startTimeMs: 16000, words: 'A quiet road beneath our feet'),
      LyricLine(startTimeMs: 24000, words: 'We follow every passing light'),
      LyricLine(startTimeMs: 32000, words: ''),
      LyricLine(startTimeMs: 42000, words: 'And leave the restless day behind'),
      LyricLine(startTimeMs: 50000, words: 'Another moment slowly opens'),
      LyricLine(
        startTimeMs: 58000,
        words: 'There is still a little room to dream',
      ),
    ],
    alternatives: [
      LyricsAlternative(
        language: 'zh-Hans',
        lines: [
          '城市渐渐染上蓝色',
          '脚下是安静的路',
          '我们追随经过的灯光',
          '',
          '把喧嚣的一天留在身后',
          '又一个瞬间缓缓展开',
          '还留有一点做梦的空间',
        ],
      ),
    ],
  );

  final audio = PlayerPreviewAudio();
  final playback = PlaybackProvider(
    audio,
    storage.playback,
    audioLoader: FakeTrackAudioSource(),
  );
  final spotify = SpotifyProvider(
    FakeSpotifyApiService(
      storage.auth,
      lyricsById: {
        richTrack.id: richLyrics,
        lineSyncedTrack.id: lineSyncedLyrics,
      },
    ),
    storage.library,
  );
  await playback.playTrack(
    richTrack,
    contextQueue: [
      richTrack,
      lineSyncedTrack,
      for (var i = 1; i <= 10; i++)
        SpotifyTrack(
          id: 'queue-preview-$i',
          name: 'Night Walk · 预览曲目 $i',
          artists: richTrack.artists,
          album: album,
          durationMs: 180000,
        ),
    ],
  );
  audio.durationController.add(audio.duration);
  audio.stateController.add(PlayerState(true, ProcessingState.ready));
  Timer.periodic(const Duration(milliseconds: 250), (_) => audio.advance());
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: playback),
        ChangeNotifierProvider.value(value: spotify),
        ChangeNotifierProvider(
          create: (_) => PreferencesProvider(storage.preferences)
            ..update(AppPreferences.defaults.copyWith(richLyricsEnabled: true)),
        ),
        ChangeNotifierProvider(create: (_) => LibraryProvider(storage.library)),
      ],
      child: MaterialApp(
        theme: MD3ETheme.dark,
        locale: const Locale('zh'),
        supportedLocales: AppLocalizations.supportedLocales,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        debugShowCheckedModeBanner: false,
        home: const Scaffold(body: FullPlayerSheet(fullscreen: true)),
      ),
    ),
  );
}

/// A seek-aware synthetic clock; never included in the production entry point.
class PlayerPreviewAudio extends FakeAudioPlayerService {
  Duration _position = Duration.zero;

  @override
  Duration get position => _position;

  @override
  Duration get duration => const Duration(seconds: 65);

  void advance() {
    if (!isPlaying) return;
    _position += const Duration(milliseconds: 250);
    if (_position >= duration) _position = Duration.zero;
    positionController.add(_position);
  }

  @override
  Future<void> seek(Duration position) async {
    _position = Duration(
      microseconds: position.inMicroseconds.clamp(0, duration.inMicroseconds),
    );
    await super.seek(_position);
    positionController.add(_position);
  }

  @override
  Future<void> play() async {
    await super.play();
    stateController.add(PlayerState(true, ProcessingState.ready));
  }

  @override
  Future<void> pause() async {
    await super.pause();
    stateController.add(PlayerState(false, ProcessingState.ready));
  }
}
