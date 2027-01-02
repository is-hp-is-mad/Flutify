import 'dart:async';
import 'dart:typed_data';

import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/lyrics.dart';
import 'package:flutify_app/models/lyrics_query.dart';
import 'package:flutify_app/services/media_controls/multi_media_controls.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_channel.dart';
import 'package:flutify_app/services/taskbar_lyrics/taskbar_lyrics_controls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// In-memory native side that records every call.
class _FakePlatform implements TaskbarLyricsPlatform {
  final List<String> calls = [];
  String? lastArtist;
  final StreamController<TaskbarLyricsEvent> controller =
      StreamController.broadcast();
  List<LyricLine>? lyrics;

  @override
  Stream<TaskbarLyricsEvent> get events => controller.stream;

  @override
  Future<void> setEnabled(bool enabled) async => calls.add('enabled:$enabled');

  @override
  Future<void> setStyle(TaskbarLyricsStyle style) async =>
      calls.add('style:${style.mode.name}');

  @override
  Future<void> setTrack(({String title, String artist})? track) async {
    lastArtist = track?.artist;
    calls.add('track:${track?.title}');
  }

  @override
  Future<void> setArt(Uint8List? bytes) async =>
      calls.add('art:${bytes?.length}');

  @override
  Future<void> setLyrics(List<LyricLine>? lines) async {
    lyrics = lines;
    calls.add('lyrics:${lines?.length}');
  }

  @override
  Future<void> setPlayback({
    required bool playing,
    required Duration position,
    bool muteButton = false,
    bool muted = false,
  }) async => calls.add(
    muteButton ? 'playback:$playing:mute=$muted' : 'playback:$playing',
  );
}

/// System media controls side that only records calls (tests
/// MultiMediaControls).
class _RecordingControls implements SystemMediaControls {
  final StreamController<MediaControlEvent> controller =
      StreamController.broadcast();
  final List<String> calls = [];
  bool disposed = false;
  final bool periodic;

  _RecordingControls({this.periodic = false});

  @override
  Stream<MediaControlEvent> get events => controller.stream;

  @override
  bool get needsPeriodicTimeline => periodic;

  @override
  Future<void> setTrack(MediaTrackInfo? track) async =>
      calls.add('track:${track?.id}');

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async =>
      calls.add('playback:${info.playing}');

  @override
  void dispose() => disposed = true;
}

void main() {
  const track = MediaTrackInfo(
    id: 'id1',
    title: 'Song',
    artist: 'Singer',
    album: 'Album',
    artUrl: 'https://example.invalid/art.jpg',
    duration: Duration(minutes: 3),
  );
  const style = TaskbarLyricsStyle(mode: TaskbarLyricsColor.accent);
  const syncedLyrics = SpotifyLyrics(
    lines: [
      LyricLine(startTimeMs: 0, words: 'a'),
      LyricLine(startTimeMs: 1000, words: 'b'),
    ],
  );

  late _FakePlatform platform;
  late TaskbarLyricsControls controls;
  late List<LyricsQuery> loaded;
  late List<LyricsQuery> reloaded;
  var result = syncedLyrics;

  setUp(() {
    platform = _FakePlatform();
    loaded = [];
    reloaded = [];
    result = syncedLyrics;
    controls =
        TaskbarLyricsControls(
            platform,
            client: MockClient(
              (_) async => http.Response.bytes([1, 2, 3], 200),
            ),
          )
          ..lyricsLoader = (q) async {
            loaded.add(q);
            return result;
          }
          ..lyricsReloader = (q) async {
            reloaded.add(q);
            return result;
          };
  });

  tearDown(() => controls.dispose());

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('关闭时不向原生推送曲目', () async {
    await controls.setTrack(track);
    await controls.setPlayback(
      const MediaPlaybackInfo(
        playing: true,
        buffering: false,
        position: Duration.zero,
        canNext: true,
        canPrevious: true,
      ),
    );
    expect(platform.calls, isEmpty);
    expect(loaded, isEmpty);
  });

  test('开启后补推样式、曲目、封面、同步歌词与进度', () async {
    await controls.setTrack(track);
    await controls.setPlayback(
      const MediaPlaybackInfo(
        playing: true,
        buffering: false,
        position: Duration.zero,
        canNext: true,
        canPrevious: true,
      ),
    );
    controls.configure(enabled: true, style: style);
    await settle();
    await settle();

    expect(platform.calls.first, 'enabled:true');
    expect(
      platform.calls,
      containsAllInOrder(['style:accent', 'track:Song', 'lyrics:null']),
    );
    expect(platform.calls, contains('art:3'));
    expect(platform.calls, contains('lyrics:2'));
    expect(platform.calls.last, 'playback:true');
    expect(loaded.single.trackId, 'id1');
    expect(loaded.single.durationMs, 180000);
  });

  test('未同步歌词不推给原生（显示控制条）', () async {
    result = const SpotifyLyrics(
      syncType: 'UNSYNCED',
      lines: [LyricLine(startTimeMs: 0, words: 'x')],
    );
    controls.configure(enabled: true, style: style);
    await controls.setTrack(track);
    await settle();
    expect(platform.lyrics, isNull);
  });

  test('样式不变时不重复推送', () async {
    controls.configure(enabled: true, style: style);
    await settle();
    platform.calls.clear();
    controls.configure(enabled: true, style: style);
    expect(platform.calls, isEmpty);
    controls.configure(
      enabled: true,
      style: const TaskbarLyricsStyle(opacity: 50),
    );
    expect(platform.calls, ['style:auto']);
  });

  test('粒子设置随样式一起发给原生端', () {
    const particles = LyricsParticles(
      density: 70,
      kind: LyricsParticleKind.petals,
    );
    const with70 = TaskbarLyricsStyle(particles: particles);
    expect(with70, isNot(const TaskbarLyricsStyle()));
    expect(with70.toMap(), containsPair('particleDensity', 70));
    expect(with70.toMap(), containsPair('particleKind', 'petals'));
    expect(
      const TaskbarLyricsStyle().toMap(),
      containsPair('particleDensity', 0),
    );
  });

  test('左右位置随样式一起发给原生端', () {
    const moved = TaskbarLyricsStyle(offset: -20);
    expect(moved, isNot(const TaskbarLyricsStyle()));
    expect(moved.toMap(), containsPair('offset', -20));
    expect(const TaskbarLyricsStyle().toMap(), containsPair('offset', 0));
  });

  test('原生事件：按键转成媒体事件，菜单走回调 / 重新获取', () async {
    var opened = 0, disabled = 0;
    controls.onOpen = () => opened++;
    controls.onDisable = () => disabled++;
    controls.configure(enabled: true, style: style);
    await controls.setTrack(track);
    final events = <MediaControlEvent>[];
    final sub = controls.events.listen(events.add);

    platform.controller
      ..add(TaskbarLyricsEvent.toggle)
      ..add(TaskbarLyricsEvent.next)
      ..add(TaskbarLyricsEvent.open)
      ..add(TaskbarLyricsEvent.disable)
      ..add(TaskbarLyricsEvent.refetch);
    await settle();
    await settle();

    expect(events.map((e) => (e as MediaButtonEvent).button), [
      MediaButton.toggle,
      MediaButton.next,
    ]);
    expect((opened, disabled), (1, 1));
    expect(reloaded.single.title, 'Song');
    await sub.cancel();
  });

  test('切歌后丢弃上一首迟到的歌词', () async {
    final slow = Completer<SpotifyLyrics>();
    controls.lyricsLoader = (q) =>
        q.trackId == 'id1' ? slow.future : Future.value(syncedLyrics);
    controls.configure(enabled: true, style: style);
    await settle();
    unawaited(controls.setTrack(track));
    await settle();
    await controls.setTrack(
      const MediaTrackInfo(
        id: 'id2',
        title: 'Next',
        artist: '',
        album: '',
        artUrl: '',
        duration: Duration.zero,
      ),
    );
    platform.calls.clear();
    slow.complete(
      const SpotifyLyrics(lines: [LyricLine(startTimeMs: 0, words: 'stale')]),
    );
    await settle();
    expect(platform.calls, isNot(contains('lyrics:1')));
  });

  test('下一首的封面还在下载时同一首再推一次，不会补上上一首的封面（#148）', () async {
    final slowB = Completer<http.Response>();
    final requests = <String>[];
    final art = TaskbarLyricsControls(
      platform,
      client: MockClient((req) {
        requests.add(req.url.path);
        return req.url.path == '/b.jpg'
            ? slowB.future
            : Future.value(http.Response.bytes([1, 2, 3], 200));
      }),
    )..lyricsLoader = (_) async => syncedLyrics;
    addTearDown(art.dispose);
    art.configure(enabled: true, style: style);
    await art.setTrack(track);
    await settle();
    expect(platform.calls, contains('art:3'));

    const next = MediaTrackInfo(
      id: 'id2',
      title: 'Next',
      artist: 'Singer',
      album: 'Album',
      artUrl: 'https://example.invalid/b.jpg',
      duration: Duration.zero,
    );
    platform.calls.clear();
    unawaited(art.setTrack(next));
    await settle();
    // Duration arrives once the next track has loaded: same track, same cover
    unawaited(
      art.setTrack(
        const MediaTrackInfo(
          id: 'id2',
          title: 'Next',
          artist: 'Singer',
          album: 'Album',
          artUrl: 'https://example.invalid/b.jpg',
          duration: Duration(minutes: 4),
        ),
      ),
    );
    await settle();
    expect(platform.calls, isNot(contains('art:3')));

    slowB.complete(http.Response.bytes([1, 2, 3, 4, 5], 200));
    await settle();
    await settle();
    expect(platform.calls.where((c) => c.startsWith('art:')), ['art:5']);
    expect(requests.where((p) => p == '/b.jpg'), hasLength(1));
  });

  test('封面下载失败不留缓存，同一首再推时重新下载', () async {
    var fail = true;
    var hits = 0;
    final art = TaskbarLyricsControls(
      platform,
      client: MockClient((_) async {
        hits++;
        return fail
            ? http.Response('', 503)
            : http.Response.bytes([1, 2, 3], 200);
      }),
    )..lyricsLoader = (_) async => syncedLyrics;
    addTearDown(art.dispose);
    art.configure(enabled: true, style: style);
    await art.setTrack(track);
    await settle();
    expect(platform.calls, contains('art:null'));
    fail = false;
    platform.calls.clear();
    await art.setTrack(track);
    await settle();
    expect(hits, 2);
    expect(platform.calls, contains('art:3'));
  });

  group('没取到歌词时补推', () {
    late TaskbarLyricsControls retrying;
    late List<SpotifyLyrics> answers;

    setUp(() {
      answers = [const SpotifyLyrics(lines: []), syncedLyrics];
      retrying =
          TaskbarLyricsControls(
              platform,
              client: MockClient((_) async => http.Response('', 404)),
              retryDelays: const [Duration(milliseconds: 20)],
            )
            ..lyricsLoader = (_) async =>
                answers.length > 1 ? answers.removeAt(0) : answers.first;
    });

    tearDown(() => retrying.dispose());

    test('第一次没取到，按间隔重试后补上', () async {
      await retrying.setTrack(track);
      retrying.configure(enabled: true, style: style);
      await settle();
      await settle();
      expect(platform.lyrics, isNull);
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(platform.lyrics, hasLength(2));
    });

    test('App 内取到同一首的歌词时立即补上；别的歌不理会', () async {
      await retrying.setTrack(track);
      retrying.configure(enabled: true, style: style);
      await settle();
      await settle();
      retrying.lyricsCached('other');
      await settle();
      expect(platform.lyrics, isNull);
      retrying.lyricsCached('id1');
      await settle();
      expect(platform.lyrics, hasLength(2));
    });
  });

  group('双语开关', () {
    test('切换界面语言时不显示其他语言或相反中文字体的译文', () async {
      result = const SpotifyLyrics(
        lines: [LyricLine(startTimeMs: 0, words: 'wind', translation: '这里有风')],
      );
      await controls.setTrack(track);
      controls.configure(enabled: true, style: style, locale: 'zh-Hans');
      await settle();
      await settle();
      expect(platform.lyrics?.single.translation, '这里有风');
      for (final locale in ['zh-Hant', 'ja', 'en']) {
        controls.configure(enabled: true, style: style, locale: locale);
        await settle();
        expect(platform.lyrics?.single.translation, '');
      }
      controls.configure(enabled: true, style: style, locale: 'zh-Hans');
      await settle();
      expect(platform.lyrics?.single.translation, '这里有风');
      expect(loaded, hasLength(1));
    });

    const translated = SpotifyLyrics(
      lines: [
        LyricLine(startTimeMs: 0, words: 'a', translation: '甲'),
        LyricLine(startTimeMs: 1000, words: 'b', translation: '乙'),
      ],
    );

    test('打开时重新取当前曲目的歌词（关闭期间取到的没有译文），取到前原文照常显示', () async {
      await controls.setTrack(track);
      controls.configure(enabled: true, style: style, bilingual: false);
      await settle();
      await settle();
      expect(loaded, hasLength(1));
      expect(platform.lyrics?.map((l) => l.translation), ['', '']);

      // Turning on bilingual makes SpotifyProvider invalidate the lyrics in
      // memory: the refetched lyrics include the NetEase translation
      final reload = Completer<SpotifyLyrics>();
      controls.lyricsLoader = (q) {
        loaded.add(q);
        return reload.future;
      };
      platform.calls.clear();
      controls.configure(enabled: true, style: style, bilingual: true);
      await settle();
      expect(loaded, hasLength(2));
      expect(loaded.last.trackId, 'id1');
      expect(
        platform.calls,
        isNot(contains('lyrics:null')),
        reason: '新歌词到之前不清掉原文',
      );

      reload.complete(translated);
      await settle();
      expect(platform.lyrics?.map((l) => l.translation), ['甲', '乙']);
    });

    test('关上时剥掉译文重推已取到的歌词，不重新取', () async {
      result = translated;
      await controls.setTrack(track);
      controls.configure(enabled: true, style: style, bilingual: true);
      await settle();
      await settle();
      expect(platform.lyrics?.map((l) => l.translation), ['甲', '乙']);

      controls.configure(enabled: true, style: style, bilingual: false);
      await settle();
      expect(loaded, hasLength(1));
      expect(platform.lyrics?.map((l) => l.words), ['a', 'b']);
      expect(platform.lyrics?.map((l) => l.translation), ['', '']);
    });

    test('任务栏歌词没开时切换双语不取歌词', () async {
      await controls.setTrack(track);
      controls.configure(enabled: false, style: style, bilingual: false);
      controls.configure(enabled: false, style: style, bilingual: true);
      await settle();
      expect(loaded, isEmpty);
      expect(platform.calls, isEmpty);
    });
  });

  group('MultiMediaControls', () {
    test('状态推给每一端，事件合并，dispose 级联', () async {
      final a = _RecordingControls(), b = _RecordingControls(periodic: true);
      final multi = MultiMediaControls([a, b]);
      expect(multi.needsPeriodicTimeline, isTrue);

      await multi.setTrack(track);
      expect(a.calls, ['track:id1']);
      expect(b.calls, ['track:id1']);

      final events = <MediaControlEvent>[];
      final sub = multi.events.listen(events.add);
      a.controller.add(const MediaButtonEvent(MediaButton.next));
      b.controller.add(const MediaButtonEvent(MediaButton.previous));
      await settle();
      expect(events, hasLength(2));

      await sub.cancel();
      multi.dispose();
      expect(a.disposed && b.disposed, isTrue);
    });
  });

  group('发现流试听', () {
    test('显示试听与来源标注、不取歌词，中间是静音键，结束后恢复主播放', () async {
      const clip = MediaTrackInfo(
        id: 'watch-feed:1',
        title: 'Seve',
        artist: '发现流 · Tez Cadey',
        album: '',
        artUrl: 'https://example.invalid/clip.jpg',
        duration: Duration.zero,
        preview: true,
      );
      MediaPlaybackInfo sound({required bool muted}) => MediaPlaybackInfo(
        playing: !muted,
        buffering: false,
        position: const Duration(seconds: 3),
        canNext: true,
        canPrevious: false,
        muted: muted,
      );
      await controls.setTrack(track);
      controls.configure(enabled: true, style: style);
      await settle();
      await settle();
      platform.calls.clear();
      loaded.clear();

      await controls.setTrack(clip);
      await controls.setPlayback(sound(muted: false));
      await settle();
      expect(platform.calls, [
        'track:Seve',
        'lyrics:null',
        'art:3',
        'playback:true:mute=false',
      ]);
      expect(platform.lastArtist, '发现流 · Tez Cadey');
      platform.calls.clear();

      // Its length became known, and someone asks for lyrics
      await controls.setTrack(
        MediaTrackInfo(
          id: clip.id,
          title: clip.title,
          artist: clip.artist,
          album: clip.album,
          artUrl: clip.artUrl,
          duration: const Duration(seconds: 30),
          preview: true,
        ),
      );
      platform.controller.add(TaskbarLyricsEvent.refetch);
      controls
        ..lyricsSourceReady()
        ..configure(enabled: true, style: style, bilingual: false)
        ..configure(enabled: true, style: style);
      await settle();
      expect(platform.calls, isEmpty);
      expect(loaded, isEmpty);
      expect(reloaded, isEmpty);

      await controls.setPlayback(sound(muted: true));
      expect(platform.calls, ['playback:true:mute=true']);

      // Turned off and on again in the middle of a clip
      controls
        ..configure(enabled: false, style: style)
        ..configure(enabled: true, style: style);
      await settle();
      await settle();
      expect(platform.calls.last, 'playback:true:mute=true');

      final events = <MediaControlEvent>[];
      final sub = controls.events.listen(events.add);
      platform.controller.add(TaskbarLyricsEvent.toggle);
      await settle();
      expect(events, hasLength(1), reason: '和系统媒体卡片走同一条路');
      await sub.cancel();

      platform.calls.clear();
      await controls.setTrack(track);
      await settle();
      expect(platform.calls, contains('track:Song'));
      expect(platform.lastArtist, 'Singer');
      expect(platform.lyrics, hasLength(2));
    });
  });

  group('逐字扫光', () {
    const syllable = SpotifyLyrics(
      syncType: 'SYLLABLE_SYNCED',
      lines: [
        LyricLine(
          startTimeMs: 0,
          endTimeMs: 1200,
          words: 'Hello world',
          translation: '你好世界',
          wordTimings: [
            LyricWord(startTimeMs: 0, endTimeMs: 400, text: 'Hello'),
            LyricWord(
              startTimeMs: 400,
              endTimeMs: 400,
              text: ' ',
              isWhitespace: true,
            ),
            LyricWord(startTimeMs: 450, endTimeMs: 1200, text: 'world'),
          ],
          backgroundWords: [
            LyricWord(startTimeMs: 500, endTimeMs: 900, text: 'ooh'),
          ],
          backgroundText: 'ooh',
        ),
        LyricLine(startTimeMs: 2000, words: '间奏'),
      ],
    );

    Future<void> start({required bool karaoke}) async {
      result = syllable;
      await controls.setTrack(track);
      controls.configure(enabled: true, style: style, karaoke: karaoke);
      await settle();
      await settle();
    }

    test('开着逐字扫光且歌词是逐字同步：连同逐字时间轴推给原生，译文照旧', () async {
      await start(karaoke: true);
      final lines = platform.lyrics!;
      expect(lines.first.wordTimings, hasLength(3));
      expect(lines.first.translation, '你好世界');
      final encoded = encodeTaskbarLyrics(lines);
      expect(encoded['wordIndex'], [0, 2, 2]);
      expect(encoded['wordData'], [0, 400, 0, 5, 450, 1200, 6, 11]);
    });

    test('逐字扫光关着：剥掉逐字时间轴，只推逐行（编码里没有逐字键）', () async {
      await start(karaoke: false);
      final lines = platform.lyrics!;
      expect(lines.every((l) => l.wordTimings.isEmpty), isTrue);
      expect(lines.first.translation, '你好世界');
      final encoded = encodeTaskbarLyrics(lines);
      expect(encoded.containsKey('wordIndex'), isFalse);
      expect(encoded.containsKey('wordData'), isFalse);
    });

    test('切换逐字扫光时重推已取到的歌词，不重新取', () async {
      await start(karaoke: false);
      controls.configure(enabled: true, style: style, karaoke: true);
      await settle();
      expect(platform.lyrics!.first.wordTimings, hasLength(3));
      controls.configure(enabled: true, style: style, karaoke: false);
      await settle();
      expect(platform.lyrics!.first.wordTimings, isEmpty);
      expect(loaded, hasLength(1));
    });

    test('逐行同步的歌词即使行里带词也不扫光（与 App 内逐字视图的判定一致）', () async {
      result = SpotifyLyrics(lines: syllable.lines);
      await controls.setTrack(track);
      controls.configure(enabled: true, style: style, karaoke: true);
      await settle();
      await settle();
      expect(platform.lyrics!.first.wordTimings, isEmpty);
    });
  });

  group('encodeTaskbarLyrics', () {
    test('没有逐字时间轴时与原来的逐行编码一致', () {
      final encoded = encodeTaskbarLyrics(const [
        LyricLine(startTimeMs: 0, words: 'a', translation: '甲'),
        LyricLine(startTimeMs: 1500, words: 'b'),
      ]);
      expect(encoded.keys, unorderedEquals(['times', 'texts', 'texts2']));
      expect(encoded['times'], isA<Int32List>());
      expect(encoded['times'], [0, 1500]);
      expect(encoded['texts'], ['a', 'b']);
      expect(encoded['texts2'], ['甲', '']);
    });

    test('逐字行与逐行行混排：wordIndex 为前缀和，下标为 UTF-16 偏移', () {
      final encoded = encodeTaskbarLyrics(const [
        LyricLine(startTimeMs: 0, words: '前奏'),
        LyricLine(
          startTimeMs: 1000,
          words: '你好，世界',
          wordTimings: [
            LyricWord(startTimeMs: 1000, endTimeMs: 1300, text: '你好'),
            LyricWord(startTimeMs: 1300, endTimeMs: 1300, text: '，'),
            LyricWord(startTimeMs: 1400, endTimeMs: 2000, text: '世界'),
          ],
        ),
        LyricLine(
          startTimeMs: 3000,
          words: '😀 la',
          wordTimings: [
            LyricWord(startTimeMs: 3000, endTimeMs: 3200, text: '😀'),
            LyricWord(startTimeMs: 3200, endTimeMs: 3500, text: ' la '),
          ],
        ),
      ]);
      expect(encoded['wordIndex'], isA<Int32List>());
      expect(encoded['wordIndex'], [0, 0, 3, 5]);
      expect(encoded['wordData'], isA<Int32List>());
      expect(encoded['wordData'], [
        // `你好，世界`
        1000, 1300, 0, 2, //
        1300, 1300, 2, 3, //
        1400, 2000, 3, 5, //
        // 😀 takes two UTF-16 code units; ' la ' is located after trimming
        // surrounding whitespace
        3000, 3200, 0, 2, //
        3200, 3500, 3, 5, //
      ]);
    });

    test('空词 / 纯空白词不下发；结束早于开始时夹到开始', () {
      final encoded = encodeTaskbarLyrics(const [
        LyricLine(
          startTimeMs: 0,
          words: 'go go',
          wordTimings: [
            LyricWord(startTimeMs: 0, endTimeMs: 100, text: ''),
            LyricWord(startTimeMs: 0, endTimeMs: 200, text: 'go'),
            LyricWord(startTimeMs: 200, endTimeMs: 200, text: '  '),
            LyricWord(startTimeMs: 300, endTimeMs: 250, text: 'go'),
          ],
        ),
      ]);
      expect(encoded['wordIndex'], [0, 2]);
      // The second go is searched after the first, so it doesn't land on index 0
      // again
      expect(encoded['wordData'], [0, 200, 0, 2, 300, 300, 3, 5]);
    });

    test('有词在原文里找不到时整行退回逐行，别的行不受影响', () {
      final encoded = encodeTaskbarLyrics(const [
        LyricLine(
          startTimeMs: 0,
          words: 'abc',
          wordTimings: [
            LyricWord(startTimeMs: 0, endTimeMs: 100, text: 'a'),
            LyricWord(startTimeMs: 100, endTimeMs: 200, text: 'x'),
          ],
        ),
        LyricLine(
          startTimeMs: 1000,
          words: 'de',
          wordTimings: [
            LyricWord(startTimeMs: 1000, endTimeMs: 1100, text: 'de'),
          ],
        ),
        LyricLine(
          startTimeMs: 2000,
          words: '',
          wordTimings: [
            LyricWord(startTimeMs: 2000, endTimeMs: 2100, text: 'f'),
          ],
        ),
      ]);
      expect(encoded['wordIndex'], [0, 0, 1, 1]);
      expect(encoded['wordData'], [1000, 1100, 0, 2]);
      expect(encoded['texts'], ['abc', 'de', '']);
    });
  });
}
