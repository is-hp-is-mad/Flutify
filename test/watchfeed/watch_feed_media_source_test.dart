import 'dart:math';

import 'package:flutify_app/models/watch_feed.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/media_controls/media_controls_sync.dart';
import 'package:flutify_app/services/media_controls/system_media_controls.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutify_app/services/watchfeed/watch_feed_media_source.dart';
import 'package:flutify_app/services/widget/widget_bridge.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_track_audio_source.dart';
import '../fixtures/sample_catalog.dart';
import '../support/recording_media_controls.dart';
import 'watch_feed_screen_test.dart' show FakePreviewPlayer;

WatchFeedItem _item(int i, {bool audio = true}) => WatchFeedItem(
  id: 'item$i',
  uri: 'spotify:track:clip$i',
  visual: WatchFeedVisual(
    kind: WatchFeedVisualKind.trackPreview,
    imageUrl: 'https://i.scdn.co/visual$i',
  ),
  audio: audio ? WatchFeedAudio(url: 'https://p.scdn.co/$i') : null,
  creator: const WatchFeedCreator(uri: 'spotify:artist:a', name: 'Artist'),
  entityRow: WatchFeedEntityRow(
    title: 'Clip $i',
    playUri: 'spotify:track:clip$i',
    imageUrl: 'https://i.scdn.co/cover$i',
  ),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const a = SampleCatalog.track1;
  const b = SampleCatalog.track2;
  const widgetChannel = MethodChannel('flutify/widget_bridge');

  late FakeAudioPlayerService audio;
  late PlaybackProvider playback;
  late RecordingMediaControls card;
  late MediaControlsSync sync;
  late FakePreviewPlayer player;
  late WatchFeedMediaSource feed;
  late List<MethodCall> widgetCalls;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    widgetCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(widgetChannel, (call) async {
          widgetCalls.add(call);
          return null;
        });
    audio = FakeAudioPlayerService();
    playback = PlaybackProvider(
      audio,
      (await StorageService.init()).playback,
      random: Random(1),
      audioLoader: FakeTrackAudioSource(),
    );
    card = RecordingMediaControls();
    sync = MediaControlsSync(
      playback,
      card,
      widget: WidgetBridge(artworkFile: (_) async => null),
    );
    player = FakePreviewPlayer();
    feed = WatchFeedMediaSource(player);
  });

  tearDown(() async {
    feed.dispose();
    await pumpEventQueue();
    sync.dispose();
    playback.dispose();
    player.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(widgetChannel, null);
  });

  /// The main song at 1:10, paused the way a feed page does it.
  Future<void> pausedSong() async {
    await playback.playTrack(a, contextQueue: [a, b]);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    audio.positionController.add(const Duration(seconds: 70));
    await playback.pause();
    audio.stateController.add(PlayerState(false, ProcessingState.ready));
    expect(card.track?.title, a.name);
    expect(card.playback.playing, isFalse);
  }

  void showClip(int i, {VoidCallback? previous, VoidCallback? next}) {
    final item = _item(i);
    feed.show(
      item,
      badge: '发现流',
      onPrevious: previous,
      onNext: next,
      start: () => player.play(item.audio!),
    );
  }

  test('卡片显示当前这条，离开后回到原来的歌和它的进度', () async {
    await pausedSong();
    feed.open();
    expect(card.track?.title, a.name, reason: '还没有内容时不动卡片');

    showClip(1, next: () {});
    expect(card.track!.title, 'Clip 1');
    expect(card.track!.artist, '发现流 · Artist');
    expect(card.track!.artUrl, 'https://i.scdn.co/cover1');
    expect(card.track!.duration, const Duration(seconds: 30));
    expect(card.track!.preview, isTrue);
    expect(card.track!.id, isNot('clip1'), reason: '歌词按歌曲 id 存');
    expect(card.playback.playing, isTrue);
    expect(card.playback.canPrevious, isFalse);
    expect(card.playback.canNext, isTrue);
    expect(card.playback.position, Duration.zero);

    final pushed = card.playbacks.length;
    player.position.value = const Duration(seconds: 1);
    showClip(2, previous: () {});
    expect(card.track!.title, 'Clip 2');
    expect(
      card.playbacks.skip(pushed).where((p) => !p.playing),
      isEmpty,
      reason: '换条时不能先报一次暂停',
    );
    expect(card.playback.canPrevious, isTrue);
    expect(card.playback.canNext, isFalse);

    feed.close();
    expect(card.track?.title, a.name);
    expect(card.playback.playing, isFalse);
    expect(card.playback.position, const Duration(seconds: 70));
    expect(card.playback.muted, isNull);
  });

  test('进度差一秒多就校正：试听只有半分钟', () {
    feed.open();
    showClip(1);
    player.position.value = const Duration(milliseconds: 1600);
    expect(card.playback.position, const Duration(milliseconds: 1600));
  });

  test('没有正在播放的歌时，离开后清掉卡片', () {
    feed.open();
    showClip(1);
    expect(card.track?.title, 'Clip 1');
    feed.close();
    expect(card.track, isNull);
  });

  test('没有试听的条目也显示，按未在播处理', () {
    feed.open();
    showClip(1);
    player.stop();
    feed.show(_item(2, audio: false), badge: '发现流');
    expect(card.track!.title, 'Clip 2');
    expect(card.track!.duration, Duration.zero);
    expect(card.playback.playing, isFalse);
    card.press(MediaButton.play);
    expect(player.isPlaying, isFalse);
  });

  test('按键：暂停是静音，播放恢复声音，切条，拖进度', () async {
    await pausedSong();
    var next = 0, previous = 0;
    feed.open();
    showClip(1, previous: () => previous++, next: () => next++);

    card.press(MediaButton.pause);
    expect(player.muted, isTrue);
    expect(player.isPlaying, isTrue, reason: '画面继续');
    expect(card.playback.playing, isFalse, reason: '卡片给出播放键');
    expect(card.playback.muted, isTrue);
    card.press(MediaButton.play);
    expect(player.muted, isFalse);
    expect(card.playback.playing, isTrue);
    card.press(MediaButton.toggle);
    expect(player.muted, isTrue);
    card.press(MediaButton.toggle);
    expect(player.muted, isFalse);

    // Paused with a tap on the picture: there "play" means go on
    await player.pause();
    expect(card.playback.playing, isFalse);
    card.press(MediaButton.toggle);
    expect(player.isPlaying, isTrue);
    expect(player.muted, isFalse);

    card.press(MediaButton.next);
    card.press(MediaButton.previous);
    expect((next, previous), (1, 1));

    audio.seeks.clear();
    card.seek(const Duration(seconds: 12));
    expect(player.seeks, [const Duration(seconds: 12)]);
    expect(audio.seeks, isEmpty, reason: '不能拖到背后那首歌');
    expect(card.playback.position, const Duration(seconds: 12));
    expect(playback.currentTrack?.id, a.id);
    expect(playback.isPlaybackActive, isFalse);
  });

  test('试听循环回到开头时进度跟着回去，静音时也一样', () {
    feed.open();
    showClip(1);
    player.position.value = const Duration(seconds: 29);
    expect(card.playback.position, const Duration(seconds: 29));
    player.position.value = Duration.zero;
    expect(card.playback.position, Duration.zero);

    player.setMuted(true);
    player.position.value = const Duration(seconds: 29);
    player.position.value = Duration.zero;
    expect(card.playback.position, Duration.zero);
    expect(card.playback.playing, isFalse);
  });

  test('退到后台：卡片和按键回到原来的歌，回来再接着显示当前这条', () async {
    await pausedSong();
    feed.open();
    showClip(1);

    await player.pause();
    feed.foreground = false;
    expect(card.track?.title, a.name);
    card.press(MediaButton.play);
    await pumpEventQueue();
    expect(playback.isPlaybackActive, isTrue);
    expect(player.isPlaying, isFalse);

    // Back with the song still playing: it keeps the card and the buttons
    feed.foreground = true;
    expect(card.track?.title, a.name);
    card.press(MediaButton.pause);
    await pumpEventQueue();
    expect(playback.isPlaybackActive, isFalse);
    expect(card.track?.title, a.name, reason: '刚按了暂停，卡片不换走');
    expect(card.playback.playing, isFalse);
    expect(player.muted, isFalse);

    // The user goes on in the feed
    showClip(2);
    expect(card.track?.title, 'Clip 2');
  });

  test('后关的旧页面不会抢走新页面的卡片', () {
    feed.open();
    showClip(1);
    final other = FakePreviewPlayer();
    final newer = WatchFeedMediaSource(other)..open();
    addTearDown(newer.dispose);
    other.play(_item(2).audio!);
    newer.show(_item(2), badge: '发现流');
    expect(card.track?.title, 'Clip 2');
    feed.close();
    expect(card.track?.title, 'Clip 2');
    newer.close();
    expect(card.track, isNull);
  });

  test('Connect 在别的设备播放时，听试听显示试听，静音后回到那台设备', () async {
    final remote = _Remote();
    addTearDown(remote.dispose);
    sync.override = remote;
    expect(card.track?.title, 'Remote Song');
    feed.open();
    showClip(1);
    expect(card.track?.title, 'Clip 1');
    card.press(MediaButton.next);
    expect(remote.handled, isEmpty);

    player.setMuted(true);
    expect(card.track?.title, 'Remote Song');
    card.press(MediaButton.next);
    expect(remote.handled, hasLength(1));
    feed.close();
    expect(card.track?.title, 'Remote Song');
  });

  group('划掉安卓的通知', () {
    test('试听期间划掉：静音并保持清空，离开后也不把暂停的歌放回来', () async {
      await pausedSong();
      feed.open();
      showClip(1);
      card.press(MediaButton.stop);
      expect(player.muted, isTrue);
      expect(card.track, isNull);
      showClip(2);
      expect(card.track, isNull, reason: '还在静音');

      player.setMuted(false);
      expect(card.track?.title, 'Clip 2');
      feed.close();
      expect(card.track, isNull);

      await playback.togglePlayPause();
      expect(card.track?.title, a.name);
    });

    test('之前划掉了那首歌：试听照常显示，离开后仍然清空', () async {
      await pausedSong();
      card.press(MediaButton.stop);
      await pumpEventQueue();
      expect(card.track, isNull);
      feed.open();
      showClip(1);
      expect(card.track?.title, 'Clip 1');
      feed.close();
      expect(card.track, isNull);
    });
  });

  test('小组件和磁贴跟着换，待播清单留着原来的队列，离开后换回来', () async {
    await pausedSong();
    await pumpEventQueue();
    Map<Object?, Object?> shown() =>
        widgetCalls.lastWhere((c) => c.method == 'update').arguments as Map;
    final queues = widgetCalls.where((c) => c.method == 'queue').length;
    expect(shown()['title'], a.name);

    feed.open();
    showClip(1);
    await pumpEventQueue();
    expect(shown()['title'], 'Clip 1');
    expect(shown()['isPlaying'], isTrue);
    expect(widgetCalls.where((c) => c.method == 'queue'), hasLength(queues));

    // Also when the card itself stays away
    card.press(MediaButton.stop);
    await pumpEventQueue();
    expect(shown()['title'], 'Clip 1');
    expect(shown()['isPlaying'], isFalse);
    feed.close();
    await pumpEventQueue();
    expect(shown()['title'], a.name);
    expect(shown()['isPlaying'], isFalse);
  });
}

class _Remote extends ChangeNotifier implements MediaSourceOverride {
  final List<MediaControlEvent> handled = [];

  @override
  Listenable get changes => this;

  @override
  final ValueNotifier<Duration> position = ValueNotifier(Duration.zero);

  @override
  bool get active => true;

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
  MediaPlaybackInfo get playbackInfo => const MediaPlaybackInfo(
    playing: true,
    buffering: false,
    position: Duration.zero,
    canNext: true,
    canPrevious: true,
  );

  @override
  bool handle(MediaControlEvent event) {
    handled.add(event);
    return true;
  }
}
