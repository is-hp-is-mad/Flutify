import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/platform/flutify_platform.dart';
import '../../models/track.dart';
import '../playback/playback_port.dart';
import '../widget/widget_bridge.dart';
import 'system_media_controls.dart';

/// An alternative source for the media card (e.g. the remote Connect device
/// while playing on another device; see [ConnectMediaSource]).
///
/// When [active] is true, the system media card shows its track / playback
/// state / progress and system buttons go to [handle]; otherwise this device
/// is shown and controlled as usual.
abstract interface class MediaSourceOverride {
  /// Notifies when [active], [track] or [playbackInfo] may change.
  Listenable get changes;

  /// Playback position (for seeking and periodic sync).
  ValueListenable<Duration> get position;

  bool get active;

  /// The current track; null when it isn't a track (podcast episode, etc.),
  /// which clears the card.
  MediaTrackInfo? get track;

  MediaPlaybackInfo get playbackInfo;

  /// Handles a system button; returns true if handled, so this device doesn't
  /// respond.
  bool handle(MediaControlEvent event);
}

/// The clip playing in the discovery feed (see [WatchFeedMediaSource]).
abstract interface class WatchFeedSource implements MediaSourceOverride {
  /// Whether the clip runs, heard or muted.
  bool get running;
}

/// Syncs playback state to the system media controls and forwards system
/// buttons to [PlaybackProvider] (or to [override] while it has taken over, or
/// to the discovery feed while its clip is what the user hears).
///
/// Rules:
/// - Track, play / pause, buffering and whether skipping is allowed are sent
///   only when they change (PlaybackProvider notifies very often, so this
///   diffs);
/// - Progress: seeks (more than 2 seconds off the time-extrapolated position)
///   are sent immediately; on platforms where the system doesn't extrapolate
///   progress (Windows), it's also sent every [timelineInterval] while playing.
///   Smaller differences only go to a [PositionFollower], such as lyrics;
/// - The system "play / pause" decides whether to toggle based on the current
///   state, so repeated presses don't flip the state the wrong way;
/// - Switching between this device, [override] and the discovery feed counts as
///   a track change and resends the track and state.
class MediaControlsSync {
  final LocalPlaybackMediaPort playback;
  final SystemMediaControls controls;
  final WidgetBridge? widget;

  static const Duration timelineInterval = Duration(seconds: 5);

  /// Maximum number of tracks shown in the home-screen widget's "up next" list.
  static const int widgetQueueLength = 6;

  static final ValueNotifier<WatchFeedSource?> _openFeed = ValueNotifier(null);

  /// The discovery feed on screen, for keys the system doesn't send here.
  static WatchFeedSource? get openFeed => _openFeed.value;

  /// The discovery feed on screen: its clip gets the system media card and the
  /// media buttons.
  static void openWatchFeed(WatchFeedSource source) => _openFeed.value = source;

  /// A page that closes late must not take a newer page's clip away, so only
  /// the open [source] can be closed.
  static void closeWatchFeed(WatchFeedSource source) {
    if (identical(_openFeed.value, source)) _openFeed.value = null;
  }

  WatchFeedSource? _watchFeed;

  /// Something else plays while the feed is silent, for example a song started
  /// from an album page on top of it. The card stays there, also when that is
  /// paused, until a clip runs again.
  bool _feedYielded = false;

  MediaSourceOverride? _override;
  StreamSubscription<MediaControlEvent>? _events;
  StreamSubscription<MediaControlEvent>? _webEvents;
  // The track key has a source prefix, so it's resent even when the local and
  // remote track happen to be the same
  String? _trackKey;
  MediaTrackInfo? _lastTrack;
  MediaPlaybackInfo? _lastPlayback;
  DateTime _lastPlaybackAt = DateTime.now();
  // Diff key for the widget's up-next list (source name + track id)
  String? _widgetQueueKey;
  // Set after a system stop / notification dismissal until playback becomes
  // active again, so incidental provider updates do not repost the cleared
  // notification or media session. The feed has its own: a clip that plays
  // brings its own card back, not that of the paused song behind it.
  bool _sessionStopped = false;
  bool _feedStopped = false;

  // Track key the widget shows; it keeps its track when the card is cleared
  String? _widgetKey;

  MediaControlsSync(
    this.playback,
    this.controls, {
    this.widget,
    Stream<MediaControlEvent>? webMediaEvents,
  }) {
    widget?.onPlayQueueItem = _playQueueItem;
    widget?.onButton = (button) => _onEvent(MediaButtonEvent(button));
    playback.addListener(_sync);
    playback.positionNotifier.addListener(_onPosition);
    _events = controls.events.listen((event) => _onSystemEvent(event, 'app'));
    _webEvents = webMediaEvents?.listen(
      (event) => _onSystemEvent(event, 'page'),
    );
    _openFeed.addListener(_onWatchFeed);
    _onWatchFeed();
    // The last session was already restored synchronously in the
    // PlaybackProvider constructor; still no track means there's no session,
    // so clear the stale track the previous process left in the widget
    if (_trackKey == null) unawaited(widget?.clear());
    if (FlutifyPlatform.isOhos) unawaited(widget?.ready());
  }

  /// Attaches / replaces the alternative source (main.dart attaches Connect at
  /// app launch).
  set override(MediaSourceOverride? value) {
    _override?.changes.removeListener(_sync);
    _override?.position.removeListener(_onPosition);
    _override = value;
    value?.changes.addListener(_sync);
    value?.position.addListener(_onPosition);
    _sync();
  }

  void _onWatchFeed() {
    _watchFeed?.changes.removeListener(_sync);
    _watchFeed?.position.removeListener(_onPosition);
    final feed = _watchFeed = _openFeed.value;
    feed?.changes.addListener(_sync);
    feed?.position.addListener(_onPosition);
    _sync();
  }

  bool get _remote => _override?.active ?? false;

  /// The feed while the card belongs to it.
  WatchFeedSource? get _feed {
    final feed = _watchFeed;
    return feed != null && feed.active && !_feedYielded ? feed : null;
  }

  /// Who the card belongs to; null is the queue on this device.
  MediaSourceOverride? get _source => _feed ?? (_remote ? _override : null);

  void _updateFeedYielded() {
    final feed = _watchFeed;
    if (feed == null || !feed.active) {
      _feedYielded = false;
    } else if (_infoOf(_remote ? _override : null).playing &&
        !feed.playbackInfo.playing) {
      _feedYielded = true;
    } else if (feed.running) {
      _feedYielded = false;
    }
  }

  void _sync() {
    _updateFeedYielded();
    final feed = _feed;
    final source = _source;
    final track = source == null ? _localTrack() : source.track;
    if (track == null) {
      final wasStopped = _sessionStopped;
      _sessionStopped = false;
      if (_trackKey != null || _lastTrack != null || wasStopped) {
        _trackKey = null;
        _lastTrack = null;
        _lastPlayback = null;
        unawaited(controls.setTrack(null));
        unawaited(_pushWidgetTrack(null, null));
      }
      return;
    }
    final from = feed != null
        ? 'feed'
        : source != null
        ? 'remote'
        : 'local';
    final key = '$from:${track.id}';
    _pushWidgetQueue();
    final next = _playbackInfo();
    if (feed != null ? _feedStopped : _sessionStopped) {
      if (!next.playing) {
        // The card was cleared while this one had it, and the other one that
        // showed since then is gone now
        if (_trackKey != null) {
          _trackKey = null;
          _lastTrack = null;
          _lastPlayback = null;
          unawaited(controls.setTrack(null));
        }
        if (key != _widgetKey) unawaited(_pushWidgetTrack(key, track));
        return;
      }
      if (feed != null) {
        _feedStopped = false;
      } else {
        _sessionStopped = false;
      }
    }
    if (key != _trackKey || !_sameTrack(track, _lastTrack)) {
      _trackKey = key;
      _lastTrack = track;
      unawaited(controls.setTrack(track));
      unawaited(_pushWidgetTrack(key, track));
      _lastPlayback = null;
    }
    final last = _lastPlayback;
    if (last == null ||
        last.playing != next.playing ||
        last.muted != next.muted ||
        last.buffering != next.buffering ||
        last.canNext != next.canNext ||
        last.canPrevious != next.canPrevious) {
      _push(next);
    }
  }

  /// A local WebKit session can replace the system command list without
  /// changing the queue. Refresh the native controls even if the state
  /// cached by _sync is unchanged. Leave Connect and the watch feed alone.
  void refreshLocalControls(Future<void> Function() refreshPage) {
    if (_source != null || _lastTrack == null) return;
    unawaited(refreshPage());
    _push(_playbackInfo());
  }

  void _onPosition() {
    final last = _lastPlayback;
    if (last == null || _trackKey == null) return;
    final now = DateTime.now();
    final elapsed = now.difference(_lastPlaybackAt);
    // A muted clip runs on behind a card that says "paused"
    final runs = last.playing || (last.muted ?? false);
    final expected = runs && !last.buffering
        ? last.position + elapsed
        : last.position;
    final position = _source?.position.value ?? playback.position;
    // On a clip of half a minute two seconds off is easy to see
    final tolerance = Duration(seconds: _feed == null ? 2 : 1);
    final jumped = (position - expected).abs() > tolerance;
    final periodic =
        controls.needsPeriodicTimeline &&
        last.playing &&
        elapsed >= timelineInterval;
    if (jumped || periodic) {
      _push(_playbackInfo());
    } else if (controls case final PositionFollower follower) {
      follower.followPosition(position);
    }
  }

  void _push(MediaPlaybackInfo info) {
    _lastPlayback = info;
    _lastPlaybackAt = DateTime.now();
    unawaited(controls.setPlayback(info));
    final track = _lastTrack;
    if (track != null && track.id.isNotEmpty) {
      unawaited(widget?.update(track, info));
    }
  }

  // Sync the home-screen widget when the track changes; clear it when there's
  // no track
  Future<void> _pushWidgetTrack(String? key, MediaTrackInfo? track) {
    _widgetKey = key;
    final bridge = widget;
    if (bridge == null) return Future.value();
    if (track == null || track.id.isEmpty) {
      _widgetQueueKey = null;
      return bridge.clear();
    }
    return bridge.update(track, _playbackInfo());
  }

  // The up-next list is sent only when its content changes; during remote
  // playback (Connect) the local queue is irrelevant and the list is empty
  void _pushWidgetQueue() {
    final bridge = widget;
    if (bridge == null) return;
    final remote = _remote;
    // Same as the player screen's top bar: queue inserts / continued playback /
    // loose sources have no "from xx", so the original playlist name isn't
    // shown
    final display = playback.displayContext;
    final contextName = remote || display.followsTrack ? '' : display.name;
    final next = remote
        ? const <MediaTrackInfo>[]
        : [
            for (final t in playback.upcomingTracks(widgetQueueLength))
              trackInfo(t),
          ];
    final key = [contextName, for (final t in next) t.id].join('\u0000');
    if (key == _widgetQueueKey) return;
    _widgetQueueKey = key;
    unawaited(bridge.updateQueue(contextName, next));
  }

  Future<bool> _playQueueItem(int index, String trackId) {
    if (_remote) return Future.value(false);
    return playback.playUpcoming(index, trackId);
  }

  MediaTrackInfo? _localTrack() {
    final track = playback.currentTrack;
    return track == null ? null : trackInfo(track, duration: playback.duration);
  }

  static bool _sameTrack(MediaTrackInfo? a, MediaTrackInfo? b) =>
      identical(a, b) ||
      (a != null &&
          b != null &&
          a.id == b.id &&
          a.title == b.title &&
          a.artist == b.artist &&
          a.album == b.album &&
          a.artUrl == b.artUrl &&
          a.duration == b.duration);

  MediaPlaybackInfo _playbackInfo() => _infoOf(_source);

  MediaPlaybackInfo _infoOf(MediaSourceOverride? source) {
    if (source != null) return source.playbackInfo;
    // Only an error that stops the current track counts. A track that was
    // skipped after failing, or a stream that broke while its buffered part
    // still plays, must not report "not playing": Android would drop the
    // foreground service and the play button would do nothing.
    final error = playback.playbackError;
    final hasError =
        error != null &&
        !error.skipped &&
        error.track.id == playback.currentTrack?.id &&
        !playback.isPlaying;
    return MediaPlaybackInfo(
      playing: !hasError && playback.isPlaybackActive,
      buffering:
          playback.isBuffering ||
          (playback.isPlaybackActive && !playback.isPlaying) ||
          hasError,
      position: playback.position,
      canNext: playback.canSkipNext,
      // Skip to the previous track if there is one; otherwise go back to the
      // start of this track.
      canPrevious: true,
    );
  }

  /// Track → system media card info (shared by local and remote).
  static MediaTrackInfo trackInfo(SpotifyTrack track, {Duration? duration}) =>
      MediaTrackInfo(
        id: track.id,
        title: track.name,
        artist: track.artistNames,
        album: track.album?.name ?? '',
        artUrl: track.coverUrl,
        duration: duration ?? Duration(milliseconds: track.durationMs),
      );

  /// Logs who asked for a pause: on iOS both the app and its player page
  /// receive the system's buttons, and a pause that nobody pressed has to be
  /// traceable in a diagnostic log.
  void _onSystemEvent(MediaControlEvent event, String source) {
    if (event case MediaButtonEvent(
      :final button,
    ) when button == MediaButton.pause || button == MediaButton.stop) {
      debugPrint('[media] 系统要求 ${button.name}（经 $source）');
    }
    _onEvent(event);
  }

  void _onEvent(MediaControlEvent event) {
    final endsSession =
        event is MediaButtonEvent &&
        event.button == MediaButton.stop &&
        SystemMediaControls.stopEndsSession;
    if (endsSession) _endSession();
    if (!_feedYielded && (_watchFeed?.handle(event) ?? false)) return;
    if (_override?.handle(event) ?? false) return;
    switch (event) {
      case MediaButtonEvent(button: MediaButton.play):
        if (!playback.isPlaybackActive) unawaited(playback.togglePlayPause());
      case MediaButtonEvent(button: MediaButton.stop) when endsSession:
        unawaited(playback.stop());
      case MediaButtonEvent(button: MediaButton.pause || MediaButton.stop):
        unawaited(playback.pause());
      case MediaButtonEvent(button: MediaButton.toggle):
        unawaited(playback.togglePlayPause());
      case MediaButtonEvent(button: MediaButton.next):
        unawaited(playback.nextTrack());
      case MediaButtonEvent(button: MediaButton.previous):
        unawaited(playback.previousTrack());
      case MediaSeekEvent(:final position):
        unawaited(playback.seekTo(position));
    }
  }

  /// Clears the system card and keeps it cleared until something plays again
  /// (see [SystemMediaControls.stopEndsSession]).
  void _endSession() {
    final wasPlaying = _lastPlayback?.playing ?? false;
    final track = _lastTrack;
    final last = _lastPlayback;
    _sessionStopped = _feedStopped = true;
    _trackKey = null;
    _lastTrack = null;
    _lastPlayback = null;
    unawaited(controls.setTrack(null));
    if (wasPlaying && track != null && track.id.isNotEmpty && last != null) {
      unawaited(
        widget?.update(
          track,
          MediaPlaybackInfo(
            playing: false,
            buffering: false,
            position: last.position,
            canNext: last.canNext,
            canPrevious: last.canPrevious,
          ),
        ),
      );
    }
  }

  void dispose() {
    if (widget?.onPlayQueueItem == _playQueueItem) {
      widget?.onPlayQueueItem = null;
    }
    _openFeed.removeListener(_onWatchFeed);
    _watchFeed?.changes.removeListener(_sync);
    _watchFeed?.position.removeListener(_onPosition);
    _override?.changes.removeListener(_sync);
    _override?.position.removeListener(_onPosition);
    playback.removeListener(_sync);
    playback.positionNotifier.removeListener(_onPosition);
    _events?.cancel();
    _webEvents?.cancel();
    controls.dispose();
  }
}
