import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/album.dart';
import '../../../models/artist.dart';
import '../../../models/audio_playback_info.dart';
import '../../../models/image.dart';
import '../../../models/playback_state.dart';
import '../../../models/track.dart';
import '../../playback/playback_port.dart';
import 'connect_receiver.dart';
import 'track_playback_state.dart';

/// Wires [ConnectReceiver] to the local [ReceiverPlaybackPort]:
/// - Remote commands → local playback
///   ([ReceiverPlaybackPort.playReceiverQueue] is not forwarded remotely);
/// - Local state changes (track change / pause / seek / 30 seconds played /
///   volume) → reported back to [ConnectReceiver].
///
/// Locally, tracks are queued in the state machine's auto-advance order: when
/// one finishes the player moves to the next by itself, and
/// [ConnectReceiver.onLocalTrackChanged] then maps back to the target state
/// in the state machine.
class PlaybackReceiverHost implements ReceiverHost {
  @override
  bool get isAudible => playback.isPlaying && !playback.isBuffering;
  @override
  AudioPlaybackInfo get audioPlaybackInfo => playback.audioPlaybackInfo;
  final ReceiverPlaybackPort playback;
  late final ConnectReceiver receiver;

  String? _lastTrackUri;
  bool _lastPlaying = false;
  int _lastPositionMs = 0;
  double _lastVolume;

  /// A remote command is running: local changes during it are caused by the
  /// command and are not reported.
  int _applyingCount = 0;
  bool get _applying => _applyingCount > 0;

  /// Called when this device starts playing outside Connect (resuming the
  /// last song, a track change in the local queue, etc.): hands the current
  /// track, upcoming tracks and position to the server, which sends them
  /// back to this device via replace_state. Like the official client, any
  /// playback is visible to other devices.
  Future<bool> Function(int positionMs)? handOver;
  bool _handingOver = false;
  String? _handedOverUri;
  String? _handoverTrackUri;
  int _handoverAttempts = 0;
  Timer? _handoverRetry;
  bool _disposed = false;
  final Duration handoverRetryDelay;
  int _commandGeneration = 0;
  int _handoverGeneration = 0;
  int _handOverHolds = 0;

  /// A user's track pick is being sent to this device's receiver via
  /// Connect: no automatic handoff meanwhile.
  bool get handOverHeld => _handOverHolds > 0;

  /// Called while a user's track pick is sent via Connect; the returned
  /// callback is called once the request ends (success or failure).
  ///
  /// After the pick is sent and before the server pushes the new state back,
  /// this device is still playing the previous track and the receiver is not
  /// yet active, so a finished registration or a playback state change would
  /// trigger an automatic handoff; a late handoff would hand the previous
  /// track back to the server, overriding the song the user just picked and
  /// leaving only the short window the server sent as the queue.
  /// No handoff retry on release: on success the receiver is already active,
  /// and on failure this device immediately switches to the picked song,
  /// whose playback state change triggers the handoff.
  void Function() holdHandOver() {
    _handOverHolds++;
    ++_handoverGeneration;
    _handoverRetry?.cancel();
    var released = false;
    return () {
      if (released) return;
      released = true;
      _handOverHolds--;
    };
  }

  /// Called when shuffle / repeat changes locally: sent to the server as a
  /// Connect command (with this device as the target), so other devices
  /// show it too.
  Future<bool> Function({
    bool? shuffle,
    bool? repeatContext,
    bool? repeatTrack,
  })?
  onLocalOptions;
  bool _applyingOptions = false;
  late bool _lastShuffle = playback.shuffle;
  late SpotifyRepeatMode _lastRepeat = playback.repeatMode;

  bool _optionsPending = false;
  Timer? _optionsTimer;
  bool? _expectedShuffle;
  SpotifyRepeatMode? _expectedRepeat;

  PlaybackReceiverHost(
    this.playback, {
    this.handoverRetryDelay = const Duration(seconds: 2),
  }) : _lastVolume = playback.volume {
    playback.syncOptionsBeforeApply = syncLocalOptions;
    playback.receiverWindow = _window;
    playback.addListener(_onPlaybackChanged);
    playback.positionNotifier.addListener(_onPosition);
  }

  void dispose() {
    _disposed = true;
    _optionsTimer?.cancel();
    if (identical(playback.syncOptionsBeforeApply, syncLocalOptions)) {
      playback.syncOptionsBeforeApply = null;
    }
    if (identical(playback.receiverWindow, _window)) {
      playback.receiverWindow = null;
    }
    ++_handoverGeneration;
    _handoverRetry?.cancel();
    playback.removeListener(_onPlaybackChanged);
    playback.positionNotifier.removeListener(_onPosition);
  }

  @override
  Future<void> load(
    TpStateMachine machine,
    List<int> order, {
    required int positionMs,
    required bool paused,
  }) async {
    final generation = ++_commandGeneration;
    final tracks = [
      for (final i in order)
        if (machine.state(i) case final state?)
          if (machine.trackOf(state) case final t?)
            if (!t.isAdvertisement) _toTrack(t),
    ];
    if (tracks.isEmpty) return;
    // What was handed back is the track already playing: only align position
    // / pause, don't reload
    if (playback.currentTrack?.uri == tracks.first.uri) {
      _lastTrackUri = tracks.first.uri;
      updateQueue(machine, order);
      return sync(positionMs: positionMs, paused: paused);
    }
    await _apply(() async {
      _lastTrackUri = tracks.first.uri;
      await playback.playReceiverQueue(
        tracks,
        startAt: Duration(milliseconds: positionMs),
        paused: paused,
      );
      // The server already shuffled the order; don't shuffle again locally.
      if (generation == _commandGeneration &&
          playback.currentTrack?.uri == tracks.first.uri) {
        playback.updateReceiverQueue(tracks);
      }
    });
  }

  List<SpotifyTrack> _window() {
    final w = receiver.window;
    if (w == null) return const [];
    return [
      for (final i in w.order)
        if (w.machine.state(i) case final state?)
          if (w.machine.trackOf(state) case final track?)
            if (!track.isAdvertisement) _toTrack(track),
    ];
  }

  @override
  void updateQueue(TpStateMachine machine, List<int> order) {
    _applyingCount++;
    try {
      playback.updateReceiverQueue([
        for (final i in order)
          if (machine.state(i) case final state?)
            if (machine.trackOf(state) case final track?)
              if (!track.isAdvertisement) _toTrack(track),
      ]);
    } finally {
      _applyingCount--;
    }
  }

  @override
  int get positionMs => playback.position.inMilliseconds;

  Future<bool> syncLocalOptions({
    bool? shuffle,
    SpotifyRepeatMode? repeat,
  }) async {
    final sender = onLocalOptions;
    if (!receiver.isActive || sender == null) return true;
    _optionsTimer?.cancel();
    _optionsPending = true;
    _expectedShuffle = shuffle;
    _expectedRepeat = repeat;
    if (shuffle != null) _lastShuffle = shuffle;
    if (repeat != null) _lastRepeat = repeat;
    _optionsTimer = Timer(const Duration(seconds: 5), () {
      _optionsPending = false;
      _expectedShuffle = null;
      _expectedRepeat = null;
    });
    final ok = await sender(
      shuffle: shuffle,
      repeatContext: repeat == null ? null : repeat != SpotifyRepeatMode.off,
      repeatTrack: repeat == null ? null : repeat == SpotifyRepeatMode.track,
    );
    if (!ok) {
      _optionsPending = false;
      _optionsTimer?.cancel();
    }
    return ok;
  }

  @override
  void applyOptions(TpOptions options) {
    debugPrint(
      '[Receiver] 服务端选项：shuffle=${options.shuffle} '
      'repeatContext=${options.repeatContext} repeatTrack=${options.repeatTrack}'
      '${_optionsPending ? '（等待本机改动生效中）' : ''}',
    );
    _applyingOptions = true;
    try {
      if (_optionsPending) {
        final matchesRepeat =
            _expectedRepeat == null ||
            _repeatModeOf(options) == _expectedRepeat;
        final matchesShuffle =
            _expectedShuffle == null || options.shuffle == _expectedShuffle;
        if (!matchesRepeat || !matchesShuffle) return;
        _optionsPending = false;
        _optionsTimer?.cancel();
      }
      if (options.shuffle case final shuffle?) playback.setShuffle(shuffle);
      if (options.repeatTrack != null || options.repeatContext != null) {
        playback.setRepeatMode(_repeatModeOf(options));
      }
      _lastShuffle = playback.shuffle;
      _lastRepeat = playback.repeatMode;
    } finally {
      _applyingOptions = false;
    }
  }

  static SpotifyRepeatMode _repeatModeOf(TpOptions options) {
    if (options.repeatTrack == true) return SpotifyRepeatMode.track;
    if (options.repeatContext == true) return SpotifyRepeatMode.context;
    return SpotifyRepeatMode.off;
  }

  @override
  Future<void> sync({required int? positionMs, required bool paused}) {
    final generation = ++_commandGeneration;
    return _apply(() async {
      if (positionMs != null &&
          (playback.position.inMilliseconds - positionMs).abs() > 2000) {
        await playback.seekTo(Duration(milliseconds: positionMs));
      }
      if (generation != _commandGeneration) return;
      if (paused) {
        // A paused push for the old track can arrive while a pick is still
        // on its way back from the server. That track is already paused;
        // pausing again would end the pending start and let the Android
        // foreground service go before the pick arrives.
        if (!playback.hasPendingPick) await playback.pause();
      } else if (!playback.isPlaying && !playback.isLoadingTrack) {
        // A remote resume while loading keeps the pending play intent. The UI
        // toggle cancels loading (and pauses a pick still waiting for the
        // server), so it must not be used for this state sync.
        await playback.resume();
      }
    });
  }

  /// Retries syncing the song still playing locally once registration is
  /// restored.
  void onReceiverRegistered() {
    if (_disposed) return;
    _handoverRetry?.cancel();
    _handedOverUri = null;
    _handoverAttempts = 0;
    _tryHandOver();
  }

  void _tryHandOver() {
    if (_disposed ||
        _applying ||
        _handingOver ||
        handOverHeld ||
        (_handoverRetry?.isActive ?? false)) {
      return;
    }
    final track = playback.currentTrack;
    if (!playback.isPlaying || receiver.isActive || track == null) return;
    if (_handoverTrackUri != track.uri) {
      _handoverTrackUri = track.uri;
      _handoverAttempts = 0;
    }
    final hand = handOver;
    if (hand == null || _handedOverUri == track.uri || _handoverAttempts >= 3) {
      return;
    }
    _handoverRetry?.cancel();
    _handingOver = true;
    final generation = _handoverGeneration;
    _handoverAttempts++;
    unawaited(() async {
      var succeeded = false;
      try {
        succeeded = await hand(playback.position.inMilliseconds);
      } catch (_) {
        // Registration not visible yet or a transient network error: try at
        // most twice more.
      } finally {
        _handingOver = false;
      }
      if (_disposed) return;
      if (generation != _handoverGeneration) {
        // An explicit local resume may have happened while this revoked request
        // was still in flight. Re-evaluate the current intent, never its result.
        _tryHandOver();
        return;
      }
      if (succeeded) _handedOverUri = track.uri;
      if (!succeeded || playback.currentTrack?.uri != track.uri) {
        _handoverRetry = Timer(handoverRetryDelay, _tryHandOver);
      }
    }());
  }

  @override
  void setVolume(double volume) {
    _lastVolume = volume;
    playback.setVolume(volume, persist: true);
  }

  @override
  Future<void> stop() {
    ++_commandGeneration;
    ++_handoverGeneration;
    _handoverRetry?.cancel();
    _handoverRetry = null;
    _handedOverUri = null;
    _handoverAttempts = 0;
    playback.endReceiverSession();
    return _apply(playback.pause);
  }

  Future<void> _apply(Future<void> Function() action) async {
    _applyingCount++;
    try {
      await action();
    } finally {
      _applyingCount--;
      _lastPlaying = playback.isPlaying;
      _lastPositionMs = playback.position.inMilliseconds;
    }
  }

  void _onPlaybackChanged() {
    if (_applying) return;
    final track = playback.currentTrack;
    final durationMs = playback.duration.inMilliseconds;
    final position = playback.position.inMilliseconds;
    if (track != null && track.uri != _lastTrackUri) {
      _lastTrackUri = track.uri;
      receiver.onLocalTrackChanged(track.uri, durationMs: durationMs);
    }
    // Playing but the server doesn't know: allow limited retries on failure,
    // and don't hand off again after success.
    if (!playback.isPlaying && !playback.isBuffering) {
      _handedOverUri = null;
      _handoverAttempts = 0;
      _handoverRetry?.cancel();
    }
    _tryHandOver();
    // "Not playing" while loading / buffering doesn't count as paused
    if (!playback.isBuffering && playback.isPlaying != _lastPlaying) {
      _lastPlaying = playback.isPlaying;
      receiver.onLocalPausedChanged(
        !_lastPlaying,
        positionMs: position,
        durationMs: durationMs,
      );
    }
    if (!_applyingOptions &&
        !_optionsPending &&
        (playback.shuffle != _lastShuffle ||
            playback.repeatMode != _lastRepeat)) {
      final shuffleChanged = playback.shuffle != _lastShuffle;
      final repeatChanged = playback.repeatMode != _lastRepeat;
      _lastShuffle = playback.shuffle;
      _lastRepeat = playback.repeatMode;
      if (receiver.isActive) {
        onLocalOptions?.call(
          shuffle: shuffleChanged ? _lastShuffle : null,
          repeatContext: repeatChanged
              ? _lastRepeat != SpotifyRepeatMode.off
              : null,
          repeatTrack: repeatChanged
              ? _lastRepeat == SpotifyRepeatMode.track
              : null,
        );
      }
    }
    if ((playback.volume - _lastVolume).abs() > 0.01) {
      _lastVolume = playback.volume;
      receiver.onLocalVolume(_lastVolume);
    }
  }

  void _onPosition() {
    final pos = playback.position.inMilliseconds;
    final prev = _lastPositionMs;
    _lastPositionMs = pos;
    if (_applying) return;
    final durationMs = playback.duration.inMilliseconds;
    // The position stream ticks about every 200ms; a jump of more than 3
    // seconds counts as a seek
    if ((pos - prev).abs() > 3000 &&
        playback.currentTrack?.uri == _lastTrackUri) {
      receiver.onLocalSeek(prev, pos, durationMs: durationMs);
    }
    receiver.onLocalProgress(pos, durationMs: durationMs);
  }

  static SpotifyTrack _toTrack(TpTrack t) {
    String idOf(String uri) => uri.split(':').last;
    final images = [for (final url in t.imageUrls) SpotifyImage(url: url)];
    return SpotifyTrack(
      id: idOf(t.uri),
      name: t.name,
      uri: t.uri,
      durationMs: t.durationMs,
      explicit: t.explicit,
      artists: [
        for (final a in t.artists)
          SpotifyArtist(id: idOf(a.uri), name: a.name, uri: a.uri),
      ],
      album: SpotifyAlbum(
        id: idOf(t.albumUri),
        name: t.albumName,
        uri: t.albumUri,
        images: images,
      ),
    );
  }
}
