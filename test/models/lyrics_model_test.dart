import 'dart:async';
import 'dart:typed_data';

import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/services/lyric_bridge/lyric_bridge_channel.dart';
import 'package:flutify_app/services/lyric_bridge/lyric_metadata_controls.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_channel.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeTaskbarPlatform implements TaskbarLyricsPlatform {
  final controller = StreamController<TaskbarLyricsEvent>.broadcast();
  List<LyricLine>? lyrics;

  @override
  Stream<TaskbarLyricsEvent> get events => controller.stream;

  @override
  Future<void> setEnabled(bool enabled) async {}

  @override
  Future<void> setStyle(TaskbarLyricsStyle style) async {}

  @override
  Future<void> setTrack(({String title, String artist})? track) async {}

  @override
  Future<void> setArt(Uint8List? bytes) async {}

  @override
  Future<void> setLyrics(List<LyricLine>? lines) async {
    lyrics = lines;
  }

  @override
  Future<void> setPlayback({
    required bool playing,
    required Duration position,
    bool muteButton = false,
    bool muted = false,
  }) async {}
}

class _FakeMediaInner implements SystemMediaControls {
  final tracks = <MediaTrackInfo?>[];

  @override
  Stream<MediaControlEvent> get events => const Stream.empty();

  @override
  bool get needsPeriodicTimeline => false;

  @override
  Future<void> setTrack(MediaTrackInfo? track) async => tracks.add(track);

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {}

  @override
  void dispose() {}
}

class _FakeLyricBridge implements LyricBridgePlatform {
  @override
  bool hasBluetooth = true;
  @override
  bool keepsLiveLyrics = false;
  @override
  Future<LiveLyricsStatus> liveLyricsStatus() async =>
      LiveLyricsStatus.unsupported;
  @override
  Future<void> allowLiveLyrics() async {}
  @override
  Future<void> setLiveLyrics(
    LiveLyrics? lyrics, {
    required String channelName,
  }) async {}
  final devicesController = StreamController<List<BluetoothAudioDevice>>();

  @override
  Future<bool> isFlyme() async => false;

  @override
  Future<void> setTicker(String? text) async {}

  @override
  Future<bool> hasBluetoothPermission() async => true;

  @override
  Future<void> requestBluetoothPermission() async {}

  @override
  Future<List<BluetoothAudioDevice>> connectedDevices() async => const [];

  @override
  Stream<List<BluetoothAudioDevice>> get devices => devicesController.stream;
}

void main() {
  group('Rich lyrics models', () {
    test('LyricWord durationMs clamps and toJson/fromJson round-trips', () {
      const word = LyricWord(
        startTimeMs: 1200,
        endTimeMs: 1650,
        text: '夢',
        pronunciation: 'yu me',
      );
      expect(word.durationMs, 450);

      final restored = LyricWord.fromJson(word.toJson());
      expect(restored, word);

      const space = LyricWord(
        startTimeMs: 1650,
        endTimeMs: 1700,
        text: ' ',
        isWhitespace: true,
      );
      expect(LyricWord.fromJson(space.toJson()), space);

      // Out-of-order timestamps are clamped to no earlier than the start
      final reversed = LyricWord.fromJson({
        'startTimeMs': '2000',
        'endTimeMs': 1500,
        'text': 'x',
      });
      expect(reversed.startTimeMs, 2000);
      expect(reversed.endTimeMs, 2000);
      expect(reversed.durationMs, 0);
    });

    test('SpotifyLyrics & LyricLine round-trip all rich fields via JSON', () {
      const rich = SpotifyLyrics(
        syncType: 'SYLLABLE_SYNCED',
        language: 'ja',
        provider: LyricsProvider.amllTtml,
        translationProvider: LyricsProvider.qqMusic,
        songwriters: ['Kenshi Yonezu', 'Guest Writer'],
        alternatives: [
          LyricsAlternative(language: 'zh-Hans', lines: ['如果只是一场梦']),
        ],
        lines: [
          LyricLine(
            startTimeMs: 1547,
            endTimeMs: 2699,
            words: '夢ならば',
            translation: '如果只是一场梦',
            pronunciation: 'yu me na ra ba',
            wordTimings: [
              LyricWord(
                startTimeMs: 1547,
                endTimeMs: 1924,
                text: '夢',
                pronunciation: 'yu me',
              ),
              LyricWord(
                startTimeMs: 1924,
                endTimeMs: 2147,
                text: 'な',
                pronunciation: 'na',
              ),
            ],
            backgroundWords: [
              LyricWord(
                startTimeMs: 2200,
                endTimeMs: 2699,
                text: 'ooh',
                pronunciation: 'oo',
              ),
            ],
            backgroundText: 'ooh',
            backgroundTranslation: '哦',
            backgroundPronunciation: 'oo',
            agentId: 'v2',
            alignment: LyricAlignment.end,
          ),
        ],
      );

      expect(rich.isSynced, isTrue);
      expect(rich.isSyllableSynced, isTrue);
      expect(rich.lines.single.hasWordTimings, isTrue);
      expect(rich.lines.single.hasBackgroundVocals, isTrue);

      final restored = SpotifyLyrics.fromJson(rich.toJson());
      expect(restored.syncType, 'SYLLABLE_SYNCED');
      expect(restored.language, 'ja');
      expect(restored.provider, LyricsProvider.amllTtml);
      expect(restored.translationProvider, LyricsProvider.qqMusic);
      expect(restored.songwriters, ['Kenshi Yonezu', 'Guest Writer']);
      expect(restored.isSynced, isTrue);
      expect(restored.isSyllableSynced, isTrue);

      final line = restored.lines.single;
      expect(line.startTimeMs, 1547);
      expect(line.endTimeMs, 2699);
      expect(line.words, '夢ならば');
      expect(line.translation, '如果只是一场梦');
      expect(line.pronunciation, 'yu me na ra ba');
      expect(line.wordTimings, rich.lines.single.wordTimings);
      expect(line.backgroundWords, rich.lines.single.backgroundWords);
      expect(line.backgroundText, 'ooh');
      expect(line.backgroundTranslation, '哦');
      expect(line.backgroundPronunciation, 'oo');
      expect(line.agentId, 'v2');
      expect(line.alignment, LyricAlignment.end);
    });

    test('legacy Spotify JSON without rich fields parses cleanly', () {
      final legacy = SpotifyLyrics.fromJson({
        'lyrics': {
          'syncType': 'LINE_SYNCED',
          'language': 'en',
          'lines': [
            {'startTimeMs': '1000', 'words': 'Hello world'},
          ],
        },
      });
      expect(legacy.isSynced, isTrue);
      expect(legacy.isSyllableSynced, isFalse);
      expect(legacy.provider, LyricsProvider.spotify);
      expect(legacy.songwriters, isEmpty);
      final line = legacy.lines.single;
      expect(line.endTimeMs, isNull);
      expect(line.words, 'Hello world');
      expect(line.hasWordTimings, isFalse);
      expect(line.hasBackgroundVocals, isFalse);
      expect(line.alignment, LyricAlignment.full);
    });

    test('isSynced & isSyllableSynced edge cases', () {
      const unsynced = SpotifyLyrics(
        syncType: 'UNSYNCED',
        lines: [LyricLine(startTimeMs: 0, words: 'Plain')],
      );
      expect(unsynced.isSynced, isFalse);
      expect(unsynced.isSyllableSynced, isFalse);

      const emptySyllable = SpotifyLyrics(
        syncType: 'SYLLABLE_SYNCED',
        lines: [],
      );
      expect(emptySyllable.isSynced, isFalse);
      expect(emptySyllable.isSyllableSynced, isFalse);

      const syllableWithoutWords = SpotifyLyrics(
        syncType: 'SYLLABLE_SYNCED',
        lines: [LyricLine(startTimeMs: 1000, words: 'Line only')],
      );
      expect(syllableWithoutWords.isSynced, isTrue);
      expect(syllableWithoutWords.isSyllableSynced, isFalse);
    });
  });

  group('External lyrics channels compatibility with SYLLABLE_SYNCED', () {
    const syllableLyrics = SpotifyLyrics(
      syncType: 'SYLLABLE_SYNCED',
      provider: LyricsProvider.amllTtml,
      lines: [
        LyricLine(
          startTimeMs: 1000,
          endTimeMs: 4000,
          words: 'Hello world',
          translation: '你好世界',
          wordTimings: [
            LyricWord(startTimeMs: 1000, endTimeMs: 2000, text: 'Hello'),
            LyricWord(
              startTimeMs: 2000,
              endTimeMs: 2100,
              text: ' ',
              isWhitespace: true,
            ),
            LyricWord(startTimeMs: 2100, endTimeMs: 4000, text: 'world'),
          ],
        ),
      ],
    );

    const track = MediaTrackInfo(
      id: 'rich-1',
      title: 'Rich Song',
      artist: 'Artist',
      album: 'Album',
      artUrl: '',
      duration: Duration(minutes: 3),
    );

    test(
      'TaskbarLyricsControls pushes SYLLABLE_SYNCED lines & translation',
      () async {
        final platform = _FakeTaskbarPlatform();
        final controls = TaskbarLyricsControls(
          platform,
          client: MockClient((_) async => http.Response('', 404)),
        )..lyricsLoader = (_) async => syllableLyrics;
        addTearDown(controls.dispose);

        await controls.setTrack(track);
        controls.configure(
          enabled: true,
          style: const TaskbarLyricsStyle(),
          bilingual: true,
          locale: 'zh-Hans',
        );
        await Future<void>.delayed(Duration.zero);
        await Future<void>.delayed(Duration.zero);

        expect(platform.lyrics, isNotNull);
        expect(platform.lyrics!.single.words, 'Hello world');
        expect(platform.lyrics!.single.translation, '你好世界');
      },
    );

    test(
      'LyricMetadataControls pushes SYLLABLE_SYNCED text to car display',
      () async {
        final inner = _FakeMediaInner();
        final bridge = _FakeLyricBridge();
        final controls = LyricMetadataControls(
          inner,
          bridge,
          now: () => DateTime(2026),
        )..lyricsLoader = (_) async => syllableLyrics;
        addTearDown(() {
          controls.dispose();
          bridge.devicesController.close();
        });

        await pumpEventQueue();
        controls.configure(
          mode: BluetoothLyricsMode.car,
          withTranslation: true,
          extraDevices: const [],
          flymeStatusBar: false,
        );
        bridge.devicesController.add(const [
          BluetoothAudioDevice(address: 'AA', name: 'Car', isCar: true),
        ]);
        await controls.setTrack(track);
        await controls.setPlayback(
          const MediaPlaybackInfo(
            playing: true,
            buffering: false,
            position: Duration(seconds: 2),
            canNext: true,
            canPrevious: true,
          ),
        );
        await pumpEventQueue();

        expect(inner.tracks.last?.title, 'Hello world / 你好世界');
      },
    );
  });

  group('LyricsProvider & LyricsSource exclude appleMusic', () {
    test('only amllTtml is added alongside existing sources', () {
      expect(LyricsProvider.values, contains(LyricsProvider.amllTtml));
      expect(
        LyricsProvider.values.map((e) => e.name),
        isNot(contains('appleMusic')),
      );
      expect(LyricsSource.values, contains(LyricsSource.amllTtml));
      expect(
        LyricsSource.values.map((e) => e.name),
        isNot(contains('appleMusic')),
      );
      expect(LyricsSource.parseOrder(['spotify', 'qqMusic']), [
        LyricsSource.spotify,
        LyricsSource.qqMusic,
        LyricsSource.amllTtml,
        LyricsSource.netease,
        LyricsSource.lrclib,
      ]);
    });
  });
}
