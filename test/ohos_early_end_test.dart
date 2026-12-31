import 'dart:async';
import 'dart:math';

import 'package:flutify_app/core/platform/flutify_platform.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/playback_state.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/models/track_playback_exception.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_track_audio_source.dart';
import 'fixtures/sample_catalog.dart';

/// HarmonyOS's AVPlayer says "completed" when its source runs dry, too. These
/// songs are minutes long and end right after they start.
void main() {
  late FakeAudioPlayerService audio;
  late FakeTrackAudioSource loader;
  late PlaybackProvider playback;

  const a = SampleCatalog.track1;
  const b = SampleCatalog.track2;
  const c = SampleCatalog.track3;
  const x = SampleCatalog.track4;
  const ctx = PlaybackContext.playlist('Test', uri: 'spotify:playlist:test');

  Future<void> create({required bool ohos}) async {
    FlutifyPlatform.debugIsOhosOverride = ohos;
    addTearDown(() => FlutifyPlatform.debugIsOhosOverride = null);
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
    addTearDown(playback.dispose);
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 1));

  /// The player starts, and stops again at once.
  Future<void> startAndEnd([
    ProcessingState end = ProcessingState.completed,
  ]) async {
    audio.stateController.add(PlayerState(true, ProcessingState.ready));
    audio.stateController.add(PlayerState(true, end));
    await settle();
  }

  test('a song that has only just started is not skipped', () async {
    await create(ohos: true);
    await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);

    await startAndEnd();

    expect(playback.currentTrack?.id, a.id);
    expect(audio.seeks, hasLength(1));
    expect(playback.isPlaybackActive, isTrue);
  });

  test('repeat-one does not start such a song over for ever', () async {
    await create(ohos: true);
    await playback.playTrack(a, contextQueue: [a], context: ctx);
    playback.setRepeatMode(SpotifyRepeatMode.track);

    var rounds = 0;
    while (playback.isPlaybackActive && rounds < 40) {
      await startAndEnd();
      rounds++;
    }

    expect(rounds, lessThan(40));
    expect(
      playback.playbackError?.exception.kind,
      TrackPlaybackFailure.unavailable,
    );
  });

  test('a song that keeps stopping is skipped', () async {
    await create(ohos: true);
    await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
    final errors = <PlaybackError>[];
    playback.playbackErrors.listen(errors.add);

    for (var i = 0; i < 4; i++) {
      expect(playback.currentTrack?.id, a.id);
      await startAndEnd();
    }

    expect(playback.currentTrack?.id, b.id);
    expect(errors.single.track.id, a.id);
    expect(errors.single.skipped, isTrue);
  });

  test('three such songs in a row pause playback', () async {
    await create(ohos: true);
    await playback.playTrack(a, contextQueue: [a, b, c, x], context: ctx);

    for (var i = 0; i < 40 && playback.isPlaybackActive; i++) {
      await startAndEnd();
    }

    expect(playback.currentTrack?.id, c.id);
    expect(playback.playbackError?.autoPaused, isTrue);
  });

  test('a player that drops to idle mid-song is picked up again', () async {
    await create(ohos: true);
    await playback.playTrack(a, contextQueue: [a, b], context: ctx);

    await startAndEnd(ProcessingState.idle);

    expect(playback.currentTrack?.id, a.id);
    expect(audio.seeks, hasLength(1));
  });

  test('an end reported while the next song loads is ignored', () async {
    await create(ohos: true);
    await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);
    audio.stateController.add(PlayerState(true, ProcessingState.ready));

    final loading = playback.nextTrack();
    audio.emitCompleted();
    await loading;
    await settle();

    expect(playback.currentTrack?.id, b.id);
    expect(audio.seeks, isEmpty);
  });

  test('a song that could be over moves on', () async {
    await create(ohos: true);
    final short = SpotifyTrack(
      id: 'short',
      name: 'Short',
      uri: 'spotify:track:short',
      durationMs: 5000,
    );
    await playback.playTrack(short, contextQueue: [short, b], context: ctx);

    await startAndEnd();

    expect(playback.currentTrack?.id, b.id);
  });

  test('other platforms take the player at its word', () async {
    await create(ohos: false);
    await playback.playTrack(a, contextQueue: [a, b, c], context: ctx);

    await startAndEnd();

    expect(playback.currentTrack?.id, b.id);
    expect(audio.seeks, isEmpty);
  });
}
