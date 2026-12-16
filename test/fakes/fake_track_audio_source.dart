import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/services/protocol/track_audio_loader.dart';
import 'package:flutify_app/services/protocol/track_metadata.dart';

/// Network-free [TrackAudioSource] stand-in: returns success (a fake file)
/// or a preset failure per track id.
class FakeTrackAudioSource implements TrackAudioSource {
  /// Preset failures ([TrackPlaybackException] or any unexpected exception),
  /// keyed by track id. Tracks without a preset always load successfully.
  final Map<String, Object> failures = {};

  /// Optional limit on [failures]: a track listed here fails only this many
  /// more times, then loads successfully.
  final Map<String, int> failuresLeft = {};

  /// Track id of each load (in call order).
  final List<String> loaded = [];

  /// Track id of each prefetch.
  final List<String> prefetched = [];

  /// Preset loudness data (volume normalization tests), keyed by track id;
  /// tracks without a preset have no loudness data.
  final Map<String, AudioNormalization> normalization = {};

  @override
  Future<LoadedAudio> load(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) async {
    loaded.add(trackIdOrUri);
    final failure = failures[trackIdOrUri];
    final left = failuresLeft[trackIdOrUri];
    if (failure != null && (left == null || left > 0)) {
      if (left != null) failuresLeft[trackIdOrUri] = left - 1;
      throw failure;
    }
    progress?.call(1);
    return LoadedAudio(
      file: File('fake_audio_$trackIdOrUri.ogg'),
      source: TrackAudioFile(
        fileId: Uint8List(20),
        format: AudioFileFormat.oggVorbis160,
      ),
      durationMs: 1000,
      trackId: trackIdOrUri,
      normalization: normalization[trackIdOrUri],
    );
  }

  /// In the stand-in, "open" is the same as "load the whole track": it returns
  /// the local file directly, with no progressive streaming.
  @override
  Future<LoadedAudio> open(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  }) => load(trackIdOrUri, progress: progress);

  @override
  Future<void> prefetch(String trackIdOrUri) async =>
      prefetched.add(trackIdOrUri);
}
