import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/playback/audio_leases.dart';
import 'package:flutify_app/services/protocol/track_audio_loader.dart';
import 'package:flutify_app/services/protocol/track_metadata.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fakes/fake_audio_player_service.dart';
import 'fixtures/sample_catalog.dart';

/// Plays while downloading; releasing it cancels the download.
class _Download implements ProgressiveAudio {
  bool cancelled = false;

  @override
  int get length => 1000;
  @override
  String get contentType => 'audio/mpeg';
  @override
  double get progress => 0.1;
  @override
  Future<void> get done => Completer<void>().future;
  @override
  Stream<List<int>> read(int start, [int? end]) => const Stream.empty();
}

/// Everyone who opens a song while it is being opened gets the same object.
class _SharingSource implements TrackAudioSource {
  final Map<String, Future<LoadedAudio>> _inFlight = {};
  final Map<String, List<_Download>> downloads = {};

  @override
  Future<LoadedAudio> open(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) => _inFlight.putIfAbsent(trackIdOrUri, () async {
    await Future<void>.delayed(const Duration(milliseconds: 40));
    unawaited(_inFlight.remove(trackIdOrUri));
    final download = _Download();
    downloads.putIfAbsent(trackIdOrUri, () => []).add(download);
    return LoadedAudio(
      file: File('$trackIdOrUri.ogg'),
      source: TrackAudioFile(
        fileId: Uint8List(20),
        format: AudioFileFormat.oggVorbis160,
      ),
      durationMs: null,
      trackId: trackIdOrUri,
      stream: download,
      onRelease: () => download.cancelled = true,
    );
  });

  @override
  Future<LoadedAudio> load(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) => open(trackIdOrUri, progress: progress);

  @override
  Future<void> prefetch(String trackIdOrUri) async {}
}

/// Like the system player of HarmonyOS, which needs the end of the file before
/// it starts: a download that was cancelled can't be loaded.
class _Player extends FakeAudioPlayerService {
  _Download? playing;

  @override
  Future<void> playStream(
    ProgressiveAudio audio, {
    Duration? initialPosition,
    bool autoplay = true,
  }) async {
    await Future<void>.delayed(const Duration(milliseconds: 5));
    playing = audio as _Download;
    if (playing!.cancelled) {
      throw const TrackPlaybackException(
        TrackPlaybackFailure.unavailable,
        'cancelled',
      );
    }
    await super.playStream(
      audio,
      initialPosition: initialPosition,
      autoplay: autoplay,
    );
  }
}

void main() {
  const a = SampleCatalog.track1;
  const b = SampleCatalog.track2;
  const c = SampleCatalog.track3;
  const one = PlaybackContext.playlist('One', uri: 'spotify:playlist:one');
  const two = PlaybackContext.playlist('Two', uri: 'spotify:playlist:two');

  late _Player player;
  late _SharingSource source;
  late PlaybackProvider playback;
  late List<PlaybackError> errors;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final storage = await StorageService.init();
    player = _Player();
    source = _SharingSource();
    playback = PlaybackProvider(player, storage.playback, audioLoader: source);
    addTearDown(playback.dispose);
    errors = [];
    playback.playbackErrors.listen(errors.add);
  });

  Future<void> pick(SpotifyTrack track, [PlaybackContext context = one]) =>
      playback.playTrack(track, contextQueue: [a, b, c], context: context);

  /// Picks one after the other, each while the one before is being opened.
  Future<void> pickAll(
    List<SpotifyTrack> tracks, [
    PlaybackContext context = one,
  ]) async {
    final picks = <Future<void>>[];
    for (final track in tracks) {
      picks.add(pick(track, context));
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
    await Future.wait(picks);
  }

  void expectPlaying(SpotifyTrack track) {
    expect(errors, isEmpty);
    expect(playback.currentTrack?.id, track.id);
    expect(player.playing, same(source.downloads[track.id]!.last));
    expect(player.playing!.cancelled, isFalse);
  }

  test('a double click plays the song', () async {
    await pickAll([a, a]);

    expectPlaying(a);
  });

  test('going back to a song that is still being opened plays it', () async {
    await pickAll([a, b, a]);

    expectPlaying(a);
    expect(source.downloads[b.id]!.single.cancelled, isTrue);
  });

  test('a double click in another playlist plays the song', () async {
    await pick(a);
    await pickAll([b, b, b], two);

    expectPlaying(b);
    expect(source.downloads[a.id]!.single.cancelled, isTrue);
  });

  test('moving on still cancels a download nobody uses', () async {
    await pickAll([a, a]);
    await pickAll([b, c]);

    expectPlaying(c);
    expect(source.downloads[a.id]!.single.cancelled, isTrue);
    expect(source.downloads[b.id]!.single.cancelled, isTrue);
  });

  test('a lease waits for an attempt that may get the same audio', () async {
    final leases = AudioLeases();
    final first = await leases.open('a', () => source.open('a'));
    final later = Completer<LoadedAudio>();
    final second = leases.open('a', () => later.future);

    leases.release(first);
    expect(source.downloads['a']!.single.cancelled, isFalse);

    later.completeError(StateError('offline'));
    await expectLater(second, throwsStateError);
    expect(source.downloads['a']!.single.cancelled, isTrue);
  });
}
