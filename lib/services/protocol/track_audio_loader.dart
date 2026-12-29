import 'dart:io';

import '../../models/audio_playback_info.dart';
import '../../models/track_playback_exception.dart';
import '../audio/audio_engine.dart';
import 'audio_normalization.dart';
import 'progressive_download.dart';
import 'track_metadata.dart';

export '../../models/track_playback_exception.dart';
export 'audio_normalization.dart';
export 'progressive_download.dart' show ProgressiveAudio;

/// A playable audio source for one full-length track.
///
/// For regular sources, when [stream] is null, [file] is the cache file
/// already on disk; when non-null, play from the stream, and [file] is written
/// only after the download completes. DRM sources hand [emeContent] to the
/// matching engine; the encrypted file may still be written in the background,
/// and [downloadComplete] marks when it's fully on disk.
class LoadedAudio {
  final AudioPlaybackInfo playbackInfo;
  final File file;
  final TrackAudioFile source;
  final int? durationMs;
  final String trackId;

  /// The file's embedded loudness data (for volume normalization); null for
  /// MP3 / older caches without it.
  final AudioNormalization? normalization;

  /// Audio stream that plays while downloading (when [TrackAudioSource.open]
  /// misses the cache).
  final ProgressiveAudio? stream;

  /// EME content for DRM tracks; when non-null, the EME engine plays it ([file]
  /// is encrypted fMP4, which just_audio can't decode).
  final EmeTrackContent? emeContent;

  /// DRM sources can start playing before the whole track is on disk; this
  /// Future completes after the full download succeeds and throws on failure.
  /// When null there is no extra background download; for regular progressive
  /// streams the completion signal is still [stream.done].
  final Future<void>? downloadComplete;

  /// Called when the player no longer needs this source (track change / sign
  /// out); a streaming download with no other users is cancelled.
  /// Safe to call more than once.
  final void Function()? onRelease;

  const LoadedAudio({
    this.playbackInfo = const AudioPlaybackInfo(),
    required this.file,
    required this.source,
    required this.durationMs,
    required this.trackId,
    this.normalization,
    this.stream,
    this.emeContent,
    this.downloadComplete,
    this.onRelease,
  });

  String get path => file.path;

  void release() => onRelease?.call();
}

/// Track audio source abstraction: PlaybackProvider depends only on this, and
/// tests can use a stand-in (no real network needed).
abstract class TrackAudioSource {
  /// Gets a local playable file for a track (waits for the full download);
  /// throws [TrackPlaybackException] on failure.
  Future<LoadedAudio> load(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  });

  /// Gets playable audio as soon as possible: same as [load] when cached;
  /// otherwise returns a streaming [LoadedAudio.stream] as soon as the file
  /// header arrives. Throws [TrackPlaybackException] on failure.
  Future<LoadedAudio> open(
    String trackIdOrUri, {
    void Function(double progress)? progress,
  });

  /// Prefetches (fails silently without affecting current playback).
  Future<void> prefetch(String trackIdOrUri);
}

/// A [TrackAudioSource] that can start on a track before it is opened.
abstract interface class WarmableAudioSource {
  /// The track was picked and will be opened once the Connect server has
  /// answered: start what [TrackAudioSource.open] does now, so it joins in.
  /// Never requests a license; failures are left for the real open.
  void warmUp(String trackIdOrUri);
}
