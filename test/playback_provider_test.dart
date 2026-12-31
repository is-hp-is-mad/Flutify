import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/playback_retry.dart';
import 'package:flutify_app/models/playback_state.dart';
import 'package:flutify_app/models/track_playback_exception.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/auth/login_region_check.dart';
import 'package:flutify_app/services/playback/playback_region_gate.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_dealer.dart' show until;
import 'fakes/fake_track_audio_source.dart';
import 'fixtures/sample_catalog.dart';

void main() {
  late FakeAudioPlayerService audio;
  late FakeTrackAudioSource loader;
  late PlaybackProvider playback;

  const a = SampleCatalog.track1;
  const b = SampleCatalog.track2;
  const c = SampleCatalog.track3;
  const x = SampleCatalog.track4;
  const ctx = PlaybackContext.playlist('Test', uri: 'spotify:playlist:test');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    audio = FakeAudioPlayerService();
    loader = FakeTrackAudioSource();
    playback = PlaybackProvider(
      audio,
      storage.playback,
      random: Random(42),
      audioLoader: loader,
    );
  });

  tearDown(() => playback.dispose());

  test('position updates do not trigger ChangeNotifier rebuilds', () {
    var notifications = 0;
    var positionUpdates = 0;
    playback.addListener(() => notifications++);
    playback.positionNotifier.addListener(() => positionUpdates++);

    for (var i = 1; i <= 20; i++) {
      audio.positionController.add(Duration(milliseconds: i * 200));
    }

    expect(notifications, 0);
    expect(positionUpdates, 20);
    expect(playback.position, const Duration(milliseconds: 4000));
  });

  test('user queue plays before the rest of the context', () async {
    await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
    playback.addToQueue(x);

    expect(playback.userQueue.map((e) => e.track.id), [x.id]);
    expect(playback.upNext.map((e) => e.track.id), [b.id, c.id]);

    await playback.nextTrack();
    expect(playback.currentTrack?.id, x.id);
    expect(playback.userQueue, isEmpty);

    await playback.nextTrack();
    expect(playback.currentTrack?.id, b.id);
  });

  group('reorderContext', () {
    List<String> next() => [for (final e in playback.upNext) e.track.id];

    test('follows the new order without touching the current song', () async {
      await playback.playTrack(b, contextQueue: [a, b, c, x], context: ctx);
      final loads = loader.loaded.length;
      await playback.reorderContext([
        x,
        c,
        b,
        a,
      ], ctx.withReordered(true, sortingCriteria: 'title,original_index'));

      expect(playback.currentTrack?.id, b.id);
      expect(playback.isPlaybackActive, isTrue);
      expect(loader.loaded.skip(loads), isNot(contains(b.id)));
      expect(next(), [a.id]);
      expect(playback.playbackContext.reordered, isTrue);
      expect(playback.playbackContext.sortingCriteria, 'title,original_index');
      await playback.nextTrack();
      expect(playback.currentTrack?.id, a.id);
    });

    test('a queued song counts from where the list was left', () async {
      await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
      playback.addToQueue(x);
      await playback.nextTrack();
      expect(playback.currentTrack?.id, x.id);

      await playback.reorderContext([c, a, b], ctx.withReordered(true));
      expect(playback.currentTrack?.id, x.id);
      expect(next(), [b.id]);
    });

    test('with shuffle on, the shuffled order stays', () async {
      playback.setShuffle(true);
      await playback.playTrack(a, contextQueue: [a, b, c, x], context: ctx);
      final before = next();
      await playback.reorderContext([x, c, b, a], ctx.withReordered(true));
      expect(next(), before);

      // Off again: on from the current song in the new order
      playback.setShuffle(false);
      expect(next(), isEmpty);
      expect(playback.currentTrack?.id, a.id);
    });

    test('ignores lists that are not playing', () async {
      await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
      const other = PlaybackContext.playlist('O', uri: 'spotify:playlist:o');
      await playback.reorderContext([c, b, a], other);
      expect(next(), [b.id, c.id]);
      // Not in the new list: there is no place to go on from
      await playback.reorderContext([c, b], ctx);
      expect(next(), [b.id, c.id]);
    });

    test('Liked Songs match under the name the server gives them', () async {
      await playback.playTrack(
        a,
        contextQueue: [a, b, c],
        context: const PlaybackContext.collection(
          'Liked',
          uri: 'spotify:user:me:collection',
        ),
      );
      await playback.reorderContext(
        [a, c, b],
        const PlaybackContext.collection(
          'Liked',
          uri: 'spotify:collection:tracks',
        ).withReordered(true),
      );
      expect(next(), [c.id, b.id]);
      expect(playback.playbackContext.uri, 'spotify:user:me:collection');
    });

    test('asks Connect first and keeps the order when it says no', () async {
      await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
      final sent = <List<String>>[];
      var accept = false;
      playback.remoteReorder = (context, tracks, current) async {
        expect(context.reordered, isTrue);
        expect(current.id, a.id);
        sent.add([for (final t in tracks) t.id]);
        return accept;
      };
      await playback.reorderContext([a, c, b], ctx.withReordered(true));
      expect(next(), [b.id, c.id]);
      expect(playback.playbackContext.reordered, isFalse);

      accept = true;
      await playback.reorderContext([a, c, b], ctx.withReordered(true));
      expect(next(), [c.id, b.id]);
      expect(sent, [
        [a.id, c.id, b.id],
        [a.id, c.id, b.id],
      ]);
    });

    test('an answer that comes after another pick is dropped', () async {
      await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
      final answer = Completer<bool>();
      playback.remoteReorder = (_, _, _) => answer.future;
      final done = playback.reorderContext([c, b, a], ctx.withReordered(true));
      await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
      answer.complete(true);
      await done;
      expect(playback.currentTrack?.id, b.id);
      expect(next(), [c.id]);
    });
  });

  group('remotePlay hook', () {
    test(
      'late remote failure cannot override a newer local track or pause',
      () async {
        final response = Completer<bool>();
        playback.remotePlay = (_, _, _) => response.future;
        final pending = playback.playTrack(a);
        await playback.playLocal(b);
        response.complete(false);
        await pending;
        expect(playback.currentTrack?.id, b.id);
        expect(loader.loaded, [b.id]);

        final contextResponse = Completer<bool>();
        playback.remotePlay = (_, _, _) => contextResponse.future;
        final pendingContext = playback.playContext([a, c], ctx);
        await playback.pause();
        contextResponse.complete(false);
        await pendingContext;
        expect(loader.loaded, [b.id]);
        expect(audio.isPlaying, isFalse);
      },
    );

    test('handled remotely: nothing is loaded or played locally', () async {
      final calls = <(PlaybackContext, String, String?)>[];
      playback.remotePlay = (context, tracks, start) async {
        calls.add((context, tracks.map((t) => t.id).join(','), start?.id));
        return true;
      };

      await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
      await playback.playContext([a, b, c], ctx);

      final ids = [a.id, b.id, c.id].join(',');
      expect(calls, [(ctx, ids, b.id), (ctx, ids, null)]);
      expect(loader.loaded, isEmpty);
      expect(playback.currentTrack, isNull);
    });

    test('经 Connect 点歌时随请求带上默认循环方式（切换歌单 / 从头播放），同一歌单内点歌沿用当前', () async {
      playback.updateDefaultRepeatMode(SpotifyRepeatMode.context);
      playback.setRepeatMode(
        SpotifyRepeatMode.off,
      ); // E.g. changed by the server's previous state
      final seen = <SpotifyRepeatMode>[];
      playback.remotePlay = (_, _, _) async {
        seen.add(playback.repeatModeForNextPlay);
        return true;
      };

      await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
      await playback.playContext([a, b, c], ctx);
      expect(seen, [SpotifyRepeatMode.context, SpotifyRepeatMode.context]);
      // Nothing lingers after handing over to remote: reads afterwards return the
      // current repeat mode
      expect(playback.repeatModeForNextPlay, SpotifyRepeatMode.off);

      // Switching tracks within the same playlist (this device playing ctx) does
      // not reset to the default
      playback.remotePlay = null;
      await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
      playback.setRepeatMode(SpotifyRepeatMode.track);
      playback.remotePlay = (_, _, _) async {
        seen.add(playback.repeatModeForNextPlay);
        return true;
      };
      await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
      expect(seen.last, SpotifyRepeatMode.track);
    });

    test('declined: plays locally as usual', () async {
      playback.remotePlay = (_, _, _) async => false;

      await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);

      expect(playback.currentTrack?.id, b.id);
      expect(playback.upNext.map((e) => e.track.id), [c.id]);
    });
  });

  test('previous selects the previous track even after 3 seconds', () async {
    await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
    audio.positionController.add(const Duration(seconds: 10));

    await playback.previousTrack();
    expect(playback.currentTrack?.id, a.id);
  });

  group('smart previous', () {
    test('after 3.5 seconds restarts the current track', () async {
      playback.setSmartPrevious(true);
      await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
      audio.positionController.add(const Duration(seconds: 10));

      await playback.previousTrack();
      expect(playback.currentTrack?.id, b.id);
      expect(playback.position, Duration.zero);
    });

    test('within 3.5 seconds selects the previous track', () async {
      playback.setSmartPrevious(true);
      await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
      audio.positionController.add(const Duration(milliseconds: 3400));

      await playback.previousTrack();
      expect(playback.currentTrack?.id, a.id);
    });

    test('swipe gestures always switch tracks', () async {
      playback.setSmartPrevious(true);
      await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
      audio.positionController.add(const Duration(seconds: 10));

      await playback.previousTrack(allowRestart: false);
      expect(playback.currentTrack?.id, a.id);
    });

    test('is off by default and persisted', () async {
      expect(playback.smartPrevious, isFalse);
      playback.setSmartPrevious(true);
      final reloaded = PlaybackProvider(
        audio,
        (await StorageService.init()).playback,
        audioLoader: loader,
      );
      addTearDown(reloaded.dispose);
      expect(reloaded.smartPrevious, isTrue);
    });
  });

  test('playNext puts the track at the front of the user queue', () async {
    await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
    playback.addToQueue(x);
    playback.playNext(c);

    expect(playback.userQueue.map((e) => e.track.id), [c.id, x.id]);
    await playback.nextTrack();
    expect(playback.currentTrack?.id, c.id);
  });

  test(
    'receiver queue expands without reloading and retains history and local tail',
    () async {
      await playback.playLocal(b, contextQueue: [a, b]);
      audio.positionController.add(const Duration(seconds: 10));
      playback.setRepeatMode(SpotifyRepeatMode.context);
      playback.updateReceiverQueue([b, c, x]);
      playback.updateReceiverQueue([b, c]);
      expect(playback.upNext.map((e) => e.track.id), [c.id, x.id]);
      expect(loader.loaded, [b.id]);
      expect(playback.position, const Duration(seconds: 10));
      expect(playback.repeatMode, SpotifyRepeatMode.context);
      await playback.previousTrack();
      expect(playback.currentTrack?.id, a.id);
    },
  );

  test(
    'receiver queue end continues with the state machine instead of wrapping',
    () async {
      await playback.playLocal(a, contextQueue: [a, b]);
      playback.setRepeatMode(SpotifyRepeatMode.context);
      await playback.nextTrack();
      expect(playback.currentTrack?.id, b.id);
      playback.receiverWindow = () => [b, c, x];

      await playback.nextTrack();

      expect(playback.currentTrack?.id, c.id);
      expect(playback.upNext.map((e) => e.track.id), [x.id]);
    },
  );

  test('receiver context is remembered, unknown URIs are ignored', () async {
    await playback.playLocal(a, contextQueue: [a, b]);
    expect(playback.playbackContext.uri, isEmpty);
    playback.adoptReceiverContext(
      PlaybackContext.fromUri('spotify:internal:temp'),
    );
    expect(playback.playbackContext.uri, isEmpty);
    playback.adoptReceiverContext(
      PlaybackContext.fromUri('spotify:user:me:collection'),
    );
    expect(playback.playbackContext.uri, 'spotify:user:me:collection');
    expect(playback.playbackContext.type, 'collection');
    playback.adoptReceiverContext(PlaybackContext.fromUri('spotify:album:z'));
    expect(playback.playbackContext.type, 'album');
    expect(playback.playbackContext.name, isEmpty);
  });

  test(
    'receiver context name arriving later fills in without switching context',
    () async {
      await playback.playLocal(a, contextQueue: [a, b]);
      playback.adoptReceiverContext(PlaybackContext.fromUri('spotify:album:z'));
      var notified = 0;
      playback.addListener(() => notified++);
      playback.adoptReceiverContext(
        PlaybackContext.fromUri('spotify:album:z', name: 'Album Z'),
      );
      expect(playback.playbackContext.name, 'Album Z');
      expect(notified, 1);
      // The same name again does not notify
      playback.adoptReceiverContext(
        PlaybackContext.fromUri('spotify:album:z', name: 'Album Z'),
      );
      expect(notified, 1);
      // Switching context carries the new name directly
      playback.adoptReceiverContext(
        PlaybackContext.fromUri('spotify:playlist:p', name: 'List P'),
      );
      expect(playback.playbackContext.type, 'playlist');
      expect(playback.playbackContext.name, 'List P');
    },
  );

  test('display context shows the queue while a queued track plays', () async {
    await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
    playback.addToQueue(x);
    expect(playback.displayContext, ctx);

    await playback.nextTrack();
    expect(playback.currentTrack?.id, x.id);
    expect(playback.displayContext.kind, PlaybackContextKind.queue);
    expect(playback.playbackContext, ctx, reason: 'the real context is kept');

    await playback.nextTrack();
    expect(playback.currentTrack?.id, b.id);
    expect(playback.displayContext, ctx);

    playback.addToQueue(x);
    await playback.playFromUserQueue(0);
    expect(playback.displayContext.kind, PlaybackContextKind.queue);
    await playback.playFromUpNext(0);
    expect(playback.displayContext, ctx);
  });

  test(
    'as a Connect receiver the cluster decides queue / autoplay in the header',
    () async {
      await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
      // This device plays in the server window's order, and inserted tracks are
      // also "at the context position" in the local list, so only the cluster
      // marker can tell
      playback.adoptReceiverContext(ctx, fromQueue: true);
      expect(playback.displayContext.kind, PlaybackContextKind.queue);
      expect(playback.playbackContext, ctx);

      playback.adoptReceiverContext(PlaybackContext.autoplay(uri: ctx.uri));
      expect(playback.displayContext.kind, PlaybackContextKind.autoplay);
      expect(
        playback.playbackContext,
        ctx,
        reason: '续播只是展示，交接回 Connect 仍按原上下文',
      );

      playback.adoptReceiverContext(ctx);
      expect(playback.displayContext, ctx);

      // After moving to the next track the old marker no longer applies; wait for
      // the cluster
      playback.adoptReceiverContext(ctx, fromQueue: true);
      await playback.nextTrack();
      expect(playback.displayContext, ctx);

      // The continuation marker is cleared after a remote transfer away
      playback.adoptReceiverContext(PlaybackContext.autoplay(uri: ctx.uri));
      playback.endReceiverSession();
      expect(playback.displayContext, ctx);
    },
  );

  test(
    'receiver window from another device ignores a cluster still on the previous track',
    () async {
      const ctxA = PlaybackContext.playlist('A', uri: 'spotify:playlist:a');
      playback.updateDefaultRepeatMode(SpotifyRepeatMode.context);
      // Cluster snapshot: only trust the track it is currently describing (a in
      // A)
      var clusterTrack = a.uri;
      playback.receiverContext = (trackUri) =>
          trackUri == clusterTrack ? ctxA : PlaybackContext.none;
      await playback.playReceiverQueue(
        [a, b],
        startAt: Duration.zero,
        paused: true,
      );
      expect(playback.playbackContext, ctxA);
      playback.setRepeatMode(SpotifyRepeatMode.off);

      // Another device switches this device to B: the command arrives first while
      // the cluster still says a in A
      await playback.playReceiverQueue(
        [c, x],
        startAt: Duration.zero,
        paused: true,
      );
      expect(playback.playbackContext.uri, isNot(ctxA.uri));
      expect(
        playback.repeatMode,
        SpotifyRepeatMode.context,
        reason: '换了上下文，默认循环方式生效',
      );
      clusterTrack = c.uri;
      playback.adoptReceiverContext(
        const PlaybackContext.playlist('B', uri: 'spotify:playlist:b'),
      );
      expect(playback.playbackContext.name, 'B');
    },
  );

  test('without a receiver window the queue end still wraps', () async {
    await playback.playLocal(a, contextQueue: [a, b]);
    playback.setRepeatMode(SpotifyRepeatMode.context);
    await playback.nextTrack();
    playback.receiverWindow = () => const [];

    await playback.nextTrack();

    expect(playback.currentTrack?.id, a.id);
  });

  test(
    'receiver update ignores stale current tracks and replaces a changed future',
    () async {
      await playback.playLocal(a, contextQueue: [a, b, c]);
      playback.updateReceiverQueue([b, x]);
      expect(playback.upNext.map((e) => e.track.id), [b.id, c.id]);
      playback.addToQueue(b);
      playback.updateReceiverQueue([a, x]);
      expect(playback.upNext.map((e) => e.track.id), [x.id]);
      expect(playback.userQueue.single.track.id, b.id);
    },
  );

  test(
    'receiver update during a queued song keeps history and context tail',
    () async {
      await playback.playLocal(a, contextQueue: [a, b, c]);
      playback.addToQueue(x);
      await playback.nextTrack();
      playback.updateReceiverQueue([x, b]);

      expect(playback.currentTrack?.id, x.id);
      expect(playback.upNext.map((e) => e.track.id), [b.id, c.id]);
      expect(loader.loaded, [a.id, x.id]);
      await playback.previousTrack();
      expect(playback.currentTrack?.id, a.id);
    },
  );

  test(
    'shuffle keeps the current track and queues every other track once',
    () async {
      await playback.playTrack(b, contextQueue: [a, b, c, x], context: ctx);
      unawaited(playback.toggleShuffle());

      expect(playback.currentTrack?.id, b.id);
      final upNextIds = playback.upNext.map((e) => e.track.id).toSet();
      expect(upNextIds, {a.id, c.id, x.id});

      unawaited(playback.toggleShuffle());
      expect(playback.upNext.map((e) => e.track.id), [c.id, x.id]);
    },
  );

  test('repeat context wraps around, repeat off stops at the end', () async {
    await playback.playTrack(c, contextQueue: [a, b, c], context: ctx);
    expect(playback.canSkipNext, isFalse);

    await playback.nextTrack();
    expect(
      playback.currentTrack?.id,
      c.id,
      reason: 'repeat off: stays on last track',
    );

    unawaited(playback.cycleRepeatMode());
    expect(playback.repeatMode, SpotifyRepeatMode.context);
    expect(
      playback.canSkipNext,
      isTrue,
      reason: 'SMTC must enable next when context repeat can wrap',
    );
    await playback.nextTrack();
    expect(playback.currentTrack?.id, a.id);
  });

  group('autoplay', () {
    const radio = PlaybackContext.playlist(
      'Radio',
      uri: 'spotify:playlist:radio',
    );
    final seeds = <String>[];

    setUp(() {
      seeds.clear();
      playback.autoplaySource = (seed) async {
        seeds.add(seed.id);
        // Radio often includes the seed track itself, which should be removed
        return (tracks: [seed, x, a], context: radio);
      };
    });

    test('列表播完后以最后一首为种子播放相似歌曲', () async {
      expect(playback.autoplay, isTrue);
      await playback.playTrack(c, contextQueue: [a, b, c], context: ctx);

      await playback.nextTrack();

      expect(seeds, [c.id]);
      expect(playback.currentTrack?.id, x.id);
      expect(playback.upNext.map((e) => e.track.id), [a.id]);
    });

    test('续播后顶栏只写「为你推荐」，电台歌单仍用于播放', () async {
      await playback.playTrack(c, contextQueue: [a, b, c], context: ctx);

      await playback.nextTrack();

      final now = playback.playbackContext;
      expect(now.kind, PlaybackContextKind.autoplay);
      expect(now.name, isEmpty);
      expect(now.uri, radio.uri);
    });

    test('关闭后停在最后一首，且设置持久化', () async {
      playback.setAutoplay(false);
      expect((await StorageService.init()).playback.autoplay, isFalse);
      await playback.playTrack(c, contextQueue: [a, b, c], context: ctx);

      await playback.nextTrack();

      expect(seeds, isEmpty);
      expect(playback.currentTrack?.id, c.id);
    });

    test('循环模式不触发；未到末尾不触发', () async {
      await playback.playTrack(b, contextQueue: [a, b, c], context: ctx);
      await playback.nextTrack();
      expect(playback.currentTrack?.id, c.id);

      unawaited(playback.cycleRepeatMode());
      await playback.nextTrack();
      expect(playback.currentTrack?.id, a.id);
      expect(seeds, isEmpty);
    });

    test('列表播完取相似歌曲期间仍算在播放，不会先报停止', () async {
      final pending = Completer<void>();
      playback.autoplaySource = (seed) async {
        await pending.future;
        return (tracks: [x], context: radio);
      };
      await playback.playTrack(c, contextQueue: [a, b, c], context: ctx);
      audio.stateController.add(PlayerState(true, ProcessingState.ready));
      await Future<void>.delayed(Duration.zero);
      expect(playback.isPlaying, isTrue);

      audio.emitCompleted();
      await Future<void>.delayed(Duration.zero);
      expect(playback.isPlaybackActive, isTrue);

      pending.complete();
      await until(() => playback.currentTrack?.id == x.id);
    });

    test('相似歌曲一直取不回来时超时停下', () {
      fakeAsync((async) {
        playback.autoplaySource = (_) => Completer<Never>().future;
        playback.playTrack(c, contextQueue: [a, b, c], context: ctx);
        async.flushMicrotasks();

        var done = false;
        playback.nextTrack().then((_) => done = true);
        async.flushMicrotasks();
        expect(done, isFalse);

        async.elapse(PlaybackProvider.autoplayFetchTimeout);
        async.flushMicrotasks();
        expect(done, isTrue);
        expect(playback.isPlaybackActive, isFalse);
        expect(playback.currentTrack?.id, c.id);
      });
    });

    test('取不到相似歌曲时照旧停在最后一首', () async {
      playback.autoplaySource = (_) async => throw Exception('offline');
      await playback.playTrack(c, contextQueue: [a, b, c], context: ctx);

      await playback.nextTrack();

      expect(playback.currentTrack?.id, c.id);
    });

    test('等待期间用户点了别的歌：不覆盖', () async {
      final pending = Completer<void>();
      playback.autoplaySource = (seed) async {
        await pending.future;
        return (tracks: [x], context: radio);
      };
      await playback.playTrack(c, contextQueue: [a, b, c], context: ctx);

      final ending = playback.nextTrack();
      await playback.playTrack(a, contextQueue: [a, b], context: ctx);
      pending.complete();
      await ending;

      expect(playback.currentTrack?.id, a.id);
    });
  });

  test('duplicate completed events only advance once', () async {
    await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
    audio.emitCompleted();
    audio.emitCompleted();
    await Future<void>.delayed(Duration.zero);

    expect(playback.currentTrack?.id, b.id);
  });

  test(
    'up next can be reordered and trimmed without touching the context',
    () async {
      await playback.playTrack(a, contextQueue: [a, b, c, x], context: ctx);

      playback.reorderUpNext(2, 0);
      expect(playback.upNext.map((e) => e.track.id), [x.id, b.id, c.id]);

      playback.removeFromUpNext(1);
      expect(playback.upNext.map((e) => e.track.id), [x.id, c.id]);

      await playback.playFromUpNext(1);
      expect(playback.currentTrack?.id, c.id);
      expect(playback.upNext, isEmpty);
    },
  );

  test('isPlayingContext reflects the active context uri', () async {
    await playback.playTrack(a, contextQueue: [a, b], context: ctx);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));

    expect(playback.isPlayingContext(ctx.uri), isTrue);
    expect(playback.isPlayingContext('spotify:album:other'), isFalse);
  });

  test(
    'switching playlists applies defaultRepeatMode even after manual repeat change',
    () async {
      const otherCtx = PlaybackContext.playlist(
        'Other',
        uri: 'spotify:playlist:other',
      );
      playback.updateDefaultRepeatMode(SpotifyRepeatMode.context);
      await playback.playTrack(a, contextQueue: [a, b], context: ctx);
      expect(playback.repeatMode, SpotifyRepeatMode.context);

      // Manually switching to repeat-one within the current playlist: picking a
      // track in the same playlist keeps repeat-one
      unawaited(playback.cycleRepeatMode());
      expect(playback.repeatMode, SpotifyRepeatMode.track);
      await playback.playTrack(b, contextQueue: [a, b], context: ctx);
      expect(playback.repeatMode, SpotifyRepeatMode.track);

      // Switching to a new playlist: the default repeat mode applies again
      await playback.playTrack(c, contextQueue: [c, x], context: otherCtx);
      expect(playback.repeatMode, SpotifyRepeatMode.context);
    },
  );

  group('播放错误', () {
    testWidgets('offline backs off, replays once, then stops', (tester) async {
      loader.failures[a.id] = const SocketException('Network is unreachable');
      final attempts = <int>[];
      playback.retryNotifier.addListener(() {
        final retry = playback.retryNotifier.value;
        if (retry != null && !retry.waiting) attempts.add(retry.attempt);
      });
      final pending = playback.playTrack(a, contextQueue: [a, b], context: ctx);
      await tester.pump();
      expect(loader.loaded, [a.id]);

      // Round one: backoff waits grow each time (1+2+...+limit seconds).
      for (var i = 1; i <= PlaybackRetry.limit; i++) {
        expect(playback.retryNotifier.value?.attempt, i);
        expect(playback.retryNotifier.value?.delay, Duration(seconds: i));
        await tester.pump(Duration(milliseconds: i * 1000 - 1));
        expect(loader.loaded.length, i);
        await tester.pump(const Duration(milliseconds: 1));
      }
      // Budget used up: the whole track is replayed once (load number limit+2),
      // and the backoff after it
      // has already started timing too (the attempt read now is beat 1 of the
      // second round of backoff).
      expect(loader.loaded.length, PlaybackRetry.limit + 2);
      expect(playback.retryNotifier.value?.attempt, 1);
      expect(playback.retryNotifier.value?.waiting, isTrue);
      expect(playback.currentTrack?.id, a.id);

      // Round two: the backoff of this replay round (1+2+...+limit seconds).
      for (var i = 1; i <= PlaybackRetry.limit; i++) {
        expect(playback.retryNotifier.value?.attempt, i);
        expect(playback.retryNotifier.value?.delay, Duration(seconds: i));
        await tester.pump(Duration(milliseconds: i * 1000 - 1));
        expect(loader.loaded.length, PlaybackRetry.limit + 1 + i);
        await tester.pump(const Duration(milliseconds: 1));
      }
      await pending;

      // Stop after two rounds (each round is 1 initial load + limit backoff
      // retries): no more self-replay, leaving it to the user to tap "Retry".
      expect(
        loader.loaded.length,
        (1 + PlaybackRetry.limit) * 2,
        reason: '退避重试一轮后重放，重放一轮后收手，不能越挫越勇',
      );
      expect(playback.currentTrack?.id, a.id);
      expect(playback.playbackError?.kind, TrackPlaybackFailure.network);
      expect(playback.retryNotifier.value, isNull);
      expect(playback.isBuffering, isFalse);
      expect(
        attempts,
        List.generate(
          PlaybackRetry.limit * 2,
          (i) => i % PlaybackRetry.limit + 1,
        ),
      );
      await tester.pump(const Duration(minutes: 1));
      expect(
        loader.loaded.length,
        (1 + PlaybackRetry.limit) * 2,
        reason: '报错之后再等多久也不会自己再来一轮',
      );
    });

    testWidgets(
      'connection recovery plays the same song at the requested position',
      (tester) async {
        loader.failures[a.id] = const SocketException('Failed host lookup');
        final pending = playback.playTrack(a);
        await tester.pump();
        await playback.seekTo(const Duration(seconds: 12));
        loader.failures.clear();
        await tester.pump(const Duration(seconds: 1));
        await pending;
        expect(loader.loaded, [a.id, a.id]);
        expect(audio.playedFiles, hasLength(1));
        expect(playback.position, const Duration(seconds: 12));
        expect(playback.retryNotifier.value, isNull);
        expect(playback.playbackError, isNull);
      },
    );

    testWidgets('pause and changing track cancel a pending retry', (
      tester,
    ) async {
      loader.failures[a.id] = const SocketException('Network is unreachable');
      final pending = playback.playTrack(a);
      await tester.pump();
      await playback.togglePlayPause();
      await pending;
      await tester.pump(const Duration(seconds: 20));
      expect(loader.loaded, [a.id]);
      expect(playback.retryNotifier.value, isNull);
      expect(playback.isBuffering, isFalse);

      final again = playback.togglePlayPause();
      await tester.pump();
      await playback.playTrack(b);
      await again;
      await tester.pump(const Duration(seconds: 20));
      expect(loader.loaded, [a.id, a.id, b.id]);
      expect(playback.currentTrack?.id, b.id);
    });

    testWidgets('sign out cancels offline retry and clears playback', (
      tester,
    ) async {
      loader.failures[a.id] = const SocketException('Network is unreachable');
      final pending = playback.playTrack(a);
      await tester.pump();
      await playback.discardSession();
      await pending;
      await tester.pump(const Duration(seconds: 20));
      expect(loader.loaded, [a.id]);
      expect(playback.currentTrack, isNull);
      expect(playback.retryNotifier.value, isNull);
      expect(audio.isPlaying, isFalse);
    });

    const unavailable = TrackPlaybackException(
      TrackPlaybackFailure.unavailable,
      '这首歌仅提供 DRM 加密格式',
    );

    test('成功加载后播放本地文件，无错误', () async {
      await playback.playTrack(a, contextQueue: [a, b], context: ctx);

      expect(loader.loaded, [a.id]);
      expect(audio.playedFiles, hasLength(1));
      expect(playback.playbackError, isNull);
      expect(playback.isBuffering, isFalse);
      expect(loader.prefetched, [b.id], reason: '开始播放后预取下一首');
    });

    test('不可播放的曲目：暴露错误并自动跳到下一首', () async {
      loader.failures[a.id] = unavailable;
      final events = <PlaybackError>[];
      final sub = playback.playbackErrors.listen(events.add);

      await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
      await Future<void>.delayed(Duration.zero);

      expect(playback.currentTrack?.id, b.id);
      expect(audio.playedFiles, hasLength(1));
      // The error is kept on auto-skip so the UI can read which track was skipped
      // and why
      final error = playback.playbackError!;
      expect(error.track.id, a.id);
      expect(error.kind, TrackPlaybackFailure.unavailable);
      expect(error.skipped, isTrue);
      expect(error.messageWithTrack, contains(a.name));
      expect(events.map((e) => e.track.id), [a.id]);
      await sub.cancel();
    });

    test('自动跳过不可播放的曲目时，顶栏来源跟着新曲目走', () async {
      // A queued track cannot play → auto-jump back to the context: "Playing from
      // queue" is no longer shown
      await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
      loader.failures[x.id] = unavailable;
      playback.addToQueue(x);
      await playback.nextTrack();
      await Future<void>.delayed(Duration.zero);
      expect(playback.currentTrack?.id, b.id);
      expect(playback.displayContext, ctx);

      // A context track cannot play → auto-jump to the track inserted into the
      // queue: "Playing from queue" is shown
      loader.failures[c.id] = unavailable;
      playback.addToQueue(x);
      loader.failures.remove(x.id);
      await playback.playFromUpNext(0);
      await Future<void>.delayed(Duration.zero);
      expect(playback.currentTrack?.id, x.id);
      expect(playback.displayContext.kind, PlaybackContextKind.queue);
    });

    test('最后一首不可播放时不再跳，错误保留', () async {
      loader.failures[b.id] = unavailable;

      await playback.playTrack(b, contextQueue: [a, b], context: ctx);

      expect(playback.currentTrack?.id, b.id);
      expect(playback.playbackError?.skipped, isFalse);
      expect(audio.playedFiles, isEmpty);
      expect(playback.isBuffering, isFalse);
    });

    test('连续多首都不可播放：跳过次数有上限，不会死循环', () async {
      for (final t in [a, b, c]) {
        loader.failures[t.id] = unavailable;
      }
      unawaited(
        playback.cycleRepeatMode(),
      ); // Repeating the context: it could loop forever

      await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);

      expect(loader.loaded.length, lessThanOrEqualTo(4));
      expect(playback.playbackError, isNotNull);
      expect(playback.isBuffering, isFalse);
    });

    test('连续 3 首不可播放：停在第 3 首并标记自动暂停；「下一首」可继续', () async {
      for (final t in [a, b, c]) {
        loader.failures[t.id] = unavailable;
      }
      final events = <PlaybackError>[];
      final sub = playback.playbackErrors.listen(events.add);

      await playback.playTrack(a, contextQueue: [a, b, c, x], context: ctx);
      await Future<void>.delayed(Duration.zero);

      expect(playback.pauseAfterFailures, isTrue, reason: '默认开启');
      expect(playback.currentTrack?.id, c.id, reason: '第 3 首失败后不再跳到第 4 首');
      expect(audio.playedFiles, isEmpty);
      expect(
        events.map((e) => (e.skipped, e.autoPaused, e.consecutiveFailures)),
        [(true, false, 1), (true, false, 2), (false, true, 3)],
      );

      await playback.nextTrack();
      expect(playback.currentTrack?.id, x.id);
      expect(audio.playedFiles, hasLength(1));
      await sub.cancel();
    });

    test('关闭「连续无法播放时暂停」：继续跳过直到可播放的曲目，并持久化', () async {
      for (final t in [a, b, c]) {
        loader.failures[t.id] = unavailable;
      }
      playback.setPauseAfterFailures(false);

      await playback.playTrack(a, contextQueue: [a, b, c, x], context: ctx);
      await Future<void>.delayed(Duration.zero);

      expect(playback.currentTrack?.id, x.id);
      expect(audio.playedFiles, hasLength(1));
      final reloaded = PlaybackProvider(
        audio,
        (await StorageService.init()).playback,
        audioLoader: loader,
      );
      addTearDown(reloaded.dispose);
      expect(reloaded.pauseAfterFailures, isFalse);
    });

    test('未登录（无加载器）：提示请先登录，不跳歌', () async {
      SharedPreferences.setMockInitialValues({});
      final bare = PlaybackProvider(
        audio,
        (await StorageService.init()).playback,
      );
      addTearDown(bare.dispose);

      await bare.playTrack(a, contextQueue: [a, b], context: ctx);

      expect(bare.currentTrack?.id, a.id);
      expect(bare.playbackError?.kind, TrackPlaybackFailure.notSignedIn);
      expect(bare.playbackError?.skipped, isFalse);
    });

    test('网络错误不跳歌；再点播放会重试并清除错误', () async {
      loader.failures[a.id] = const TrackPlaybackException(
        TrackPlaybackFailure.network,
        '网络异常',
      );

      await playback.playTrack(a, contextQueue: [a, b], context: ctx);
      expect(playback.currentTrack?.id, a.id);
      expect(playback.playbackError?.kind, TrackPlaybackFailure.network);

      loader.failures.clear();
      await playback.togglePlayPause();

      expect(playback.playbackError, isNull);
      expect(audio.playedFiles, hasLength(1));
    });

    test('非 TrackPlaybackException 的意外错误被归为网络类提示', () async {
      loader.failures[a.id] = StateError('boom');

      await playback.playTrack(a, contextQueue: [a], context: ctx);

      expect(playback.playbackError?.kind, TrackPlaybackFailure.network);
    });

    test('clearPlaybackError 清除错误并通知', () async {
      loader.failures[a.id] = unavailable;
      await playback.playTrack(a, contextQueue: [a], context: ctx);
      var notified = 0;
      playback.addListener(() => notified++);

      playback.clearPlaybackError();

      expect(playback.playbackError, isNull);
      expect(notified, 1);
    });

    test('用户主动换歌会清除上一首的错误', () async {
      loader.failures[a.id] = unavailable;
      await playback.playTrack(a, contextQueue: [a], context: ctx);
      expect(playback.playbackError, isNotNull);

      await playback.playTrack(b, contextQueue: [b], context: ctx);
      expect(playback.playbackError, isNull);
    });

    test('不可用标记的曲目（isPlayable=false）直接判为不可播放', () async {
      final blocked = a.copyWith(isPlayable: false);

      await playback.playTrack(blocked, contextQueue: [blocked], context: ctx);

      expect(loader.loaded, isEmpty, reason: '不应为不可播放曲目发起下载');
      expect(playback.playbackError?.kind, TrackPlaybackFailure.unavailable);
    });

    test('出口在中国大陆时拦截起播，网络变动切回大陆时暂停正在播放的曲目', () async {
      LoginRegionCheck.resetForTest();
      addTearDown(LoginRegionCheck.resetForTest);
      var code = 'CN';
      final gate = PlaybackRegionGate(probe: () async => LoginRegion(code));
      final gated = PlaybackProvider(
        audio,
        (await StorageService.init()).playback,
        audioLoader: loader,
        regionGate: gate,
      );
      addTearDown(gated.dispose);

      await gated.playTrack(a, contextQueue: [a, b], context: ctx);
      expect(loader.loaded, isEmpty, reason: '出口在 CN 时不加载音频');
      expect(gated.currentTrack?.id, a.id);
      expect(gated.playbackError?.kind, TrackPlaybackFailure.regionBlocked);
      expect(gated.isPlaybackActive, isFalse);

      // Switching the node to overseas: tapping play loads and plays normally
      code = 'JP';
      gate.markNetworkChanged();
      await gated.togglePlayPause();
      expect(loader.loaded, [a.id]);
      expect(gated.playbackError, isNull);
      expect(gated.isPlaybackActive, isTrue);

      // A network change back to CN mid-playback: re-checked live and paused
      // automatically
      code = 'CN';
      gate.markNetworkChanged();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(gated.playbackError?.kind, TrackPlaybackFailure.regionBlocked);
      expect(gated.isPlaybackActive, isFalse);
      expect(audio.isPlaying, isFalse);
    });
  });
}
