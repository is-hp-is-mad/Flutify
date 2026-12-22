import 'dart:math';

import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/protocol/audio_normalization.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fakes/fake_track_audio_source.dart';
import 'fixtures/sample_catalog.dart';

/// Volume actually sent to the player = user volume × normalization factor ×
/// fade factor.
void main() {
  late StorageService storage;
  late FakeAudioPlayerService audio;
  late FakeTrackAudioSource loader;
  late PlaybackProvider playback;

  const a = SampleCatalog.track1;
  const b = SampleCatalog.track2;
  const ctx = PlaybackContext.playlist('Test', uri: 'spotify:playlist:test');

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
    audio = FakeAudioPlayerService();
    loader = FakeTrackAudioSource();
    playback = PlaybackProvider(
      audio,
      storage.playback,
      random: Random(42),
      audioLoader: loader,
    );
    playback.setVolume(0.8);
  });

  tearDown(() => playback.dispose());

  test(
    'normalization scales loud tracks only while enabled, and persists',
    () async {
      loader.normalization[a.id] = const AudioNormalization(
        trackGainDb: -6.0206,
        trackPeak: 0.9,
      );
      await playback.playTrack(a, contextQueue: const [a, b], context: ctx);
      expect(audio.lastVolume, closeTo(0.8, 1e-6), reason: '默认关闭');

      playback.setNormalizeVolume(true);
      expect(audio.lastVolume, closeTo(0.4, 1e-3));
      expect(storage.playback.normalizeVolume, isTrue);

      // Tracks without loudness data (old cache) play at the original volume
      await playback.nextTrack();
      expect(playback.currentTrack?.id, b.id);
      expect(audio.lastVolume, closeTo(0.8, 1e-6));

      playback.setNormalizeVolume(false);
      expect(storage.playback.normalizeVolume, isFalse);
    },
  );

  test('fade ramps in at the start and out before the end', () async {
    playback.setFadeSeconds(4);
    expect(storage.playback.fadeSeconds, 4);

    await playback.playTrack(a, contextQueue: const [a, b], context: ctx);
    audio.durationController.add(const Duration(seconds: 100));
    expect(audio.lastVolume, 0, reason: '从静音开始淡入');

    // Fade-in length = 4s / 2 = 2s; at 1s, linear is 0.5 and the squared curve
    // is 0.25
    audio.positionController.add(const Duration(seconds: 1));
    expect(audio.lastVolume, closeTo(0.8 * 0.25, 1e-3));

    audio.positionController.add(const Duration(seconds: 50));
    expect(audio.lastVolume, closeTo(0.8, 1e-6));

    // Fade out over the last 4s; with 2s left, linear is 0.5 and squared 0.25
    audio.positionController.add(const Duration(seconds: 98));
    expect(audio.lastVolume, closeTo(0.8 * 0.25, 1e-3));

    // Turning it off restores the original volume immediately
    playback.setFadeSeconds(0);
    expect(audio.lastVolume, closeTo(0.8, 1e-6));
  });

  test('fade seconds are clamped to the supported range', () {
    playback.setFadeSeconds(99);
    expect(playback.fadeSeconds, PlaybackProvider.maxFadeSeconds);
    playback.setFadeSeconds(-5);
    expect(playback.fadeSeconds, 0);
  });

  test('gain is off by default and changes nothing until switched on', () {
    expect(playback.volumeGainEnabled, isFalse);
    expect(playback.volumeGainDb, lessThan(0), reason: '打开开关就能听出变化');
    playback.setVolumeGainDb(-20);
    playback.setVolume(0.5);
    expect(playback.volumeGainFactor, 1);
    expect(audio.lastVolume, 0.5);

    playback.setVolumeGainEnabled(true);
    expect(storage.playback.volumeGainEnabled, isTrue);
    expect(audio.lastVolume, closeTo(0.05, 1e-6));

    playback.setVolumeGainEnabled(false);
    expect(audio.lastVolume, 0.5);
    expect(playback.volumeGainDb, -20, reason: '关掉再打开还是原来的数值');
  });

  test('gain scales the output without touching the user volume', () async {
    playback.setVolumeGainEnabled(true);
    playback.setVolumeGainDb(-20);
    expect(audio.lastVolume, closeTo(0.08, 1e-6));
    expect(playback.volume, 0.8, reason: '音量条和 Connect 上报的音量不变');
    expect(storage.playback.volumeGainDb, -20);

    // Works together with normalization
    loader.normalization[a.id] = const AudioNormalization(
      trackGainDb: -6.0206,
      trackPeak: 0.9,
    );
    playback.setNormalizeVolume(true);
    await playback.playTrack(a, contextQueue: const [a, b], context: ctx);
    expect(audio.lastVolume, closeTo(0.04, 1e-4));

    playback.setVolumeGainDb(0);
    expect(audio.lastVolume, closeTo(0.4, 1e-3));
  });

  test('gain previews while dragging are saved only on release', () {
    playback.setVolumeGainEnabled(true);
    playback.setVolumeGainDb(-20, persist: false);
    expect(audio.lastVolume, closeTo(0.08, 1e-6));
    expect(storage.playback.volumeGainDb, -10);
    playback.setVolumeGainDb(-20);
    expect(storage.playback.volumeGainDb, -20);
  });

  test('gain is clamped to attenuation only', () {
    playback.setVolumeGainDb(6);
    expect(playback.volumeGainDb, 0);
    playback.setVolumeGainDb(-99);
    expect(playback.volumeGainDb, PlaybackProvider.minVolumeGainDb);
  });

  test('muting and small volume steps still work at the lowest gain', () {
    playback.setVolumeGainEnabled(true);
    playback.setVolumeGainDb(PlaybackProvider.minVolumeGainDb);
    playback.setVolume(0.05);
    final quiet = audio.lastVolume;
    expect(quiet, greaterThan(0));
    playback.setVolume(0.03);
    expect(audio.lastVolume, lessThan(quiet));
    playback.toggleMute();
    expect(audio.lastVolume, 0);
  });
}
