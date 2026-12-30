import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../protocol/progressive_download.dart';

/// Playable content for a DRM track (encrypted fMP4 downloaded via the
/// protocol + a localized HLS manifest + a key reverse proxy).
///
/// Played by the EME engine (WebView2 + Widevine); just_audio cannot decode
/// such files.
class EmeTrackContent {
  /// Local path of the encrypted fMP4.
  final String m4aPath;

  /// Raw sneaktables policy=1 HLS manifest (with EXT-X-KEY/MAP/BYTERANGE).
  final String m3u8;

  /// The file's file_id (hex). It is also the FPS content ID for macOS
  /// FairPlay (see fairplay.dart).
  final String fileIdHex;

  const EmeTrackContent({
    required this.m4aPath,
    required this.m3u8,
    required this.fileIdHex,
  });
}

/// A runtime error during EME playback (license exchange failed / fatal
/// HLS.js error / Widevine unavailable, etc.).
///
/// Unlike load failures, these errors only surface after the source is in
/// place. They bubble up to PlaybackProvider through [AudioEngine.emeErrors]
/// and become a user-visible message (instead of silently sitting at 0:00).
class EmePlaybackException implements Exception {
  /// Error details (HLS.js details / license failure reason), mainly for
  /// troubleshooting and classification.
  final String message;

  /// The device lacks Widevine / a CDM: decryption is impossible and retrying
  /// is pointless.
  final bool isWidevineMissing;

  /// Web sign-in state is missing, or an auth endpoint that relies on the Web
  /// token explicitly returned 401: suggest signing in again.
  final bool webSignInSuggested;

  /// Spotify rate-limited the DRM license request (HTTP 429). Nothing is
  /// wrong with the track or the connection; trying again later works.
  final bool licenseThrottled;

  /// Spotify refused the DRM license request (HTTP 403). The connection is
  /// fine, so checking the network would not help.
  final bool licenseRefused;

  /// The installed WebView2 version when the license was refused and that
  /// version is old enough to be the likely reason; null otherwise.
  final String? outdatedWebView;

  /// The original error, for log troubleshooting only.
  final Object? cause;

  const EmePlaybackException(
    this.message, {
    this.isWidevineMissing = false,
    this.webSignInSuggested = false,
    this.licenseThrottled = false,
    this.licenseRefused = false,
    this.outdatedWebView,
    this.cause,
  });

  @override
  String toString() => message;
}

/// The native player failed before reading the local playlist.
class LocalPlaylistException extends EmePlaybackException {
  const LocalPlaylistException(super.message, {super.cause});
}

/// The playback engine actually producing sound (shown in the UI; decides
/// whether the local output device can be switched).
enum PlaybackEngineKind {
  /// just_audio local player (libmpv on Windows / Linux; local files,
  /// podcasts, non-DRM streams).
  localPlayer,

  /// WebView2 / Chrome EME playback (sound comes from the browser engine).
  webView,

  /// Native Android Media3 / MediaDrm playback.
  androidDrm,
}

/// The engine currently producing sound; null if nothing has played yet.
/// Each engine updates it when its source is in place.
final ValueNotifier<PlaybackEngineKind?> activePlaybackEngine = ValueNotifier(
  null,
);

/// Unified audio engine abstraction: PlaybackProvider depends only on this
/// and does not care whether just_audio or EME is underneath.
///
/// Streams and methods follow just_audio's semantics (PlayerState /
/// ProcessingState reuse just_audio's types), which makes fake
/// implementations easy in tests and switching between the two engines easy.
abstract class AudioEngine {
  Stream<Duration> get positionStream;
  Stream<Duration?> get durationStream;
  Stream<PlayerState> get playerStateStream;

  /// Stream of EME runtime errors (license exchange failed / fatal HLS error
  /// / Widevine unavailable). Only the EME engine emits events; the local
  /// (just_audio) engine keeps an empty stream.
  Stream<EmePlaybackException> get emeErrors;

  Duration get position;
  Duration? get duration;
  bool get isPlaying;

  /// Whether a source has been loaded.
  bool get hasSource;

  /// Plays a local, already decrypted audio file (OGG/MP3, etc.).
  Future<void> playFile(
    String path, {
    Duration? initialPosition,
    bool autoplay = true,
  });

  /// Streams while downloading (a track that is still downloading).
  Future<void> playStream(
    ProgressiveAudio audio, {
    Duration? initialPosition,
    bool autoplay = true,
  });

  /// Plays a DRM track (EME / Widevine). Unsupported by default (only the
  /// EME engine implements it).
  Future<void> playEme(
    EmeTrackContent content, {
    Duration? initialPosition,
    bool autoplay = true,
  }) {
    throw UnimplementedError('该引擎不支持 EME 播放');
  }

  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volume);
  Future<void> stop();

  void dispose();
}

/// Optional capability: actively syncs the current playback position to the
/// underlying engine (e.g. after WebView2 EME is throttled in the
/// background).
abstract interface class PositionSyncable {
  Future<void> syncPosition();
}
