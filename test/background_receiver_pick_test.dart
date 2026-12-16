import 'dart:io';
import 'dart:math';

import 'package:fake_async/fake_async.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/protocol/track_audio_loader.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_track_audio_source.dart';
import 'fixtures/sample_catalog.dart';

/// A track picked through this device's Connect receiver while playback is
/// paused, with the app sent to the background right after the tap.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();

  const a = SampleCatalog.track1;
  const b = SampleCatalog.track2;
  const c = SampleCatalog.track3;
  const ctx = PlaybackContext.playlist('B', uri: 'spotify:playlist:b');

  late PlaybackPrefsStore prefs;
  late FakeAudioPlayerService audio;
  late FakeTrackAudioSource source;
  late PlaybackProvider playback;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = (await StorageService.init()).playback;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  void goBackground() {
    for (final state in const [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
  }

  void comeBack() {
    for (final state in const [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      binding.handleAppLifecycleStateChanged(state);
    }
  }

  /// Runs [body] in fake time with a provider that has played and then
  /// paused [a].
  void run(void Function(FakeAsync async) body) {
    fakeAsync((async) {
      audio = FakeAudioPlayerService();
      source = FakeTrackAudioSource();
      playback = PlaybackProvider(
        audio,
        prefs,
        random: Random(1),
        audioLoader: source,
      );
      playback.playTrack(a, contextQueue: [a, b]);
      async.flushMicrotasks();
      playback.pause();
      async.flushMicrotasks();
      expect(playback.isPlaybackActive, isFalse);
      body(async);
      playback.pause();
      async.flushMicrotasks();
      playback.dispose();
      async.flushMicrotasks();
    });
  }

  test('a receiver pick keeps the session active until the server answers', () {
    run((async) {
      playback.prepareReceiverQueue(ctx, [b, c], b);
      expect(
        playback.isPlaybackActive,
        isTrue,
        reason:
            'The Android media service must enter the foreground while the '
            'app is still visible.',
      );
      expect(playback.hasPendingPick, isTrue);

      goBackground();
      async.elapse(const Duration(seconds: 2));
      expect(playback.isPlaybackActive, isTrue);

      playback.playReceiverQueue([b, c], startAt: Duration.zero, paused: false);
      async.flushMicrotasks();
      expect(playback.hasPendingPick, isFalse);
      expect(playback.currentTrack?.id, b.id);
      expect(audio.isPlaying, isTrue);
    });
  });

  test('a pick the server never answers stops looking active', () {
    run((async) {
      playback.prepareReceiverQueue(ctx, [b, c], b);
      async.elapse(
        PlaybackProvider.receiverPickTimeout - const Duration(seconds: 1),
      );
      expect(playback.isPlaybackActive, isTrue);
      async.elapse(const Duration(seconds: 2));
      expect(playback.isPlaybackActive, isFalse);
      expect(playback.hasPendingPick, isFalse);
      expect(playback.currentTrack?.id, a.id);
    });
  });

  test('a paused server answer ends the pending pick without loading', () {
    run((async) {
      playback.prepareReceiverQueue(ctx, [b, c], b);
      playback.playReceiverQueue([b, c], startAt: Duration.zero, paused: true);
      async.flushMicrotasks();
      expect(playback.hasPendingPick, isFalse);
      expect(playback.isPlaybackActive, isFalse);
      expect(audio.isPlaying, isFalse);
    });
  });

  test('a remote resume of the same track plays while a pick is pending', () {
    run((async) {
      playback.prepareReceiverQueue(ctx, [a, b], a);
      // The server answers with the track that is already current, which the
      // receiver host turns into a resume.
      playback.resume();
      async.flushMicrotasks();
      expect(playback.hasPendingPick, isFalse);
      expect(audio.isPlaying, isTrue);
      expect(playback.isPlaybackActive, isTrue);
    });
  });

  test('pressing pause during a pending pick cancels it', () {
    run((async) {
      playback.prepareReceiverQueue(ctx, [b, c], b);
      playback.togglePlayPause();
      async.flushMicrotasks();
      expect(playback.hasPendingPick, isFalse);
      expect(playback.isPlaybackActive, isFalse);
    });
  });

  test('a second pick restarts the wait for the server', () {
    run((async) {
      playback.prepareReceiverQueue(ctx, [b, c], b);
      async.elapse(const Duration(seconds: 15));
      playback.prepareReceiverQueue(ctx, [c], c);
      async.elapse(const Duration(seconds: 10));
      expect(
        playback.isPlaybackActive,
        isTrue,
        reason: 'The second pick is still waiting for the server.',
      );
      async.elapse(PlaybackProvider.receiverPickTimeout);
      expect(
        playback.isPlaybackActive,
        isFalse,
        reason: 'An unanswered pick must not keep the session starting.',
      );
      expect(playback.hasPendingPick, isFalse);
    });
  });

  group('network failure while in the background', () {
    final offline = TrackPlaybackException(
      TrackPlaybackFailure.network,
      'offline',
      const SocketException('Network is unreachable'),
    );

    test('loads the track again when the app comes back', () {
      run((async) {
        goBackground();
        source.failures[b.id] = offline;
        playback.playReceiverQueue(
          [b, c],
          startAt: Duration.zero,
          paused: false,
        );
        async.elapse(const Duration(minutes: 1));
        expect(playback.currentTrack?.id, b.id);
        expect(playback.playbackError?.track.id, b.id);
        expect(playback.isPlaybackActive, isFalse);
        expect(audio.isPlaying, isFalse);

        source.failures.remove(b.id);
        final loadsBefore = source.loaded.length;
        comeBack();
        async.flushMicrotasks();
        expect(source.loaded.length, loadsBefore + 1);
        expect(playback.playbackError, isNull);
        expect(audio.isPlaying, isTrue);
      });
    });

    test('a failure in the foreground still waits for the user', () {
      run((async) {
        source.failures[b.id] = offline;
        playback.playReceiverQueue(
          [b, c],
          startAt: Duration.zero,
          paused: false,
        );
        async.elapse(const Duration(minutes: 1));
        expect(playback.playbackError?.track.id, b.id);

        source.failures.remove(b.id);
        final loadsBefore = source.loaded.length;
        goBackground();
        comeBack();
        async.flushMicrotasks();
        expect(source.loaded.length, loadsBefore);
        expect(audio.isPlaying, isFalse);
      });
    });

    test('a new pick after the failure clears the old error', () {
      run((async) {
        source.failures[b.id] = offline;
        playback.playReceiverQueue(
          [b, c],
          startAt: Duration.zero,
          paused: false,
        );
        async.elapse(const Duration(minutes: 1));
        expect(playback.playbackError?.track.id, b.id);

        playback.prepareReceiverQueue(ctx, [c], c);
        expect(playback.playbackError, isNull);
        expect(playback.isPlaybackActive, isTrue);
        expect(playback.hasPendingPick, isTrue);
      });
    });

    test('a failure that lands after coming back still reloads', () {
      // How many loads a foreground failure takes, retries included.
      var attempts = 0;
      run((async) {
        source.failures[b.id] = offline;
        playback.playReceiverQueue(
          [b, c],
          startAt: Duration.zero,
          paused: false,
        );
        async.elapse(const Duration(minutes: 1));
        attempts = source.loaded.where((id) => id == b.id).length;
      });
      expect(attempts, greaterThan(0));

      run((async) {
        goBackground();
        source.failures[b.id] = offline;
        source.failuresLeft[b.id] = attempts;
        playback.playReceiverQueue(
          [b, c],
          startAt: Duration.zero,
          paused: false,
        );
        async.flushMicrotasks();
        // Back before the load gave up: the resume event comes first.
        comeBack();
        async.elapse(const Duration(minutes: 1));

        expect(source.loaded.where((id) => id == b.id).length, attempts + 1);
        expect(playback.playbackError, isNull);
        expect(audio.isPlaying, isTrue);
      });
    });

    test('a reload that fails in the foreground waits for the user', () {
      run((async) {
        goBackground();
        source.failures[b.id] = offline;
        playback.playReceiverQueue(
          [b, c],
          startAt: Duration.zero,
          paused: false,
        );
        async.flushMicrotasks();
        comeBack();
        async.elapse(const Duration(minutes: 1));
        final loads = source.loaded.length;

        async.elapse(const Duration(minutes: 5));
        expect(source.loaded.length, loads);
        expect(playback.playbackError?.track.id, b.id);
        expect(playback.willRetryOnResume, isFalse);
      });
    });

    test('a provider created in the background knows it', () {
      goBackground();
      run((async) {
        source.failures[b.id] = offline;
        playback.playReceiverQueue(
          [b, c],
          startAt: Duration.zero,
          paused: false,
        );
        async.elapse(const Duration(minutes: 1));
        expect(playback.willRetryOnResume, isTrue);
      });
    });

    test('a failure long ago is not reloaded on return', () {
      run((async) {
        goBackground();
        source.failures[b.id] = offline;
        playback.playReceiverQueue(
          [b, c],
          startAt: Duration.zero,
          paused: false,
        );
        async.elapse(const Duration(minutes: 1));
        expect(playback.willRetryOnResume, isTrue);

        source.failures.remove(b.id);
        async.elapse(PlaybackProvider.retryOnResumeWindow);
        expect(playback.willRetryOnResume, isFalse);
        final loadsBefore = source.loaded.length;
        comeBack();
        async.flushMicrotasks();
        expect(source.loaded.length, loadsBefore);
        expect(audio.isPlaying, isFalse);
      });
    });

    test('a minimised desktop window is not reloaded on return', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        run((async) {
          goBackground();
          source.failures[b.id] = offline;
          playback.playReceiverQueue(
            [b, c],
            startAt: Duration.zero,
            paused: false,
          );
          async.elapse(const Duration(minutes: 1));
          expect(playback.playbackError?.track.id, b.id);
          expect(playback.willRetryOnResume, isFalse);

          source.failures.remove(b.id);
          final loadsBefore = source.loaded.length;
          comeBack();
          async.flushMicrotasks();
          expect(source.loaded.length, loadsBefore);
        });
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    test('a pause after the failure is not undone on return', () {
      run((async) {
        goBackground();
        source.failures[b.id] = offline;
        playback.playReceiverQueue(
          [b, c],
          startAt: Duration.zero,
          paused: false,
        );
        async.elapse(const Duration(minutes: 1));
        expect(playback.playbackError?.track.id, b.id);

        source.failures.remove(b.id);
        playback.pause();
        async.flushMicrotasks();
        final loadsBefore = source.loaded.length;
        comeBack();
        async.flushMicrotasks();
        expect(source.loaded.length, loadsBefore);
        expect(audio.isPlaying, isFalse);
      });
    });
  });
}
