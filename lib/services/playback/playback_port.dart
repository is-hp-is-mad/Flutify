import 'package:flutter/foundation.dart';

import '../../models/audio_playback_info.dart';
import '../../models/connect_cluster.dart';
import '../../models/playback_context.dart';
import '../../models/playback_error.dart';
import '../../models/playback_state.dart';
import '../../models/track.dart';

/// Local playback state and control port (used by the system media controls
/// `MediaControlsSync` / `ConnectMediaSource`, decoupling `services/` from a
/// reverse dependency on `PlaybackProvider`).
abstract interface class LocalPlaybackMediaPort implements Listenable {
  ValueListenable<Duration> get positionNotifier;
  SpotifyTrack? get currentTrack;
  Duration get position;
  Duration get duration;
  bool get isPlaying;
  bool get isBuffering;
  bool get isPlaybackActive;
  bool get canSkipNext;
  PlaybackError? get playbackError;
  PlaybackContext get playbackContext;

  /// The source shown in the player screen's top bar (differs from
  /// [playbackContext] for queue inserts / autoplay continuation).
  PlaybackContext get displayContext;

  List<SpotifyTrack> upcomingTracks(int limit);
  Future<bool> playUpcoming(int index, String trackId);
  Future<void> togglePlayPause();
  Future<void> pause();
  Future<void> stop();
  Future<void> nextTrack();
  Future<void> previousTrack();
  Future<void> seekTo(Duration position);
}

/// Host control port for the Connect receiver (used by `PlaybackReceiverHost`,
/// decoupling it from `PlaybackProvider`).
abstract interface class ReceiverPlaybackPort implements Listenable {
  ValueListenable<Duration> get positionNotifier;
  SpotifyTrack? get currentTrack;
  Duration get position;
  Duration get duration;
  bool get isPlaying;
  bool get isBuffering;
  bool get isLoadingTrack;

  /// Whether a pick sent through this device's Connect receiver is still
  /// waiting for the server to push it back.
  bool get hasPendingPick;
  bool get shuffle;
  SpotifyRepeatMode get repeatMode;
  double get volume;
  AudioPlaybackInfo get audioPlaybackInfo;

  Future<bool> Function({bool? shuffle, SpotifyRepeatMode? repeat})?
  get syncOptionsBeforeApply;
  set syncOptionsBeforeApply(
    Future<bool> Function({bool? shuffle, SpotifyRepeatMode? repeat})? callback,
  );

  List<SpotifyTrack> Function()? get receiverWindow;
  set receiverWindow(List<SpotifyTrack> Function()? callback);

  Future<void> playReceiverQueue(
    List<SpotifyTrack> currentAndNext, {
    required Duration startAt,
    required bool paused,
  });

  void updateReceiverQueue(List<SpotifyTrack> tracks);

  /// Replaces the list after the current track with the server's full queue
  /// (the local tail isn't kept).
  void replaceReceiverUpcoming(List<SpotifyTrack> currentAndNext);

  /// This device stops playing as a Connect player (transferred away remotely /
  /// state cleared).
  void endReceiverSession();
  void setShuffle(bool enabled);
  void setRepeatMode(SpotifyRepeatMode mode);
  Future<void> seekTo(Duration position);
  Future<void> pause();
  Future<void> togglePlayPause();

  /// Starts or resumes the current track; never pauses.
  Future<void> resume();
  void setVolume(double value, {bool persist = true});
}

/// An entry of the local queue: [uid] tells entries of the same list apart.
typedef QueueItem = ({int uid, SpotifyTrack track});

/// The part of the local queue around the current track.
typedef QueueWindow = ({
  /// Context tracks before the current one, in play order.
  List<QueueItem> previous,

  /// Tracks the user queued up; they play first.
  List<QueueItem> queued,

  /// Context tracks after the current one, in play order.
  List<QueueItem> upcoming,

  /// The next round of a repeating context, when [upcoming] reaches its end.
  List<QueueItem> nextRound,
  bool playingFromQueue,

  /// Position of the current context track in its context.
  int contextIndex,
});

/// Playback port for this device's connect-state player (used by
/// `PlaybackDeviceHost`). There this device owns the queue: it reports what is
/// in it and edits it on request.
abstract interface class DevicePlaybackPort implements Listenable {
  ValueListenable<Duration> get positionNotifier;
  SpotifyTrack? get currentTrack;
  Duration get position;
  Duration get duration;
  bool get isBuffering;
  bool get isPlaybackActive;
  bool get shuffle;
  SpotifyRepeatMode get repeatMode;
  double get volume;
  PlaybackContext get playbackContext;

  QueueWindow queueWindow({required int before, required int after});

  /// Replaces the first [replacedQueued] queued and [replacedUpcoming] context
  /// tracks after the current one. Entries with a uid from [queueWindow] keep
  /// their identity; a null uid adds a new track.
  void editQueue({
    required List<({int? uid, SpotifyTrack track})> queued,
    required List<({int? uid, SpotifyTrack track})> upcoming,
    required int replacedQueued,
    required int replacedUpcoming,
  });

  /// Fills in tracks of the queue that so far only had a URI.
  void fillTrackInfo(Iterable<SpotifyTrack> tracks);

  /// Plays here, never on another device.
  Future<void> playLocal(
    SpotifyTrack track, {
    List<SpotifyTrack>? contextQueue,
    PlaybackContext? context,
    Duration? startAt,
    bool paused = false,
  });
  Future<void> playFromUserQueue(int index);
  Future<void> playFromUpNext(int index);
  void addToQueue(SpotifyTrack track);
  void setShuffle(bool enabled);
  void setRepeatMode(SpotifyRepeatMode mode);
  Future<void> nextTrack();
  Future<void> previousTrack();
  Future<void> seekTo(Duration position);
  Future<void> pause();
  Future<void> resume();
  void setVolume(double value, {bool persist = true});
}

/// Remote Connect control port (used by `ConnectMediaSource`, decoupling it
/// from `ConnectProvider`).
abstract interface class RemoteConnectMediaPort implements Listenable {
  ValueListenable<Duration> get position;
  SpotifyTrack? get displayTrack;
  ConnectPlayerState get player;
  int get serverNowMs;

  bool controlsRemote({
    required bool localPlaying,
    required bool localHasTrack,
  });

  Future<void> togglePlayPause();
  Future<void> pause();
  Future<void> skipNext();
  Future<void> skipPrevious();
  Future<void> seekTo(int positionMs);
}
