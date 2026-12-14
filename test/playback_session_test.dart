import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/playback_session.dart';
import 'package:flutify_app/models/playback_state.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/playback_session_store.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_track_audio_source.dart';
import 'fixtures/sample_catalog.dart';

void main() {
  const a = SampleCatalog.track1;
  const b = SampleCatalog.track2;
  const c = SampleCatalog.track3;
  const x = SampleCatalog.track4;
  const ctx = PlaybackContext.playlist('Test', uri: 'spotify:playlist:test');

  late StorageService storage;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
  });

  PlaybackProvider create(
    PlaybackSessionStore store, {
    FakeAudioPlayerService? audio,
    FakeTrackAudioSource? loader,
  }) {
    return PlaybackProvider(
      audio ?? FakeAudioPlayerService(),
      storage.playback,
      random: Random(1),
      audioLoader: loader ?? FakeTrackAudioSource(),
      sessionStore: store,
    );
  }

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  test('从队列插播的歌重启后顶栏仍是「队列」，不冒充搜索结果', () async {
    const search = PlaybackContext.search('this is the one');
    final store = MemoryPlaybackSessionStore();
    final first = create(store);
    await first.playTrack(a, contextQueue: [a, b, c], context: search);
    first.playNext(x);
    await first.nextTrack();
    expect(first.currentTrack?.id, x.id);
    expect(first.displayContext.kind, PlaybackContextKind.queue);
    await settle();
    first.dispose();

    final restored = create(store);
    expect(restored.currentTrack?.id, x.id);
    expect(restored.playbackContext, search, reason: '真实上下文仍保留，队列放完后回到搜索结果');
    expect(restored.displayContext.kind, PlaybackContextKind.queue);
    restored.dispose();
  });

  test('旧会话没有队列标记：当前曲目不在上下文当前位置时显示歌曲本身', () async {
    const search = PlaybackContext.search('this is the one');
    final store = MemoryPlaybackSessionStore();
    unawaited(
      store.write(
        PlaybackSession(
          tracks: const [a, b, c],
          index: 0,
          current: x,
          context: search,
        ),
      ),
    );
    final restored = create(store);
    expect(restored.currentTrack?.id, x.id);
    expect(restored.displayContext.kind, PlaybackContextKind.track);
    expect(restored.displayContext.name, x.name);
    restored.dispose();
  });

  test('播放、排队、随机 / 循环后重启：曲目、队列、进度、来源都还原', () async {
    final store = MemoryPlaybackSessionStore();
    final first = create(store);
    await first.playTrack(b, contextQueue: [a, b, c], context: ctx);
    first.addToQueue(x);
    unawaited(first.cycleRepeatMode());
    await first.seekTo(const Duration(seconds: 42));
    await settle();
    first.dispose();

    final audio = FakeAudioPlayerService();
    final restored = create(store, audio: audio);
    expect(restored.currentTrack?.id, b.id);
    expect(restored.isPlaying, isFalse);
    expect(restored.position, const Duration(seconds: 42));
    expect(restored.playbackContext.uri, ctx.uri);
    expect(restored.repeatMode, SpotifyRepeatMode.context);
    expect(restored.userQueue.map((e) => e.track.id), [x.id]);
    expect(restored.upNext.map((e) => e.track.id), [c.id]);
    // No audio is loaded at startup
    expect(audio.playedFiles, isEmpty);

    // Tap play: starts from the saved position
    await restored.togglePlayPause();
    expect(audio.initialPositions.single, const Duration(seconds: 42));

    // Previous track is still available (the part of the play order before the
    // current track is saved too)
    await restored.seekTo(Duration.zero);
    await restored.previousTrack();
    expect(restored.currentTrack?.id, a.id);
    restored.dispose();
  });

  test('还原后先拖动进度再点播放：从拖到的位置开始', () async {
    final store = MemoryPlaybackSessionStore(
      PlaybackSession(
        tracks: const [a, b],
        index: 0,
        current: a,
        position: const Duration(seconds: 10),
      ),
    );
    final audio = FakeAudioPlayerService();
    final playback = create(store, audio: audio);
    await playback.seekTo(const Duration(seconds: 70));
    expect(
      audio.seeks,
      isEmpty,
    ); // No audio source yet, so nothing is sent to the player
    await playback.togglePlayPause();
    expect(audio.initialPositions.single, const Duration(seconds: 70));
    playback.dispose();
  });

  test('新点播一首歌从头开始，不沿用还原的进度', () async {
    final store = MemoryPlaybackSessionStore(
      PlaybackSession(
        tracks: const [a],
        index: 0,
        current: a,
        position: const Duration(seconds: 30),
      ),
    );
    final audio = FakeAudioPlayerService();
    final playback = create(store, audio: audio);
    await playback.playTrack(c, contextQueue: [c]);
    expect(audio.initialPositions.single, isNull);
    playback.dispose();
  });

  test('超长上下文只保存当前曲目附近的一段', () async {
    final store = MemoryPlaybackSessionStore();
    final playback = create(store);
    final tracks = [
      for (var i = 0; i < 1000; i++)
        SpotifyTrack(
          id: 't$i',
          name: 'Track $i',
          uri: 'spotify:track:t$i',
          durationMs: 1000,
        ),
    ];
    await playback.playTrack(tracks[500], contextQueue: tracks);
    await settle();
    final saved = store.session!;
    expect(
      saved.tracks.length,
      PlaybackSession.maxBefore + 1 + PlaybackSession.maxAfter,
    );
    expect(saved.tracks[saved.index].id, 't500');
    playback.dispose();
  });

  test('排过序的上下文：重启后仍记得「排过序」，交接给 Connect 时不按歌单原顺序展开', () {
    final sorted = ctx.withReordered(
      true,
      sortingCriteria: 'title,original_index',
    );
    final saved = PlaybackSession(
      tracks: const [c, a, b],
      index: 0,
      current: c,
      context: sorted,
    );
    final restored = PlaybackSession.fromJson(
      jsonDecode(jsonEncode(saved.toJson())),
    )!;
    expect(restored.context.uri, sorted.uri);
    expect(restored.context.reordered, isTrue);
    expect(restored.context.sortingCriteria, 'title,original_index');

    // Unsorted sessions don't write this field, and old session files read back
    // as false
    final plain = PlaybackSession(
      tracks: const [a, b],
      index: 0,
      current: a,
      context: ctx,
    );
    expect(
      (plain.toJson()['context'] as Map).containsKey('reordered'),
      isFalse,
    );
    expect(
      (plain.toJson()['context'] as Map).containsKey('sorting_criteria'),
      isFalse,
    );
    expect(
      PlaybackSession.fromJson(
        jsonDecode(jsonEncode(plain.toJson())),
      )!.context.reordered,
      isFalse,
    );
  });

  test('文件存储：写入后可读回；损坏的文件按没有会话处理', () async {
    final dir = await Directory.systemTemp.createTemp('flutify_session_');
    addTearDown(() => dir.delete(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}session.json');
    final store = FilePlaybackSessionStore(file);

    await store.write(
      PlaybackSession(
        tracks: const [a, b],
        index: 1,
        current: b,
        position: const Duration(seconds: 5),
        shuffle: true,
      ),
    );
    final read = FilePlaybackSessionStore(file).read()!;
    expect(read.current.id, b.id);
    expect(read.index, 1);
    expect(read.shuffle, isTrue);
    expect(read.position, const Duration(seconds: 5));

    file.writeAsStringSync('{not json');
    expect(FilePlaybackSessionStore(file).read(), isNull);
    file.writeAsStringSync(jsonEncode({'v': 1}));
    expect(FilePlaybackSessionStore(file).read(), isNull);
  });

  test('登出 / 切换账号：清除上次播放会话（内存 + 磁盘），重启不再还原', () async {
    final store = MemoryPlaybackSessionStore();
    final playback = create(store);
    await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
    playback.addToQueue(x);
    await playback.seekTo(const Duration(seconds: 20));
    await settle();
    expect(store.session, isNotNull);

    await playback.discardSession();
    expect(store.session, isNull);
    expect(playback.currentTrack, isNull);
    expect(playback.userQueue, isEmpty);
    expect(playback.position, Duration.zero);

    // Restarting no longer restores the old account's session either
    final restored = create(store);
    expect(restored.currentTrack, isNull);
    restored.dispose();
    playback.dispose();
  });
}
