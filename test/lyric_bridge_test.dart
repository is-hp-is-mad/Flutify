import 'dart:async';

import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/services/audio/audio_output_service.dart';
import 'package:flutify_app/services/lyric_bridge/lyric_bridge_channel.dart';
import 'package:flutify_app/services/lyric_bridge/lyric_chunks.dart';
import 'package:flutify_app/services/lyric_bridge/lyric_metadata_controls.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutter_test/flutter_test.dart';

class _Inner implements SystemMediaControls {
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

class _Bridge implements LyricBridgePlatform {
  @override
  bool hasBluetooth = true;
  @override
  bool keepsLiveLyrics = false;
  _Bridge({this.flyme = false});

  final bool flyme;
  final devicesController = StreamController<List<BluetoothAudioDevice>>();
  final tickers = <String?>[];

  @override
  Future<bool> isFlyme() async => flyme;
  @override
  Future<void> setTicker(String? text) async => tickers.add(text);
  LiveLyricsStatus live = LiveLyricsStatus.unsupported;
  final lives = <LiveLyrics?>[];
  @override
  Future<LiveLyricsStatus> liveLyricsStatus() async => live;
  @override
  Future<void> allowLiveLyrics() async {}
  @override
  Future<void> setLiveLyrics(
    LiveLyrics? lyrics, {
    required String channelName,
  }) async => lives.add(lyrics);
  @override
  Future<bool> hasBluetoothPermission() async => true;
  @override
  Future<void> requestBluetoothPermission() async {}
  @override
  Future<List<BluetoothAudioDevice>> connectedDevices() async => const [];
  @override
  Stream<List<BluetoothAudioDevice>> get devices => devicesController.stream;
}

const _track = MediaTrackInfo(
  id: 't1',
  title: 'Something Just Like This',
  artist: 'The Chainsmokers, Coldplay',
  album: 'Memories',
  artUrl: '',
  duration: Duration(minutes: 4),
);

const _clip = MediaTrackInfo(
  id: 'watch-feed:1',
  title: 'Clip',
  artist: '发现流 · Artist',
  album: '',
  artUrl: '',
  duration: Duration(seconds: 30),
  preview: true,
);

const _car = BluetoothAudioDevice(address: 'AA', name: 'My Car', isCar: true);
const _buds = BluetoothAudioDevice(address: 'BB', name: 'Buds', isCar: false);

MediaPlaybackInfo _playing(Duration at) => MediaPlaybackInfo(
  playing: true,
  buffering: false,
  position: at,
  canNext: true,
  canPrevious: true,
);

void main() {
  late _Inner inner;
  late _Bridge bridge;
  LyricMetadataControls? created;
  LyricMetadataControls controls() => created!;
  late DateTime now;

  Future<void> setUpControls({
    bool flyme = false,
    LiveLyricsStatus live = LiveLyricsStatus.unsupported,
  }) async {
    inner = _Inner();
    bridge = _Bridge(flyme: flyme)..live = live;
    now = DateTime(2026);
    created = LyricMetadataControls(inner, bridge, now: () => now)
      ..lyricsLoader = (_) async => const SpotifyLyrics(
        lines: [
          LyricLine(startTimeMs: 1000, words: "I've been reading books of old"),
          LyricLine(
            startTimeMs: 5000,
            words: 'The legends and the myths',
            translation: '传说与神话',
          ),
        ],
      );
    await pumpEventQueue();
  }

  void configure({
    BluetoothLyricsMode mode = BluetoothLyricsMode.car,
    bool translation = false,
    List<String> extra = const [],
    bool flyme = false,
    bool live = false,
  }) => controls().configure(
    mode: mode,
    withTranslation: translation,
    extraDevices: extra,
    flymeStatusBar: flyme,
    liveLyrics: live,
    liveLyricsChannelName: '实时歌词',
  );

  tearDown(() {
    created?.dispose();
    created = null;
  });

  test(
    'a discovery feed clip goes to the car as it is, without lyrics',
    () async {
      await setUpControls();
      configure();
      bridge.devicesController.add([_car]);
      await controls().setTrack(_clip);
      await controls().setPlayback(_playing(const Duration(seconds: 2)));
      await pumpEventQueue();
      expect(inner.tracks.last, same(_clip));
    },
  );

  for (final keeps in [false, true]) {
    test(
      'live lyrics ${keeps ? 'keep the song' : 'go away'} during a clip',
      () async {
        await setUpControls(live: LiveLyricsStatus.ready);
        bridge.keepsLiveLyrics = keeps;
        configure(mode: BluetoothLyricsMode.off, live: true);
        await controls().setTrack(_track);
        await controls().setPlayback(_playing(const Duration(seconds: 2)));
        await pumpEventQueue();
        expect(bridge.lives.last?.trackId, _track.id);
        await controls().setTrack(_clip);
        await controls().setPlayback(_playing(Duration.zero));
        await pumpEventQueue();
        expect(bridge.lives.last?.trackId, keeps ? _track.id : null);
      },
    );
  }

  test(
    'car device: title becomes the current lyric, artist "song - artist"',
    () async {
      await setUpControls();
      configure();
      bridge.devicesController.add([_car]);
      await controls().setTrack(_track);
      await controls().setPlayback(_playing(const Duration(seconds: 2)));
      await pumpEventQueue();

      final last = inner.tracks.last!;
      expect(last.title, "I've been reading books of old");
      expect(
        last.artist,
        'Something Just Like This - The Chainsmokers, Coldplay',
      );
      expect(last.album, last.artist);
    },
  );

  test('translation is appended when enabled', () async {
    await setUpControls();
    configure(translation: true);
    bridge.devicesController.add([_car]);
    await controls().setTrack(_track);
    await controls().setPlayback(_playing(const Duration(seconds: 6)));
    await pumpEventQueue();

    expect(inner.tracks.last!.title, 'The legends and the myths / 传说与神话');
  });

  test(
    'non-car device keeps original metadata unless added manually',
    () async {
      await setUpControls();
      configure();
      bridge.devicesController.add([_buds]);
      await controls().setTrack(_track);
      await controls().setPlayback(_playing(const Duration(seconds: 2)));
      await pumpEventQueue();
      expect(inner.tracks.last!.title, _track.title);

      configure(extra: const ['BB']);
      await pumpEventQueue();
      expect(inner.tracks.last!.title, "I've been reading books of old");
    },
  );

  test('disconnecting restores the original metadata', () async {
    await setUpControls();
    configure(mode: BluetoothLyricsMode.all);
    bridge.devicesController.add([_buds]);
    await controls().setTrack(_track);
    await controls().setPlayback(_playing(const Duration(seconds: 2)));
    await pumpEventQueue();
    expect(inner.tracks.last!.title, isNot(_track.title));

    bridge.devicesController.add(const []);
    await pumpEventQueue();
    expect(inner.tracks.last!.title, _track.title);
    expect(inner.tracks.last!.artist, _track.artist);
  });

  test('intro (before the first line) keeps the song title', () async {
    await setUpControls();
    configure();
    bridge.devicesController.add([_car]);
    await controls().setTrack(_track);
    await controls().setPlayback(_playing(Duration.zero));
    await pumpEventQueue();
    expect(inner.tracks.last!.title, _track.title);
  });

  test('clearing the track is forwarded', () async {
    await setUpControls();
    configure(mode: BluetoothLyricsMode.off);
    await controls().setTrack(_track);
    await controls().setTrack(null);
    expect(inner.tracks.last, isNull);
  });

  test(
    'Flyme ticker follows the line while playing and clears on pause',
    () async {
      await setUpControls(flyme: true);
      configure(mode: BluetoothLyricsMode.off, flyme: true);
      await controls().setTrack(_track);
      await controls().setPlayback(_playing(const Duration(seconds: 2)));
      await pumpEventQueue();
      expect(bridge.tickers.last, "I've been reading books of old");

      await controls().setPlayback(
        const MediaPlaybackInfo(
          playing: false,
          buffering: false,
          position: Duration(seconds: 2),
          canNext: true,
          canPrevious: true,
        ),
      );
      await pumpEventQueue();
      expect(bridge.tickers.last, isNull);
    },
  );

  test('Flyme ticker is never written on other systems', () async {
    await setUpControls();
    configure(mode: BluetoothLyricsMode.off, flyme: true);
    await controls().setTrack(_track);
    await controls().setPlayback(_playing(const Duration(seconds: 2)));
    await pumpEventQueue();
    expect(bridge.tickers, isEmpty);
  });

  group('live lyrics', () {
    const paused = MediaPlaybackInfo(
      playing: false,
      buffering: false,
      position: Duration(seconds: 2),
      canNext: true,
      canPrevious: true,
    );

    test('one notification for the song, gone when paused', () async {
      await setUpControls(live: LiveLyricsStatus.ready);
      configure(mode: BluetoothLyricsMode.off, live: true);
      await controls().setTrack(_track);
      await controls().setPlayback(_playing(Duration.zero));
      await pumpEventQueue();
      expect(bridge.lives.last!.title, _track.title);
      expect(bridge.lives.last!.line, isEmpty);
      expect(bridge.lives.last!.chip, isEmpty);

      await controls().setPlayback(_playing(const Duration(seconds: 6)));
      await pumpEventQueue();
      final shown = bridge.lives.last!;
      expect(shown.line, 'The legends and the myths');
      expect(shown.translation, '传说与神话');
      expect(shown.song, '${_track.title} - ${_track.artist}');
      expect('The legends and the myths', contains(shown.chip));

      final count = bridge.lives.length;
      await controls().setPlayback(_playing(const Duration(seconds: 6)));
      await pumpEventQueue();
      expect(bridge.lives, hasLength(count), reason: '内容没变不重复下发');

      await controls().setPlayback(paused);
      await pumpEventQueue();
      expect(bridge.lives.last, isNull);
    });

    test('off, or blocked by the system: nothing is posted', () async {
      await setUpControls(live: LiveLyricsStatus.blocked);
      configure(mode: BluetoothLyricsMode.off, live: true);
      await controls().setTrack(_track);
      await controls().setPlayback(_playing(const Duration(seconds: 2)));
      await pumpEventQueue();
      expect(bridge.lives, isEmpty);

      // Allowed in system settings in the meantime
      bridge.live = LiveLyricsStatus.ready;
      await controls().recheckLiveLyrics();
      await pumpEventQueue();
      expect(bridge.lives.last!.line, "I've been reading books of old");

      configure(mode: BluetoothLyricsMode.off);
      await pumpEventQueue();
      expect(bridge.lives.last, isNull);
    });

    test('iOS keeps it while paused and for songs without lyrics', () async {
      await setUpControls(live: LiveLyricsStatus.ready);
      bridge.keepsLiveLyrics = true;
      configure(mode: BluetoothLyricsMode.off, live: true);
      await controls().setTrack(_track);
      await controls().setPlayback(_playing(const Duration(seconds: 2)));
      await pumpEventQueue();
      expect(bridge.lives.last!.playing, isTrue);
      expect(bridge.lives.last!.position, const Duration(seconds: 2));

      await controls().setPlayback(paused);
      await pumpEventQueue();
      expect(bridge.lives.last!.playing, isFalse);

      // Moved by hand within the same line: the bar has to follow
      await controls().setPlayback(_playing(const Duration(seconds: 4)));
      await pumpEventQueue();
      expect(bridge.lives.last!.position, const Duration(seconds: 4));

      controls().lyricsLoader = (_) async => const SpotifyLyrics(lines: []);
      await controls().setTrack(_track);
      await pumpEventQueue();
      expect(bridge.lives.last!.line, isEmpty);

      await controls().setTrack(null);
      await pumpEventQueue();
      expect(bridge.lives.last, isNull);
    });

    test('iOS gets the whole song once and moves on by itself', () async {
      await setUpControls(live: LiveLyricsStatus.ready);
      bridge.keepsLiveLyrics = true;
      configure(mode: BluetoothLyricsMode.off, live: true);
      await controls().setTrack(_track);
      await controls().setPlayback(_playing(const Duration(seconds: 2)));
      await pumpEventQueue();
      final sent = bridge.lives.last!;
      expect(sent.lines!.map((l) => (l.startMs, l.text, l.translation)), [
        (1000, "I've been reading books of old", ''),
        (5000, 'The legends and the myths', '传说与神话'),
      ]);
      final pieces = sent.lines!.last.chunks;
      expect(pieces.first.startMs, 5000);
      expect(pieces.map((c) => c.text).join(' '), 'The legends and the myths');
      expect(sent.style, LiveLyrics.defaultStyle);

      final count = bridge.lives.length;
      for (var i = 0; i < 20; i++) {
        now = now.add(const Duration(milliseconds: 250));
        controls().followPosition(
          Duration(milliseconds: 2000 + 250 * (i + 1) - 40),
        );
      }
      await pumpEventQueue();
      expect(bridge.lives, hasLength(count), reason: '换行由系统自己来，不再逐句下发');

      controls().configure(
        mode: BluetoothLyricsMode.off,
        withTranslation: false,
        extraDevices: const [],
        flymeStatusBar: false,
        liveLyrics: true,
        liveLyricsChannelName: '实时歌词',
        liveLyricsStyle: (transparent: true, progress: false),
      );
      await pumpEventQueue();
      expect(bridge.lives.last!.style, (transparent: true, progress: false));
    });

    for (final keeps in [true, false]) {
      test('a song that starts late takes the lyrics with it '
          '(${keeps ? 'iOS' : 'Android'})', () async {
        await setUpControls(live: LiveLyricsStatus.ready);
        bridge.keepsLiveLyrics = keeps;
        configure(mode: BluetoothLyricsMode.off, live: true);
        await controls().setTrack(_track);
        await controls().setPlayback(_playing(const Duration(seconds: 4)));
        await pumpEventQueue();
        // The player says it plays, but is silent for another 1.2 seconds:
        // less than what makes MediaControlsSync send the state again
        final start = now.add(const Duration(milliseconds: 1200));
        for (var i = 0; i < 12; i++) {
          now = now.add(const Duration(milliseconds: 250));
          final played = now.difference(start);
          controls().followPosition(
            const Duration(seconds: 4) +
                (played.isNegative ? Duration.zero : played),
          );
        }
        await pumpEventQueue();
        // 3 seconds later the song is at 5.8 seconds
        if (keeps) {
          final live = bridge.lives.last!;
          final shownNow = live.position + now.difference(live.at);
          expect(shownNow.inMilliseconds, closeTo(5800, 150));
        } else {
          // Stands in for the timer, which runs on the real clock
          controls().lyricsCached(_track.id);
          await pumpEventQueue();
          expect(bridge.lives.last!.line, 'The legends and the myths');
          expect(
            bridge.lives.last!.position.inMilliseconds,
            closeTo(5800, 150),
          );
        }
      });
    }

    test(
      'late reports from the background do not hold the lyrics up',
      () async {
        await setUpControls(live: LiveLyricsStatus.ready);
        bridge.keepsLiveLyrics = true;
        configure(mode: BluetoothLyricsMode.off, live: true);
        await controls().setTrack(_track);
        await controls().setPlayback(_playing(Duration.zero));
        await pumpEventQueue();
        final count = bridge.lives.length;
        for (final late in [30, 900, 20, 700, 800, 60, 40, 600]) {
          now = now.add(const Duration(milliseconds: 250));
          controls().followPosition(
            now.difference(DateTime(2026)) - Duration(milliseconds: late),
          );
        }
        await pumpEventQueue();
        expect(bridge.lives, hasLength(count));
      },
    );

    test('next song without synced lyrics removes it', () async {
      await setUpControls(live: LiveLyricsStatus.ready);
      configure(mode: BluetoothLyricsMode.off, live: true);
      await controls().setTrack(_track);
      await controls().setPlayback(_playing(const Duration(seconds: 2)));
      await pumpEventQueue();

      final lyrics = Completer<SpotifyLyrics>();
      controls().lyricsLoader = (_) => lyrics.future;
      await controls().setTrack(
        const MediaTrackInfo(
          id: 't2',
          title: 'Next',
          artist: '',
          album: '',
          artUrl: '',
          duration: Duration(minutes: 3),
        ),
      );
      await pumpEventQueue();
      expect(bridge.lives.last!.title, 'Next', reason: '等歌词时先显示歌名');
      lyrics.complete(const SpotifyLyrics(lines: []));
      await pumpEventQueue();
      expect(bridge.lives.last, isNull);
    });
  });

  group('LyricChunks', () {
    test('word timings: cut at words, each piece starts when it is sung', () {
      const line = LyricLine(
        startTimeMs: 1000,
        words: '我曾经跨过山和大海',
        wordTimings: [
          LyricWord(startTimeMs: 1000, endTimeMs: 1300, text: '我'),
          LyricWord(startTimeMs: 1300, endTimeMs: 1600, text: '曾'),
          LyricWord(startTimeMs: 1600, endTimeMs: 1900, text: '经'),
          LyricWord(startTimeMs: 1900, endTimeMs: 2200, text: '跨'),
          LyricWord(startTimeMs: 2200, endTimeMs: 2500, text: '过'),
          LyricWord(startTimeMs: 2500, endTimeMs: 2800, text: '山'),
          LyricWord(startTimeMs: 2800, endTimeMs: 3100, text: '和'),
          LyricWord(startTimeMs: 3100, endTimeMs: 3400, text: '大'),
          LyricWord(startTimeMs: 3400, endTimeMs: 3700, text: '海'),
        ],
      );
      expect(LyricChunks.split(line), [
        (startMs: 1000, text: '我曾经跨过'),
        (startMs: 2500, text: '山和大海'),
      ]);
    });

    test(
      'a piece never holds the end of one phrase and the start of the next',
      () {
        List<String> cut(String words) => [
          for (final chunk in LyricChunks.split(
            LyricLine(startTimeMs: 0, words: words),
            endMs: 9000,
          ))
            chunk.text,
        ];
        expect(cut('故事的小黄花 从出生那年就飘着'), ['故事的', '小黄花', '从出生那', '年就飘着']);
        expect(cut('消失的下雨天 我好想再淋一遍'), ['消失的', '下雨天', '我好想再', '淋一遍']);
        expect(cut('看不见 你'), ['看不见 你']);
        expect(cut('Re So So Si Do Si La'), ['Re So So', 'Si Do Si', 'La']);
        expect(cut('Supercalifragilistic day'), [
          'Supercalifragilistic',
          'day',
        ]);
        expect(cut(''), isEmpty);
      },
    );

    test('no word timings: whole words, spread over the line', () {
      const line = LyricLine(startTimeMs: 0, words: 'Hello darkness my friend');
      final chunks = LyricChunks.split(line, endMs: 3000);
      expect(chunks.map((c) => c.text).join(' '), 'Hello darkness my friend');
      expect(chunks.first.startMs, 0);
      expect(chunks.last.startMs, lessThan(3000));
      for (var i = 1; i < chunks.length; i++) {
        expect(
          chunks[i].startMs - chunks[i - 1].startMs,
          greaterThanOrEqualTo(LyricChunks.minDurationMs),
        );
      }
    });

    test('fast words are not cut faster than the system accepts', () {
      final line = LyricLine(
        startTimeMs: 0,
        words: List.filled(20, '快').join(),
        wordTimings: [
          for (var i = 0; i < 20; i++)
            LyricWord(startTimeMs: i * 50, endTimeMs: i * 50 + 50, text: '快'),
        ],
      );
      final chunks = LyricChunks.split(line);
      expect(chunks.map((c) => c.startMs), [0, 500]);
      expect(chunks.map((c) => c.text.length), [5, 5]);
    });
  });

  test('preferences round-trip the new fields', () {
    const prefs = AppPreferences(
      bluetoothLyrics: BluetoothLyricsMode.all,
      bluetoothLyricsTranslation: true,
      bluetoothLyricsDevices: ['AA'],
      flymeStatusBarLyrics: true,
      audioOutputDevice: 'wasapi/{x}',
    );
    expect(AppPreferences.decode(prefs.encode()), prefs);
  });

  group('AudioOutputService', () {
    test(
      'missing saved device: default for now, preference kept, restored when back',
      () async {
        final backend = _Outputs([const AudioOutputDevice('a', 'Speakers')]);
        String? saved;
        final service = AudioOutputService(
          backend,
          initial: 'usb',
          onSelected: (id) => saved = id,
        );
        await service.refresh();
        expect(service.selected, '');
        expect(saved, isNull, reason: '设备暂时不在不应改写用户偏好');
        expect(backend.selected.last, '');

        backend.devices.add(const AudioOutputDevice('usb', 'USB DAC'));
        await service.refresh();
        expect(service.selected, 'usb');
        expect(backend.selected.last, 'usb');
      },
    );

    test('select applies and persists', () async {
      final backend = _Outputs([const AudioOutputDevice('a', 'Speakers')]);
      String? saved;
      final service = AudioOutputService(
        backend,
        onSelected: (id) => saved = id,
      );
      await service.select('a');
      expect(backend.selected, ['a']);
      expect(saved, 'a');
    });
  });
}

class _Outputs implements AudioOutputBackend {
  _Outputs(List<AudioOutputDevice> devices) : devices = [...devices];

  final List<AudioOutputDevice> devices;
  final selected = <String>[];

  @override
  Future<List<AudioOutputDevice>> list() async => devices;
  @override
  Future<void> select(String id) async => selected.add(id);
}
