import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutify_app/models/track_playback_exception.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/eme/eme_player.dart';
import 'package:flutify_app/services/media_controls/media_controls_sync.dart';
import 'package:flutify_app/services/media_controls/multi_media_controls.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_track_audio_source.dart';
import 'fixtures/sample_catalog.dart';

class _FakeControls implements SystemMediaControls {
  final StreamController<MediaControlEvent> controller =
      StreamController.broadcast(sync: true);
  final List<MediaTrackInfo?> tracks = [];
  final List<MediaPlaybackInfo> playbacks = [];

  @override
  Stream<MediaControlEvent> get events => controller.stream;

  @override
  bool get needsPeriodicTimeline => true;

  @override
  Future<void> setTrack(MediaTrackInfo? track) async => tracks.add(track);

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async => playbacks.add(info);

  @override
  void dispose() => controller.close();
}

/// Lyrics next to the system card.
class _FakeLyrics extends _FakeControls implements PositionFollower {
  final List<Duration> positions = [];

  @override
  void followPosition(Duration position) => positions.add(position);
}

/// Alternative source: manually toggles whether it takes over, and records
/// the keys it receives.
class _FakeOverride extends ChangeNotifier implements MediaSourceOverride {
  bool _active = false;
  bool _playing = true;
  final List<MediaControlEvent> handled = [];

  void set({required bool active, bool? playing}) {
    _active = active;
    if (playing != null) _playing = playing;
    notifyListeners();
  }

  @override
  Listenable get changes => this;

  @override
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);

  @override
  bool get active => _active;

  @override
  MediaTrackInfo? get track => const MediaTrackInfo(
    id: 'r1',
    title: 'Remote Song',
    artist: 'R',
    album: 'R',
    artUrl: '',
    duration: Duration(minutes: 3),
  );

  @override
  MediaPlaybackInfo get playbackInfo => MediaPlaybackInfo(
    playing: _playing,
    buffering: false,
    position: Duration.zero,
    canNext: true,
    canPrevious: true,
  );

  @override
  bool handle(MediaControlEvent event) {
    if (!_active) return false;
    handled.add(event);
    return true;
  }
}

/// The discovery feed with a clip that plays.
class _FakeFeed extends _FakeOverride implements WatchFeedSource {
  _FakeFeed() {
    set(active: true);
  }

  @override
  bool get running => playbackInfo.playing;
}

void main() {
  const a = SampleCatalog.track1;
  const b = SampleCatalog.track2;

  late FakeAudioPlayerService audio;
  late FakeTrackAudioSource loader;
  late PlaybackProvider playback;
  late _FakeControls controls;
  late MediaControlsSync sync;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    audio = FakeAudioPlayerService();
    loader = FakeTrackAudioSource();
    playback = PlaybackProvider(
      audio,
      storage.playback,
      random: Random(1),
      audioLoader: loader,
    );
    controls = _FakeControls();
    sync = MediaControlsSync(playback, controls);
  });

  tearDown(() {
    sync.dispose();
    playback.dispose();
  });

  test('曲目变化才下发曲目信息；播放状态变化才下发状态', () async {
    expect(controls.tracks, isEmpty);
    await playback.playTrack(a, contextQueue: [a, b]);
    expect(controls.tracks.whereType<MediaTrackInfo>().map((t) => t.title), [
      a.name,
    ]);
    expect(controls.tracks.last!.artist, a.artistNames);
    expect(controls.playbacks.last.canNext, isTrue);

    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    expect(controls.playbacks.last.playing, isTrue);
    final count = controls.playbacks.length;

    // Small progress advances are not pushed (the system side handles them with
    // periodic updates)
    audio.positionController.add(const Duration(milliseconds: 500));
    expect(controls.playbacks.length, count);

    // Seeks are pushed immediately
    audio.positionController.add(const Duration(seconds: 90));
    expect(controls.playbacks.length, count + 1);
    expect(controls.playbacks.last.position, const Duration(seconds: 90));
  });

  test('差不到 2 秒的进度不重发状态，但交给歌词', () async {
    final lyrics = _FakeLyrics();
    sync.dispose();
    controls = _FakeControls();
    sync = MediaControlsSync(playback, MultiMediaControls([controls, lyrics]));
    await playback.playTrack(a, contextQueue: [a, b]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    await pumpEventQueue();
    final sent = controls.playbacks.length;
    audio.positionController.add(const Duration(milliseconds: 1400));
    await pumpEventQueue();
    expect(controls.playbacks, hasLength(sent));
    expect(lyrics.positions, [const Duration(milliseconds: 1400)]);

    audio.positionController.add(const Duration(seconds: 30));
    await pumpEventQueue();
    expect(controls.playbacks.last.position, const Duration(seconds: 30));
    expect(lyrics.positions, hasLength(1), reason: '拖动进度走重发状态');
  });

  test('自动跳过不可播放的曲目后，下一首在播时系统仍显示在播', () async {
    loader.failures[a.id] = const TrackPlaybackException(
      TrackPlaybackFailure.unavailable,
      'unavailable',
    );
    await playback.playTrack(a, contextQueue: [a, b]);
    await Future<void>.delayed(Duration.zero);
    expect(playback.currentTrack?.id, b.id);
    expect(playback.playbackError?.skipped, isTrue);

    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    expect(controls.playbacks.last.playing, isTrue);
    expect(controls.playbacks.last.buffering, isFalse);
  });

  test('当前曲目加载失败时系统显示未在播', () async {
    loader.failures[b.id] = const TrackPlaybackException(
      TrackPlaybackFailure.unavailable,
      'unavailable',
    );
    await playback.playTrack(b, contextQueue: [a, b]);
    await Future<void>.delayed(Duration.zero);
    expect(playback.playbackError?.track.id, b.id);
    expect(controls.playbacks.last.playing, isFalse);
  });

  test('替代来源接管时卡片显示它的曲目，按键交给它；退出后回到本机', () async {
    await playback.playTrack(a, contextQueue: [a, b]);
    final remote = _FakeOverride();
    sync.override = remote;
    expect(
      controls.tracks.last?.title,
      a.name,
    ); // Not taken over: still this device

    remote.set(active: true);
    expect(controls.tracks.last?.title, 'Remote Song');
    expect(controls.playbacks.last.playing, isTrue);

    controls.controller.add(const MediaButtonEvent(MediaButton.next));
    await Future<void>.delayed(Duration.zero);
    expect(remote.handled, hasLength(1));
    expect(playback.currentTrack?.id, a.id);

    remote.set(active: false);
    expect(controls.tracks.last?.title, a.name);
  });

  test('iOS 播放页使用系统切歌逻辑，忽略旧事件并保留进度条', () async {
    sync.dispose();
    final page = EmePlayer();
    addTearDown(page.dispose);
    controls = _FakeControls();
    sync = MediaControlsSync(
      playback,
      controls,
      webMediaEvents: page.mediaControlEvents,
    );
    await playback.playTrack(a, contextQueue: [a, b]);
    await page.stop(); // Advance the generation without opening a WebView.
    Future<void> send(String action, {int? generation, double? seconds}) async {
      page.handleJsEvent([
        jsonEncode({
          'type': 'mediaControl',
          'gen': generation ?? page.playGeneration,
          'action': action,
          'seconds': ?seconds,
        }),
      ]);
      await Future<void>.delayed(Duration.zero);
    }

    await send('nexttrack', generation: page.playGeneration - 1);
    await send('seekforward', seconds: 10);
    expect(playback.currentTrack?.id, a.id);
    expect(audio.seeks, isEmpty);
    await send('nexttrack');
    expect(playback.currentTrack?.id, b.id);
    await send('previoustrack');
    expect(playback.currentTrack?.id, a.id);
    expect(audio.seeks, isEmpty);
    await send('seekto', seconds: 12.5);
    expect(audio.seeks.single, const Duration(milliseconds: 12500));
    await send('pause');
    expect(audio.isPlaying, isFalse);
    audio.stateController.add(PlayerState(false, ProcessingState.ready));
    await send('play');
    expect(audio.isPlaying, isTrue);

    final remote = _FakeOverride()..set(active: true);
    sync.override = remote;
    await send('nexttrack');
    expect(
      (remote.handled.single as MediaButtonEvent).button,
      MediaButton.next,
    );
    expect(playback.currentTrack?.id, a.id);
    sync.override = null;
    remote.dispose();
  });

  test('控制中心重新同步本机切歌键，不改动 Connect 或视频流', () async {
    var refreshes = 0;
    Future<void> refresh() async {
      refreshes++;
    }

    sync.refreshLocalControls(refresh);
    expect(refreshes, 0);
    await playback.playTrack(a, contextQueue: [a, b]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    audio.positionController.add(const Duration(seconds: 7));
    final before = controls.playbacks.length;
    sync.refreshLocalControls(refresh);
    expect(refreshes, 1);
    expect(controls.playbacks.length, before + 1);
    expect(controls.playbacks.last.canPrevious, isTrue);
    expect(controls.playbacks.last.canNext, isTrue);
    expect(controls.playbacks.last.position, const Duration(seconds: 7));
    final remote = _FakeOverride()..set(active: true);
    sync.override = remote;
    final remoteCount = controls.playbacks.length;
    sync.refreshLocalControls(refresh);
    expect(controls.playbacks.length, remoteCount);
    sync.override = null;
    remote.dispose();
    final feed = _FakeFeed();
    MediaControlsSync.openWatchFeed(feed);
    addTearDown(() => MediaControlsSync.closeWatchFeed(feed));
    sync.refreshLocalControls(refresh);
    expect(refreshes, 1);
  });

  test('系统按键转给播放器', () async {
    await playback.playTrack(a, contextQueue: [a, b]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));

    // Receiving "play" while already playing must not toggle to pause
    controls.controller.add(const MediaButtonEvent(MediaButton.play));
    await Future<void>.delayed(Duration.zero);
    expect(audio.isPlaying, isTrue);

    controls.controller.add(const MediaButtonEvent(MediaButton.next));
    await Future<void>.delayed(Duration.zero);
    expect(playback.currentTrack?.id, b.id);

    controls.controller.add(const MediaSeekEvent(Duration(seconds: 30)));
    await Future<void>.delayed(Duration.zero);
    expect(audio.seeks.last, const Duration(seconds: 30));
  });

  test('引擎补全同一首歌的时长后重新下发媒体元数据', () async {
    await playback.playTrack(a, contextQueue: [a, b]);
    final count = controls.tracks.length;
    const actualDuration = Duration(minutes: 4, seconds: 12);
    audio.durationController.add(actualDuration);
    expect(controls.tracks.length, count + 1);
    expect(controls.tracks.last!.id, a.id);
    expect(controls.tracks.last!.duration, actualDuration);
    audio.durationController.add(actualDuration);
    expect(controls.tracks.length, count + 1);
  });

  test('发现流激活时接管系统媒体按键，关闭后恢复给播放器', () async {
    await playback.playTrack(a, contextQueue: [a, b]);
    final feed = _FakeFeed();
    MediaControlsSync.openWatchFeed(feed);

    controls.controller.add(const MediaButtonEvent(MediaButton.next));
    controls.controller.add(const MediaButtonEvent(MediaButton.toggle));
    await Future<void>.delayed(Duration.zero);
    expect(feed.handled, hasLength(2));
    expect(playback.currentTrack?.id, a.id);

    // Closing one that is not open has no effect
    MediaControlsSync.closeWatchFeed(_FakeFeed());
    controls.controller.add(const MediaButtonEvent(MediaButton.previous));
    await Future<void>.delayed(Duration.zero);
    expect(feed.handled, hasLength(3));

    MediaControlsSync.closeWatchFeed(feed);
    controls.controller.add(const MediaButtonEvent(MediaButton.next));
    await Future<void>.delayed(Duration.zero);
    expect(playback.currentTrack?.id, b.id);
  });

  test('stop clears local media session until playback resumes', () async {
    await playback.playTrack(a, contextQueue: [a, b]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));

    controls.controller.add(const MediaButtonEvent(MediaButton.stop));
    await Future<void>.delayed(Duration.zero);
    expect(audio.isPlaying, isFalse);
    expect(audio.stopCount, 1);
    expect(controls.tracks.last, isNull);

    final trackCount = controls.tracks.length;
    final playbackCount = controls.playbacks.length;
    audio.stateController.add(PlayerState(false, ProcessingState.idle));
    audio.durationController.add(const Duration(minutes: 4));
    await Future<void>.delayed(Duration.zero);
    expect(controls.tracks.length, trackCount);
    expect(controls.playbacks.length, playbackCount);

    controls.controller.add(const MediaButtonEvent(MediaButton.play));
    await Future<void>.delayed(Duration.zero);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    expect(audio.isPlaying, isTrue);
    expect(controls.tracks.last?.id, a.id);
    expect(controls.playbacks.last.playing, isTrue);
  });

  test('stop dismisses paused Connect session until remote plays', () async {
    await playback.playTrack(a, contextQueue: [a, b]);
    final remote = _FakeOverride()..set(active: true, playing: false);
    addTearDown(remote.dispose);
    sync.override = remote;
    expect(controls.tracks.last?.id, 'r1');
    expect(controls.playbacks.last.playing, isFalse);

    controls.controller.add(const MediaButtonEvent(MediaButton.stop));
    await Future<void>.delayed(Duration.zero);
    expect(
      (remote.handled.single as MediaButtonEvent).button,
      MediaButton.stop,
    );
    expect(audio.stopCount, 0);
    expect(controls.tracks.last, isNull);

    final trackCount = controls.tracks.length;
    final playbackCount = controls.playbacks.length;
    remote.set(active: true, playing: false);
    expect(controls.tracks.length, trackCount);
    expect(controls.playbacks.length, playbackCount);

    remote.set(active: true, playing: true);
    expect(controls.tracks.last?.id, 'r1');
    expect(controls.playbacks.last.playing, isTrue);
  });

  test('the stop key on desktop only pauses, so play still works', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await playback.playTrack(a, contextQueue: [a, b]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));

    controls.controller.add(const MediaButtonEvent(MediaButton.stop));
    await Future<void>.delayed(Duration.zero);
    audio.stateController.add(PlayerState(false, ProcessingState.ready));
    await Future<void>.delayed(Duration.zero);
    expect(audio.isPlaying, isFalse);
    expect(audio.stopCount, 0);
    expect(controls.tracks.last?.id, a.id, reason: 'the card stays');
    expect(controls.playbacks.last.playing, isFalse);
  });

  test(
    'stop ends the session even while the watch feed has the keys',
    () async {
      await playback.playTrack(a, contextQueue: [a, b]);
      audio.stateController.add(PlayerState(true, ProcessingState.ready));
      final feed = _FakeFeed();
      MediaControlsSync.openWatchFeed(feed);
      addTearDown(() => MediaControlsSync.closeWatchFeed(feed));

      controls.controller.add(const MediaButtonEvent(MediaButton.stop));
      await Future<void>.delayed(Duration.zero);
      expect(audio.stopCount, 0, reason: 'the feed answered the key');
      expect(controls.tracks.last, isNull);

      MediaControlsSync.closeWatchFeed(feed);
      await playback.playTrack(b, contextQueue: [a, b]);
      expect(controls.tracks.last?.id, b.id);
    },
  );
}
