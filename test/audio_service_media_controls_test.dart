import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart' as service;
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/media_controls/audio_service_media_controls.dart';
import 'package:flutify_app/services/media_controls/media_controls_sync.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_track_audio_source.dart';
import 'fixtures/sample_catalog.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeAudioPlayerService audio;
  late PlaybackProvider playback;
  late FlutifyAudioHandler handler;
  late MediaControlsSync sync;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    audio = FakeAudioPlayerService();
    playback = PlaybackProvider(
      audio,
      (await StorageService.init()).playback,
      random: Random(1),
      audioLoader: FakeTrackAudioSource(),
    );
    handler = FlutifyAudioHandler();
    sync = MediaControlsSync(
      playback,
      AudioServiceMediaControls.withHandler(handler),
    );
  });

  tearDown(() async {
    sync.dispose();
    playback.dispose();
    await handler.events.close();
  });

  test('MediaSession 和旧版通知都提供切歌与播放暂停；按钮连接实际播放器', () async {
    const a = SampleCatalog.track1;
    const b = SampleCatalog.track2;
    await playback.playTrack(a, contextQueue: [a, b]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    var state = handler.playbackState.value;
    expect(state.controls.map((c) => c.action), [
      service.MediaAction.skipToPrevious,
      service.MediaAction.pause,
      service.MediaAction.skipToNext,
    ]);
    expect(state.androidCompactActionIndices, [0, 1, 2]);
    expect(
      state.systemActions,
      containsAll([
        service.MediaAction.play,
        service.MediaAction.pause,
        service.MediaAction.playPause,
        service.MediaAction.skipToPrevious,
        service.MediaAction.skipToNext,
        service.MediaAction.seek,
      ]),
    );

    await handler.pause();
    await Future<void>.delayed(Duration.zero);
    expect(audio.isPlaying, isFalse);
    audio.stateController.add(PlayerState(false, ProcessingState.ready));
    state = handler.playbackState.value;
    expect(state.playing, isFalse);
    expect(state.speed, 0);
    expect(state.controls[1], service.MediaControl.play);

    await handler.click();
    await Future<void>.delayed(Duration.zero);
    expect(audio.isPlaying, isTrue);
    await handler.skipToNext();
    await Future<void>.delayed(Duration.zero);
    expect(playback.currentTrack?.id, b.id);
    // At the end of the list the system capabilities match the actual queue,
    // with no invalid "next" exposed.
    expect(
      handler.playbackState.value.systemActions,
      isNot(contains(service.MediaAction.skipToNext)),
    );
    await handler.skipToPrevious();
    await Future<void>.delayed(Duration.zero);
    expect(playback.currentTrack?.id, a.id);
  });

  test('未知时长补全后可显示时间线，系统拖动被转发且限制在曲目范围内', () async {
    const track = SpotifyTrack(
      id: 'unknown-duration',
      name: 'Unknown duration',
    );
    await playback.playTrack(track, contextQueue: [track]);
    expect(handler.mediaItem.value!.duration, Duration.zero);
    const duration = Duration(minutes: 3);
    audio.durationController.add(duration);
    expect(handler.mediaItem.value!.duration, duration);
    expect(
      handler.playbackState.value.systemActions,
      contains(service.MediaAction.seek),
    );

    await handler.seek(const Duration(seconds: 42));
    await Future<void>.delayed(Duration.zero);
    expect(audio.seeks.last, const Duration(seconds: 42));
    expect(
      handler.playbackState.value.updatePosition,
      const Duration(seconds: 42),
    );
    await handler.seek(const Duration(minutes: 10));
    await Future<void>.delayed(Duration.zero);
    expect(audio.seeks.last, duration);
    audio.stateController.add(PlayerState(true, ProcessingState.buffering));
    expect(handler.playbackState.value.speed, 0);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    expect(handler.playbackState.value.speed, 1);
  });

  MediaTrackInfo info({String id = 't1', String artUrl = ''}) => MediaTrackInfo(
    id: id,
    title: 'Title',
    artist: 'Artist',
    album: 'Album',
    artUrl: artUrl,
    duration: const Duration(seconds: 100),
  );

  test('封面本地化：解析到本地文件时首次即下发 file:// 封面', () async {
    final controls = AudioServiceMediaControls.withHandler(handler, (
      url,
    ) async {
      expect(url, 'https://i.scdn.co/image/abc');
      return '/tmp/flutify-cover.jpg';
    });
    await controls.setTrack(info(artUrl: 'https://i.scdn.co/image/abc'));
    expect(handler.mediaItem.value!.artUri, Uri.file('/tmp/flutify-cover.jpg'));
    controls.dispose();
  });

  test('封面本地化失败或没有解析器时回退远程 URL', () async {
    final fallback = AudioServiceMediaControls.withHandler(handler, (
      url,
    ) async {
      throw StateError('下载失败');
    });
    await fallback.setTrack(info(artUrl: 'https://example.test/cover.jpg'));
    expect(
      handler.mediaItem.value!.artUri,
      Uri.parse('https://example.test/cover.jpg'),
    );

    final plain = AudioServiceMediaControls.withHandler(handler);
    await plain.setTrack(info(artUrl: 'https://example.test/cover.jpg'));
    expect(
      handler.mediaItem.value!.artUri,
      Uri.parse('https://example.test/cover.jpg'),
    );
    fallback.dispose();
    plain.dispose();
  });

  test('无封面时不设置 artUri', () async {
    final controls = AudioServiceMediaControls.withHandler(
      handler,
      (url) async => '/tmp/never.jpg',
    );
    await controls.setTrack(info());
    expect(handler.mediaItem.value!.artUri, isNull);
    controls.dispose();
  });

  test('换曲期间旧封面解析完成不会覆盖新曲目', () async {
    final first = Completer<String?>();
    final second = Completer<String?>();
    var calls = 0;
    final controls = AudioServiceMediaControls.withHandler(handler, (url) {
      calls++;
      return calls == 1 ? first.future : second.future;
    });
    final old = controls.setTrack(
      info(id: 'old', artUrl: 'https://example.test/old.jpg'),
    );
    final fresh = controls.setTrack(
      info(id: 'new', artUrl: 'https://example.test/new.jpg'),
    );
    second.complete('/tmp/new.jpg');
    await fresh;
    first.complete('/tmp/old.jpg');
    await old;
    expect(handler.mediaItem.value!.id, 'new');
    expect(handler.mediaItem.value!.artUri, Uri.file('/tmp/new.jpg'));
    controls.dispose();
  });

  test('iOS sends text first and drops a stale cover', () async {
    final first = Completer<String?>();
    final second = Completer<String?>();
    final updates = <(String?, String?)>[];
    final controls = AudioServiceMediaControls.withHandler(
      handler,
      (url) => url.endsWith('1') ? first.future : second.future,
      (track, path) => updates.add((track?.id, path)),
    );
    final a = controls.setTrack(
      info(id: 'a', artUrl: 'https://example.test/1'),
    );
    expect(handler.mediaItem.value?.title, 'Title');
    expect(handler.mediaItem.value?.artUri, isNull);
    final b = controls.setTrack(
      info(id: 'b', artUrl: 'https://example.test/2'),
    );
    expect(handler.mediaItem.value?.id, 'b');
    second.complete('/tmp/b.jpg');
    await b;
    first.complete('/tmp/a.jpg');
    await a;
    expect(handler.mediaItem.value?.artUri, Uri.file('/tmp/b.jpg'));
    await controls.setTrack(null);
    expect(updates, [
      ('a', null),
      ('b', null),
      ('b', '/tmp/b.jpg'),
      (null, null),
    ]);
  });

  test('clearing iOS metadata cancels outstanding artwork', () async {
    final cover = Completer<String?>();
    final updates = <String?>[];
    final controls = AudioServiceMediaControls.withHandler(
      handler,
      (_) => cover.future,
      (track, path) => updates.add(track?.id),
    );
    final pending = controls.setTrack(info(artUrl: 'https://example.test/1'));
    await controls.setTrack(null);
    cover.complete('/tmp/old.jpg');
    await pending;
    expect(updates, ['t1', null]);
    expect(handler.mediaItem.value, isNull);
  });

  test('Android notification config allows swipe dismissal when paused', () {
    expect(
      AudioServiceMediaControls.config.androidNotificationOngoing,
      isFalse,
    );
    expect(
      AudioServiceMediaControls.config.androidStopForegroundOnPause,
      isTrue,
    );
  });

  test('stop is separate from pause and clears media item to idle', () async {
    const a = SampleCatalog.track1;
    const b = SampleCatalog.track2;
    await playback.playTrack(a, contextQueue: [a, b]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    audio.positionController.add(const Duration(seconds: 25));

    await handler.pause();
    await Future<void>.delayed(Duration.zero);
    audio.stateController.add(PlayerState(false, ProcessingState.ready));
    expect(audio.pauseCount, greaterThanOrEqualTo(1));
    expect(audio.stopCount, 0);
    expect(handler.mediaItem.value?.id, a.id);
    expect(
      handler.playbackState.value.processingState,
      service.AudioProcessingState.ready,
    );

    await handler.play();
    await Future<void>.delayed(Duration.zero);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    expect(audio.isPlaying, isTrue);

    await handler.stop();
    await Future<void>.delayed(Duration.zero);
    expect(audio.isPlaying, isFalse);
    expect(audio.stopCount, 1);
    expect(handler.mediaItem.value, isNull);
    expect(
      handler.playbackState.value.processingState,
      service.AudioProcessingState.idle,
    );
    expect(handler.playbackState.value.playing, isFalse);
    expect(handler.playbackState.value.controls, isEmpty);
    expect(handler.playbackState.value.speed, 0);
  });

  test(
    'swiping away a paused notification stops playback and stays dismissed',
    () async {
      const a = SampleCatalog.track1;
      const b = SampleCatalog.track2;
      await playback.playTrack(a, contextQueue: [a, b]);
      audio.stateController.add(PlayerState(true, ProcessingState.ready));
      audio.positionController.add(const Duration(seconds: 18));

      await handler.pause();
      await Future<void>.delayed(Duration.zero);
      audio.stateController.add(PlayerState(false, ProcessingState.ready));
      expect(handler.playbackState.value.playing, isFalse);

      await handler.onNotificationDeleted();
      await Future<void>.delayed(Duration.zero);
      expect(audio.isPlaying, isFalse);
      expect(audio.stopCount, 1);
      expect(handler.mediaItem.value, isNull);
      expect(
        handler.playbackState.value.processingState,
        service.AudioProcessingState.idle,
      );
      expect(handler.playbackState.value.playing, isFalse);

      // Subsequent non-playing updates must not resurrect the notification.
      audio.stateController.add(PlayerState(false, ProcessingState.idle));
      audio.durationController.add(const Duration(minutes: 4));
      audio.positionController.add(Duration.zero);
      await playback.toggleShuffle();
      await Future<void>.delayed(Duration.zero);
      expect(handler.mediaItem.value, isNull);
      expect(
        handler.playbackState.value.processingState,
        service.AudioProcessingState.idle,
      );
      expect(playback.position, const Duration(seconds: 18));

      // Resuming via headset click reloads playback and restores the session.
      await handler.click();
      await Future<void>.delayed(Duration.zero);
      audio.stateController.add(PlayerState(true, ProcessingState.ready));
      expect(audio.isPlaying, isTrue);
      expect(audio.initialPositions.last, const Duration(seconds: 18));
      expect(handler.mediaItem.value?.id, a.id);
      expect(handler.playbackState.value.playing, isTrue);
      expect(
        handler.playbackState.value.processingState,
        service.AudioProcessingState.ready,
      );
    },
  );

  test('stop cancels in-flight artwork resolution', () async {
    final cover = Completer<String?>();
    final controls = AudioServiceMediaControls.withHandler(
      handler,
      (_) => cover.future,
    );
    final pending = controls.setTrack(info(artUrl: 'https://example.test/1'));
    await handler.stop();
    cover.complete('/tmp/late.jpg');
    await pending;
    expect(handler.mediaItem.value, isNull);
    expect(
      handler.playbackState.value.processingState,
      service.AudioProcessingState.idle,
    );
    controls.dispose();
  });

  test(
    'removing task while paused stops playback and closes session',
    () async {
      const a = SampleCatalog.track1;
      await playback.playTrack(a, contextQueue: [a]);
      audio.stateController.add(PlayerState(true, ProcessingState.ready));
      await handler.pause();
      await Future<void>.delayed(Duration.zero);
      audio.stateController.add(PlayerState(false, ProcessingState.ready));

      await handler.onTaskRemoved();
      await Future<void>.delayed(Duration.zero);
      expect(audio.isPlaying, isFalse);
      expect(audio.stopCount, 1);
      expect(handler.mediaItem.value, isNull);
      expect(
        handler.playbackState.value.processingState,
        service.AudioProcessingState.idle,
      );
      expect(handler.playbackState.value.playing, isFalse);
    },
  );

  test('removing task while playing preserves background playback', () async {
    const a = SampleCatalog.track1;
    await playback.playTrack(a, contextQueue: [a]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));

    await handler.onTaskRemoved();
    await Future<void>.delayed(Duration.zero);
    expect(audio.isPlaying, isTrue);
    expect(audio.stopCount, 0);
    expect(handler.mediaItem.value?.id, a.id);
    expect(handler.playbackState.value.playing, isTrue);
    expect(
      handler.playbackState.value.processingState,
      service.AudioProcessingState.ready,
    );
  });

  test('stop on iOS only pauses and keeps the lock screen card', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    const a = SampleCatalog.track1;
    await playback.playTrack(a, contextQueue: [a]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));

    await handler.stop();
    await Future<void>.delayed(Duration.zero);
    expect(audio.isPlaying, isFalse);
    expect(audio.stopCount, 0);
    expect(handler.mediaItem.value?.id, a.id);
  });
}
