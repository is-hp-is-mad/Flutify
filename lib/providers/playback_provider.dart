import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart'
    show AppLifecycleListener, AppLifecycleState, WidgetsBinding;
import 'package:just_audio/just_audio.dart';

import '../core/platform/flutify_platform.dart';
import '../models/audio_playback_info.dart';
import '../models/playback_context.dart';
import '../models/playback_error.dart';
import '../models/playback_retry.dart';
import '../models/playback_session.dart';
import '../models/playback_state.dart';
import '../models/track.dart';
import '../services/audio/audio_engine.dart';
import '../services/network/network_failure.dart';
import '../services/playback/audio_leases.dart';
import '../services/playback/early_end_guard.dart';
import '../services/playback/playback_port.dart';
import '../services/playback/playback_region_gate.dart';
import '../services/playback/playback_retry_controller.dart';
import '../services/playback/playback_start_trace.dart';
import '../services/playback/playback_volume_controller.dart';
import '../services/playback_session_store.dart';
import '../services/protocol/track_audio_loader.dart';
import '../services/storage/playback_prefs_store.dart';
import 'download_provider.dart';

export '../models/playback_error.dart';

/// A queue entry: [uid] is unique within its list and serves as a stable Key
/// for drag-to-reorder (the same song may be added to the queue several
/// times).
class QueueEntry {
  final int uid;
  final SpotifyTrack track;

  const QueueEntry(this.uid, this.track);
}

/// Remote playback takeover: see [PlaybackProvider.remotePlay].
typedef RemotePlayHandler =
    Future<bool> Function(
      PlaybackContext context,
      List<SpotifyTrack> tracks,
      SpotifyTrack? start,
    );

/// A new order for the list that is playing: see
/// [PlaybackProvider.remoteReorder].
typedef RemoteReorderHandler =
    Future<bool> Function(
      PlaybackContext context,
      List<SpotifyTrack> tracks,
      SpotifyTrack current,
    );

/// Playback state and queue management.
///
/// Performance conventions:
/// - Playback position (updated many times per second) is written only to
///   [positionNotifier] and **never** calls notifyListeners; widgets that
///   need the position rebuild locally via ValueListenableBuilder.
/// - Other low-frequency state (track change, play/pause, shuffle, repeat,
///   queue, volume) goes through notifyListeners; widgets should use
///   `context.select` to subscribe only to the fields they care about.
///
/// Queue semantics match Spotify:
/// - [userQueue]: tracks the user added via "Add to queue"; they play first
///   (Next in queue).
/// - [upNext]: the remaining tracks of the current context (playlist, album,
///   etc.) (Next from: ...).
class PlaybackProvider extends ChangeNotifier
    implements
        LocalPlaybackMediaPort,
        ReceiverPlaybackPort,
        DevicePlaybackPort {
  final AudioEngine _audio;
  final void Function(bool)? onTransition;
  bool _transitionActive = false;

  void _transition(bool active) {
    if (onTransition == null || _transitionActive == active) return;
    _transitionActive = active;
    onTransition!(active);
  }

  final PlaybackPrefsStore _storage;

  /// Full-track loader for the protocol path (AP key + CDN decryption). When
  /// null (not wired up) online tracks report a
  /// [TrackPlaybackFailure.notSignedIn] error.
  final TrackAudioSource? audioLoader;
  final DownloadProvider? downloads;

  bool get _downloadsContext => _context.uri == DownloadProvider.collectionUri;
  bool get _playingDownload => _playingFromQueue
      ? downloads?.contains(_currentTrack?.id ?? '') == true
      : _downloadsContext;

  /// Storage for the last playback session; when null nothing is restored or
  /// saved (the default in tests).
  final PlaybackSessionStore? sessionStore;

  /// Network egress region gate checked before playback starts; when null
  /// (tests / not injected) no check is done.
  final PlaybackRegionGate? regionGate;

  /// The "default repeat mode" setting (applied by default when switching to
  /// a playlist or other list); null means no override. See
  /// [defaultRepeatMode].
  SpotifyRepeatMode? _defaultRepeatMode;
  final Random _random;

  /// Remote playback takeover (wired to Spotify Connect in main.dart): asked
  /// first when a track is picked. Returning true means playback was handed
  /// to a remote device and nothing is loaded locally; a null [start] means
  /// play the whole context from the beginning. When null or returning
  /// false, playback happens locally as usual.
  RemotePlayHandler? remotePlay;

  /// Tells Spotify Connect about a new order of the list playing here (wired
  /// in FlutifyApp). While this device plays as a Connect receiver the server
  /// decides what comes next, so changing only the local list would be undone
  /// by its next push. Returns false when the order has to stay as it is.
  RemoteReorderHandler? remoteReorder;

  /// Source of autoplay tracks (wired to Spotify song radio in main.dart):
  /// returns similar tracks and their context seeded by [seed], or null when
  /// there are no results. When null, autoplay is off.
  Future<({List<SpotifyTrack> tracks, PlaybackContext context})?> Function(
    SpotifyTrack seed,
  )?
  autoplaySource;

  /// When acting as a Connect player: the upcoming tracks in the server's
  /// state machine starting from the current track (inclusive). When the
  /// local queue runs out it is topped up from this instead of wrapping
  /// around locally: the local queue is just the server's sliding window plus
  /// played history, so wrapping would jump back to the start of the window,
  /// not the start of the playlist.
  @override
  List<SpotifyTrack> Function()? receiverWindow;

  /// When acting as a Connect player: the context of the server's player
  /// (with `context_description` or a resolved name). Used instead of "no
  /// context" when the server window does not match the local list and we do
  /// not know which list is playing.
  ///
  /// The argument is the URI of the track about to play: the cluster snapshot
  /// must be about exactly that track, otherwise (the snapshot is still on
  /// the previous track) it returns none, so the old context from before the
  /// switch is never taken as the new window's context.
  PlaybackContext Function(String trackUri)? receiverContext;

  /// Hook that syncs local shuffle / repeat changes with the server: they are
  /// applied in the UI only after the server confirms, which removes flicker
  /// entirely.
  @override
  Future<bool> Function({bool? shuffle, SpotifyRepeatMode? repeat})?
  syncOptionsBeforeApply;

  /// Seeking after a session restore, or before any audio is loaded: the
  /// next load of this track starts playing from here.
  Duration? _resumeAt;

  /// Session saving: multiple changes within one event loop turn are merged
  /// into a single write.
  bool _saveScheduled = false;

  /// Playback position when the session was last saved; while playing, the
  /// session is saved every time the position advances by
  /// [_positionSaveInterval].
  Duration _savedPosition = Duration.zero;
  static const Duration _positionSaveInterval = Duration(seconds: 15);

  /// Protocol load generation: when tracks change in quick succession, stale
  /// load results are discarded so audio from different tracks never mixes.
  int _loadGeneration = 0;
  int _playIntent = 0;

  final PlaybackRetryController _retry = PlaybackRetryController();
  ValueNotifier<PlaybackRetry?> get retryNotifier => _retry.notifier;

  void _cancelRetry() => _retry.cancel();

  Future<bool> _waitForRetry(Object error, int generation) =>
      _retry.waitForRetry(
        error,
        isCurrentGeneration: () => generation == _loadGeneration,
      );

  /// Id of the track whose audio has been handed to the player; when it
  /// differs from the current track, pressing play needs to (re)load.
  String? _loadedTrackId;
  LoadedAudio? _currentAudio;
  final AudioLeases _leases = AudioLeases();
  bool _currentDownloadReady = false;
  bool _prefetching = false;
  String? _prefetchedTrackId;

  /// Order for the next round of shuffle with repeat-all: shared by prefetch
  /// and the actual track change so we do not reshuffle when switching.
  List<int>? _nextCycleOrder;
  AudioPlaybackInfo _audioPlaybackInfo = const AudioPlaybackInfo();
  @override
  AudioPlaybackInfo get audioPlaybackInfo =>
      _loadedTrackId != null && _loadedTrackId == _currentTrack?.id
      ? _audioPlaybackInfo
      : const AudioPlaybackInfo();

  /// Number of consecutive "unplayable -> auto-skip" events; stop once it
  /// exceeds one pass over the context, to avoid an endless loop when the
  /// whole playlist is unplayable.
  int _consecutiveSkips = 0;

  /// How many unplayable tracks in a row trigger an automatic pause (when
  /// [pauseAfterFailures] is on).
  static const int failureLimit = 3;

  bool _pauseAfterFailures;
  bool _autoplay;
  bool _smartPrevious;

  /// With [smartPrevious] on, pressing "previous" after playing longer than
  /// this goes back to the start of the current track.
  static const Duration smartPreviousThreshold = Duration(milliseconds: 3500);

  /// The most recent playback failure (null after a new track starts playing
  /// successfully or [clearPlaybackError] is called).
  PlaybackError? _playbackError;
  int _errorSerial = 0;
  final StreamController<PlaybackError> _errorController =
      StreamController<PlaybackError>.broadcast();

  /// Track download / decryption progress (0 to 1); only meaningful while
  /// [isBuffering] during a full load.
  final ValueNotifier<double> loadProgressNotifier = ValueNotifier(0);

  /// High-frequency position notifier, separate from the ChangeNotifier.
  @override
  final ValueNotifier<Duration> positionNotifier = ValueNotifier(Duration.zero);

  SpotifyTrack? _currentTrack;
  PlaybackContext _context = PlaybackContext.none;

  /// The context's original track order.
  List<SpotifyTrack> _contextTracks = [];

  ({
    Object ticket,
    PlaybackContext context,
    List<SpotifyTrack> tracks,
    String? startUri,
  })?
  _receiverQueue;

  /// Connect only sends a short window, so keep the full context that the
  /// track-pick entry point already has. The ticket prevents a failed older
  /// request from clearing the queue of a later pick.
  Object prepareReceiverQueue(
    PlaybackContext context,
    List<SpotifyTrack> tracks,
    SpotifyTrack? start,
  ) {
    final ticket = Object();
    _receiverQueue = (
      ticket: ticket,
      context: context,
      tracks: List.of(tracks),
      startUri: start?.uri,
    );
    _markPendingPick();
    if (start != null && start.isPlayable && start.id.isNotEmpty) {
      PlaybackStartTrace.begin(start.id);
      // The server will push back exactly this track: load it meanwhile
      if (audioLoader case final WarmableAudioSource source) {
        source.warmUp(start.id);
      }
    }
    return ticket;
  }

  /// Called when sending the pick failed. The caller then plays the pick
  /// locally, which takes over the pending start, so it is not cleared here:
  /// a brief "not playing" in between would stop the Android foreground
  /// service, which cannot be restarted once the app is in the background.
  void cancelReceiverQueue(Object ticket) {
    if (identical(_receiverQueue?.ticket, ticket)) _receiverQueue = null;
  }

  /// How long a pick sent through this device's Connect receiver keeps the
  /// playback session active while waiting for the server to push it back.
  static const Duration receiverPickTimeout = Duration(seconds: 20);
  Timer? _pendingPickTimer;

  /// Marks the playback session as starting as soon as the user picks a
  /// track that goes through the Connect receiver.
  ///
  /// The new state only arrives after a server round trip. If playback was
  /// paused and the app is sent to the background meanwhile, Android does not
  /// allow the media service to enter the foreground any more, so the
  /// process may be frozen and the load never finishes. Entering the
  /// starting state right away, while the app is still visible, keeps the
  /// foreground service and its wake lock through the round trip.
  void _markPendingPick() {
    if (_currentTrack == null) return;
    // A second pick while the first is still waiting re-arms the timeout;
    // otherwise the first timer would be the only one left to end the
    // starting state.
    if (isPlaybackActive && _pendingPickTimer == null) return;
    _clearPendingPick();
    final generation = _loadGeneration;
    _isStartingPlayback = true;
    // An error left by the previous track would make the media session
    // report "not playing" and keep the foreground service from starting.
    _playbackError = null;
    _pendingPickTimer = Timer(receiverPickTimeout, () {
      _pendingPickTimer = null;
      // The server never answered: drop the starting state unless something
      // else has started or changed playback since. A local start clears
      // this timer itself (see [_startTrack]), so a newer pick sent to
      // another device must not keep the session starting here.
      if (_disposed ||
          generation != _loadGeneration ||
          _isLoadingTrack ||
          _isPlaying ||
          !_isStartingPlayback) {
        return;
      }
      _isStartingPlayback = false;
      notifyListeners();
    });
    notifyListeners();
  }

  void _clearPendingPick() {
    _pendingPickTimer?.cancel();
    _pendingPickTimer = null;
  }

  @override
  bool get hasPendingPick => _pendingPickTimer != null;

  /// Whether the app is hidden (Android: in the background).
  bool _inBackground = false;

  /// The current load started, or was still running, while the app was in
  /// the background. Its final failure may only land after the app came back
  /// (a frozen process finishes its timeouts on resume), and still counts as
  /// a background failure.
  bool _loadSeenInBackground = false;

  /// Track whose load failed on a network error while the app was in the
  /// background; it is loaded again when the app comes back.
  String? _retryOnResumeTrackId;
  Timer? _retryOnResumeTimer;

  /// How long after such a failure coming back still reloads the track. A
  /// track that failed long ago should not start by itself.
  static const Duration retryOnResumeWindow = Duration(minutes: 15);

  void _armRetryOnResume(String trackId) {
    // Only Android cuts off the network of a backgrounded app; on desktop a
    // minimised window counts as hidden too, and reopening it should not
    // start a track that failed there.
    if (defaultTargetPlatform != TargetPlatform.android) return;
    _clearRetryOnResume();
    _retryOnResumeTrackId = trackId;
    _retryOnResumeTimer = Timer(retryOnResumeWindow, _clearRetryOnResume);
  }

  void _clearRetryOnResume() {
    _retryOnResumeTimer?.cancel();
    _retryOnResumeTimer = null;
    _retryOnResumeTrackId = null;
  }

  @visibleForTesting
  bool get willRetryOnResume => _retryOnResumeTrackId != null;

  /// Actual playback order (indices into [_contextTracks]); the shuffled
  /// order when shuffle is on.
  List<int> _order = [];

  /// Position of the current context track within [_order].
  int _orderPos = 0;

  final List<QueueEntry> _userQueue = [];
  int _nextQueueUid = 0;

  bool _isPlaying = false;
  bool _isBuffering = false;

  // Internal pauses while replacing a source are not user pauses. Keep the
  // playback session active until the new source reports playing or is cancelled.
  bool _isStartingPlayback = false;

  /// A track is being loaded through the protocol path (download +
  /// decryption); the player has no new source yet.
  bool _isLoadingTrack = false;
  Duration _duration = Duration.zero;
  bool _shuffle = false;
  SpotifyRepeatMode _repeatMode = SpotifyRepeatMode.off;
  late final PlaybackVolumeController _volumeCtrl;
  ProcessingState? _lastProcessingState;

  /// Checks the end of a song on HarmonyOS, whose system player also says
  /// "completed" when it merely ran out of data. Null elsewhere: the other
  /// engines are taken at their word.
  final EarlyEndGuard? _earlyEnd = FlutifyPlatform.isOhos
      ? EarlyEndGuard()
      : null;
  AppLifecycleListener? _lifecycle;
  Timer? _positionWatchdog;
  DateTime _lastPositionEventAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _disposed = false;

  StreamSubscription<Duration>? _posSub;
  StreamSubscription<Duration?>? _durSub;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<EmePlaybackException>? _emeErrSub;

  PlaybackProvider(
    AudioEngine audio,
    this._storage, {
    Random? random,
    this.audioLoader,
    this.downloads,
    this.onTransition,
    this.sessionStore,
    this.regionGate,
    SpotifyRepeatMode? defaultRepeatMode,
  }) : _audio = audio,
       _random = random ?? Random(),
       _pauseAfterFailures = _storage.pauseAfterFailures,
       _autoplay = _storage.autoplay,
       _smartPrevious = _storage.smartPrevious {
    _volumeCtrl = PlaybackVolumeController(_audio, _storage);
    _initAudioListeners();
    _volumeCtrl.apply();
    _defaultRepeatMode = defaultRepeatMode;
    if (defaultRepeatMode != null) _repeatMode = defaultRepeatMode;
    regionGate?.onNetworkChanged = _onRegionNetworkChanged;
    // With a previous session, restore to "paused at the last position";
    // otherwise there is no current track and the player bar stays hidden
    // until the user plays a song.
    _restoreSession();
    downloads?.addListener(_syncDownloadedQueue);
  }

  // ---------------------------------------------------------------------------
  // Getters
  // ---------------------------------------------------------------------------
  @override
  SpotifyTrack? get currentTrack => _currentTrack;

  /// The most recent playback failure; the UI reads it to inform the user
  /// and can call [clearPlaybackError] to clear it. Dialogs / SnackBars should
  /// listen to [playbackErrors] instead (one event per failure).
  @override
  PlaybackError? get playbackError => _playbackError;

  /// Stream of playback failure events (broadcast): unplayable tracks, not
  /// signed in, network errors, etc. each emit once here.
  Stream<PlaybackError> get playbackErrors => _errorController.stream;
  @override
  PlaybackContext get playbackContext => _context;

  /// Source shown in the player screen's top bar: [PlaybackContext.queue]
  /// when the current track came from "Add to queue", reverting to
  /// [playbackContext] automatically once the queue is done and playback is
  /// back in the context.
  ///
  /// When the current track is not at the context's current position (e.g.
  /// it came from the queue in a restored session), we no longer claim
  /// "playing playlist X" and instead honestly show the track itself.
  @override
  PlaybackContext get displayContext {
    if (_playingFromQueue) return PlaybackContext.queue;
    if (_receiverAutoplay) return PlaybackContext.autoplay(uri: _context.uri);
    final current = _currentTrack;
    if (current == null || _context.isNone || _isAtContextPosition(current)) {
      return _context;
    }
    return PlaybackContext.track(current.name, uri: current.uri);
  }

  bool _isAtContextPosition(SpotifyTrack track) {
    if (_order.isEmpty || _orderPos >= _order.length) return false;
    final atPos = _contextTracks[_order[_orderPos]];
    return identical(atPos, track) ||
        (track.uri.isNotEmpty && atPos.uri == track.uri) ||
        (track.id.isNotEmpty && atPos.id == track.id);
  }

  /// The current track was taken from the user queue.
  bool _playingFromQueue = false;

  /// When acting as a Connect player: the server cluster marks the current
  /// track as injected by autoplay (`autoplay` / recommendation stream). The
  /// local list is just the server window and cannot recognise autoplay;
  /// this only affects the top bar and does not change [_context] (handoff
  /// still uses the original context).
  bool _receiverAutoplay = false;

  /// When acting as a Connect player, records the server's context
  /// (playlist / album / artist / liked songs).
  ///
  /// The local queue is just the server window and has no idea which playlist
  /// is playing. Without recording it, after the session is saved, handing
  /// back to Connect on the next launch could only send these dozen or so
  /// tracks as an ad-hoc list, and playback would loop over them from then
  /// on. When the name of the same context arrives late (the server's
  /// `context_description` / resolved by URI), only the name is filled in.
  ///
  /// [fromQueue] is the source of the current track in the cluster
  /// (`track.provider == queue`). Locally we play in the server window's
  /// order and cannot tell queue insertions from autoplay, so the top bar's
  /// "playing from queue / recommended for you" follows the cluster. Callers
  /// must ensure the cluster snapshot is about exactly the track this device
  /// is currently playing.
  void adoptReceiverContext(PlaybackContext context, {bool fromQueue = false}) {
    final uri = context.uri;
    final receivable = _isReceiverContext(uri);
    // The context was just switched from a track-pick entry point: the
    // server's cluster push may still carry the URI from before the switch,
    // so do not adopt it until it confirms the new context.
    final left = _leftContextUri;
    if (left != null && receivable) {
      if (uri == left) return;
      _leftContextUri = null;
    }
    final autoplay = context.kind == PlaybackContextKind.autoplay;
    var changed = false;
    if (fromQueue != _playingFromQueue || autoplay != _receiverAutoplay) {
      _playingFromQueue = fromQueue;
      _receiverAutoplay = autoplay;
      changed = true;
    }
    if (receivable && uri == _context.uri) {
      // Song radio is named after the seed track; do not let the server's
      // playlist name overwrite it.
      final keepName =
          _context.kind == PlaybackContextKind.radio &&
          _context.name.isNotEmpty;
      if (context.name.isNotEmpty &&
          context.name != _context.name &&
          !keepName) {
        _context = _context.withName(context.name);
        changed = true;
      }
    } else if (receivable) {
      debugPrint('[playback] 记下 Connect 上下文 $uri');
      // If there was no local URI, the name still belongs to this list;
      // autoplay is display-only, and what gets saved is the context it
      // belongs to.
      _context = PlaybackContext(
        kind: context.isNone || autoplay
            ? PlaybackContext.kindOfUri(uri)
            : context.kind,
        name: context.name.isNotEmpty
            ? context.name
            : (_context.uri.isEmpty ? _context.name : ''),
        uri: uri,
      );
      changed = true;
    }
    if (!changed) return;
    _scheduleSave();
    notifyListeners();
  }

  /// This device is no longer the Connect player (the remote moved playback
  /// away / cleared state): drop state that only mattered while receiving,
  /// so switching back to the original context later is not mistaken for a
  /// late stale push.
  @override
  void endReceiverSession() {
    _leftContextUri = null;
    if (!_receiverAutoplay) return;
    _receiverAutoplay = false;
    notifyListeners();
  }

  /// The URI we left when a track-pick entry point ([prepareReceiverQueue])
  /// switched contexts; cleared once a cluster push confirms the new context.
  String? _leftContextUri;

  /// A context a remote device can expand directly, i.e. one that can be sent
  /// by URI when handing back to Connect.
  static bool _isReceiverContext(String uri) {
    const prefixes = ['spotify:playlist:', 'spotify:album:', 'spotify:artist:'];
    return prefixes.any(uri.startsWith) || uri.endsWith(':collection');
  }

  @override
  bool get isPlaying => _isPlaying;

  /// Playback intent for system media controls, including automatic transitions
  /// and pending starts. Unlike [isPlaying], this survives internal source pauses
  /// so Android does not drop its foreground service / wake lock between tracks.
  @override
  bool get isPlaybackActive => _isPlaying || _isStartingPlayback;

  /// Buffering: the player itself is buffering, or a whole track is being
  /// downloaded / decrypted.
  @override
  bool get isBuffering => _isBuffering || _isLoadingTrack;
  @override
  bool get isLoadingTrack => _isLoadingTrack;
  @override
  Duration get position => positionNotifier.value;
  @override
  Duration get duration => _duration;
  @override
  bool get shuffle => _shuffle;
  @override
  SpotifyRepeatMode get repeatMode => _repeatMode;

  /// The "default repeat mode" setting; null means no override, and the
  /// repeat mode is whatever the user picks at the time (or the last
  /// session's).
  SpotifyRepeatMode? get defaultRepeatMode => _defaultRepeatMode;

  /// The repeat mode this track pick should use (the default repeat mode when
  /// switching playlists / playing a context from the start).
  ///
  /// It must be sent with the request when going through Connect to the local
  /// player: the replace_state the server pushes back carries playback
  /// options and overrides local state, so without it the default repeat
  /// mode would be wiped out by the server's previous state.
  SpotifyRepeatMode get repeatModeForNextPlay =>
      _repeatModeForNextPlay ?? _repeatMode;
  SpotifyRepeatMode? _repeatModeForNextPlay;

  /// Synced in when the "default repeat mode" is changed on the settings
  /// page.
  ///
  /// It also becomes the current repeat mode: otherwise a choice made in
  /// settings would only take effect on the next launch, and what the user
  /// sees in settings would not match what the player actually uses.
  void updateDefaultRepeatMode(SpotifyRepeatMode? mode) {
    if (mode == _defaultRepeatMode) return;
    _defaultRepeatMode = mode;
    if (mode == null) return;
    setRepeatMode(mode);
  }

  void _applyDefaultRepeatMode() {
    final mode = _defaultRepeatMode;
    if (mode != null) {
      setRepeatMode(mode);
    }
  }

  bool _isSwitchingContext(PlaybackContext? next) {
    final target = next ?? PlaybackContext.none;
    if (_currentTrack == null) return true;
    if (target.uri.isEmpty || _context.uri.isEmpty) return true;
    return target.uri != _context.uri;
  }

  @override
  double get volume => _volumeCtrl.volume;

  /// Auto-pause after [failureLimit] unplayable tracks in a row instead of
  /// continuing to skip (settings page "Playback" group, persisted).
  bool get pauseAfterFailures => _pauseAfterFailures;

  void setPauseAfterFailures(bool value) {
    if (value == _pauseAfterFailures) return;
    _pauseAfterFailures = value;
    _storage.setPauseAfterFailures(value);
    notifyListeners();
  }

  /// Autoplay similar songs after the list finishes (without repeat)
  /// (settings page "Playback" group, persisted).
  bool get autoplay => _autoplay;

  void setAutoplay(bool value) {
    if (value == _autoplay) return;
    _autoplay = value;
    _storage.setAutoplay(value);
    notifyListeners();
  }

  /// Smart previous: if less than [smartPreviousThreshold] has played, go to
  /// the previous track; otherwise restart the current one (settings page
  /// "Customization" group, persisted, off by default).
  bool get smartPrevious => _smartPrevious;

  void setSmartPrevious(bool value) {
    if (value == _smartPrevious) return;
    _smartPrevious = value;
    _storage.setSmartPrevious(value);
    notifyListeners();
  }

  /// The queue the user added manually (read-only).
  List<QueueEntry> get userQueue => List.unmodifiable(_userQueue);

  /// The system media card uses the same rules as the actual nextTrack,
  /// including wrapping at the end of the list.
  @override
  bool get canSkipNext =>
      _userQueue.isNotEmpty ||
      _orderPos + 1 < _order.length ||
      (_repeatMode != SpotifyRepeatMode.off && _order.isNotEmpty);

  /// Whether playback goes on after the current track ends naturally: besides
  /// [canSkipNext], the Connect window can extend the queue and autoplay can
  /// fetch similar songs. Keeps the session "starting" while those load, so
  /// the media controls do not drop to stopped in between.
  bool get _continuesAfterEnd =>
      canSkipNext ||
      (!_downloadsContext &&
          ((receiverWindow?.call().length ?? 0) > 1 ||
              (_autoplay && autoplaySource != null && _currentTrack != null)));

  /// Upcoming tracks in the context (in actual playback order); the uid is
  /// the track's index in the context.
  List<QueueEntry> get upNext {
    if (_order.isEmpty || _orderPos + 1 >= _order.length) return const [];
    return [
      for (final i in _order.sublist(_orderPos + 1))
        QueueEntry(i, _contextTracks[i]),
    ];
  }

  /// Up to [limit] upcoming tracks (user queue first, then context order),
  /// for the home-screen widget's "Up next" list.
  ///
  /// Same order as [userQueue] + [upNext], but only takes the first few and
  /// never allocates a list for the whole playlist (playback notifications
  /// are frequent).
  @override
  List<SpotifyTrack> upcomingTracks(int limit) {
    final result = <SpotifyTrack>[
      for (final e in _userQueue.take(limit)) e.track,
    ];
    for (
      var pos = _orderPos + 1;
      result.length < limit && pos < _order.length;
      pos++
    ) {
      result.add(_contextTracks[_order[pos]]);
    }
    return result;
  }

  /// Plays item [index] of [upcomingTracks]; if that position is no longer
  /// [trackId] (the queue changed), does nothing and returns false.
  @override
  Future<bool> playUpcoming(int index, String trackId) async {
    if (index < 0) return false;
    if (index < _userQueue.length) {
      if (_userQueue[index].track.id != trackId) return false;
      await playFromUserQueue(index);
      return true;
    }
    final upNextIndex = index - _userQueue.length;
    final pos = _orderPos + 1 + upNextIndex;
    if (pos >= _order.length || _contextTracks[_order[pos]].id != trackId) {
      return false;
    }
    await playFromUpNext(upNextIndex);
    return true;
  }

  /// Pause after the current track ends instead of moving on (the sleep
  /// timer's "end of track"); resets itself after taking effect once.
  bool get stopAfterCurrent => _stopAfterCurrent;
  bool _stopAfterCurrent = false;

  set stopAfterCurrent(bool value) {
    if (value == _stopAfterCurrent) return;
    _stopAfterCurrent = value;
    _prefetchNext();
    notifyListeners();
  }

  /// Pauses and cancels any unfinished load, so this device does not start
  /// playing again after playback moved to another device.
  @override
  Future<void> pause() async {
    _transition(false);
    ++_playIntent;
    ++_loadGeneration;
    _cancelRetry();
    _clearPendingPick();
    _loadSeenInBackground = false;
    _clearRetryOnResume();
    _isStartingPlayback = false;
    if (_isPlaying) _scheduleSave();
    _isPlaying = false;
    _isBuffering = false;
    if (_isLoadingTrack) {
      _loadedTrackId = null;
      _resumeAt = position;
      _isLoadingTrack = false;
    }
    // Dispatch before notifying: a listener may issue a newer resume command.
    final pausing = Future<void>.sync(_audio.pause);
    notifyListeners();
    await pausing;
  }

  /// Stops playback and releases the active audio source while keeping the
  /// current track, queue and saved position so playback can resume later.
  @override
  Future<void> stop() async {
    _transition(false);
    ++_playIntent;
    ++_loadGeneration;
    _cancelRetry();
    _clearPendingPick();
    _loadSeenInBackground = false;
    _clearRetryOnResume();
    _isStartingPlayback = false;
    _isLoadingTrack = false;
    if (_isPlaying) _scheduleSave();
    _isPlaying = false;
    _isBuffering = false;
    _loadedTrackId = null;
    _resumeAt = position > Duration.zero ? position : null;
    _releaseCurrentAudio();
    _syncPositionWatchdog();
    // Dispatch before notifying: a listener may issue a newer play command.
    final stopping = Future<void>.sync(_audio.stop);
    notifyListeners();
    await stopping;
  }

  bool isCurrent(String trackId) => _currentTrack?.id == trackId;

  /// Whether the given context is currently playing (for the play/pause
  /// state of the big play button on detail pages).
  bool isPlayingContext(String contextUri) =>
      _isPlaying && contextUri.isNotEmpty && _context.uri == contextUri;

  /// Whether the current track comes from [contextUri], playing or paused.
  /// The server names Liked Songs after the user, so any collection URI
  /// stands for the same list. Songs autoplay added after the list ended do
  /// not count.
  bool isFromContext(String contextUri) {
    if (_currentTrack == null || contextUri.isEmpty || _receiverAutoplay) {
      return false;
    }
    if (_context.uri == contextUri) return true;
    return _context.kind == PlaybackContextKind.collection &&
        PlaybackContext.kindOfUri(contextUri) == PlaybackContextKind.collection;
  }

  // ---------------------------------------------------------------------------
  // Audio engine listeners
  // ---------------------------------------------------------------------------
  void _initAudioListeners() {
    try {
      _lifecycle = AppLifecycleListener(
        onResume: _onAppResumed,
        onStateChange: _onAppLifecycleChanged,
      );
      // The listener only reports changes: a provider created while the app
      // is already in the background (started by a media button or a
      // Connect pick) must know that from the start.
      _inBackground = _isBackgroundState(
        WidgetsBinding.instance.lifecycleState,
      );
    } catch (_) {
      // Pure Dart unit tests without an initialized WidgetsBinding skip the
      // lifecycle listener.
    }

    _posSub = _audio.positionStream.listen((pos) {
      // While a new track is loading or a restored session has not loaded
      // yet, ignore leftover or reset-to-zero events from the backend, so the
      // progress bar and lyrics do not briefly jump to the previous track's
      // position right after switching.
      if (_isLoadingTrack || (_loadedTrackId == null && _resumeAt != null)) {
        return;
      }
      // AVPlayer jumps to the end of the song when it reports "completed",
      // however far it really got.
      if (_earlyEnd != null &&
          _lastProcessingState == ProcessingState.completed) {
        return;
      }
      _lastPositionEventAt = DateTime.now();
      if (pos > Duration.zero && _loadedTrackId == _currentTrack?.id) {
        _transition(false);
        final id = _loadedTrackId;
        if (id != null) PlaybackStartTrace.end(id, '进度开始走');
      }
      _applyPosition(pos);
    });

    _durSub = _audio.durationStream.listen((dur) {
      if (dur != null && dur != Duration.zero && dur != _duration) {
        _duration = dur;
        notifyListeners();
      }
    });

    _stateSub = _audio.playerStateStream.listen((state) {
      final generation = _loadGeneration;
      final ps = state.processingState;
      final playing = state.playing && ps != ProcessingState.completed;
      final buffering =
          ps == ProcessingState.loading || ps == ProcessingState.buffering;
      final ended =
          ps == ProcessingState.completed &&
          _lastProcessingState != ProcessingState.completed;
      // Not idle by our doing: `stop` and a new load clear _loadedTrackId.
      final dropped =
          _earlyEnd != null &&
          ps == ProcessingState.idle &&
          state.playing &&
          _lastProcessingState != null &&
          _lastProcessingState != ProcessingState.idle &&
          !_isLoadingTrack &&
          _loadedTrackId != null &&
          _loadedTrackId == _currentTrack?.id;
      _lastProcessingState = ps;
      _earlyEnd?.setPlaying(playing && ps != ProcessingState.idle);
      final endedEarly = dropped || (ended && _endedTooEarly());

      // Set continuation intent BEFORE notifying media controls of completion.
      // Loading the next source (and repeat-one's seek) can take arbitrarily long.
      final wasStarting = _isStartingPlayback;
      if (ended) {
        _isStartingPlayback =
            endedEarly ||
            (!_stopAfterCurrent &&
                (_repeatMode == SpotifyRepeatMode.track || _continuesAfterEnd));
      } else if (playing &&
          _loadedTrackId != null &&
          _loadedTrackId == _currentTrack?.id) {
        _isStartingPlayback = false;
        _loadSeenInBackground = false;
      }

      if (_isPlaying != playing ||
          _isBuffering != buffering ||
          wasStarting != _isStartingPlayback) {
        // Remember the position when pausing, so playback can resume from
        // here even after the app is closed.
        if (_isPlaying && !playing) _scheduleSave();
        _isPlaying = playing;
        _isBuffering = buffering;
        _syncPositionWatchdog();
        notifyListeners();
      }

      // Handle only the moment it "enters completed", so duplicate events do
      // not skip several tracks.
      if (generation != _loadGeneration) return;
      if (endedEarly) {
        unawaited(_recoverEarlyEnd(dropped ? '停止' : '播完'));
      } else if (ended) {
        _handleTrackEnded();
      }
    });

    // EME runtime errors (license / fatal HLS errors etc. that surface only
    // after a successful load): turn them into a visible playback error
    // instead of silently sitting at 0:00.
    _emeErrSub = _audio.emeErrors.listen(_onEmeError);
  }

  void _applyPosition(Duration pos) {
    final maxMs = _duration.inMilliseconds;
    final clamped = maxMs > 0 && pos.inMilliseconds > maxMs
        ? _duration
        : (pos < Duration.zero ? Duration.zero : pos);
    positionNotifier.value = clamped;
    if (_volumeCtrl.fadeSeconds > 0) _volumeCtrl.updateFade(clamped, _duration);
    if ((clamped - _savedPosition).abs() >= _positionSaveInterval) {
      _scheduleSave();
    }
  }

  void _onAppLifecycleChanged(AppLifecycleState state) {
    _inBackground = _isBackgroundState(state);
    if (_inBackground && (_isLoadingTrack || _isStartingPlayback)) {
      _loadSeenInBackground = true;
    }
  }

  static bool _isBackgroundState(AppLifecycleState? state) =>
      state == AppLifecycleState.hidden ||
      state == AppLifecycleState.paused ||
      state == AppLifecycleState.detached;

  void _onAppResumed() {
    _syncPositionFromEngine();
    _syncPositionWatchdog();
    _retryAfterBackgroundFailure();
  }

  /// A track that failed to load on a network error while in the background
  /// (for example because the network was cut off for the backgrounded app)
  /// is loaded again on return, instead of waiting for the user to press
  /// play.
  void _retryAfterBackgroundFailure() {
    final trackId = _retryOnResumeTrackId;
    _clearRetryOnResume();
    final track = _currentTrack;
    if (_disposed ||
        trackId == null ||
        track == null ||
        track.id != trackId ||
        _loadedTrackId == track.id ||
        _isLoadingTrack ||
        isPlaybackActive ||
        _playbackError?.track.id != track.id) {
      return;
    }
    _retry.resetForNewAttempt();
    _playbackError = null;
    // This reload runs in the foreground: if it fails too, it waits for the
    // user instead of retrying again.
    _loadSeenInBackground = false;
    unawaited(_playAudio(track));
  }

  void _syncPositionFromEngine() {
    if (_disposed ||
        _loadedTrackId == null ||
        _currentTrack == null ||
        !_audio.hasSource) {
      return;
    }
    if (_audio case final PositionSyncable syncable) {
      unawaited(syncable.syncPosition());
    }
    final pos = _audio.position;
    // If the backend has not produced a position yet (still 0), do not
    // overwrite an existing non-zero position.
    if (pos > Duration.zero && pos != positionNotifier.value) {
      _applyPosition(pos);
    }
  }

  void _syncPositionWatchdog() {
    if (_disposed ||
        !_isPlaying ||
        _isBuffering ||
        _loadedTrackId == null ||
        !_audio.hasSource) {
      _positionWatchdog?.cancel();
      _positionWatchdog = null;
      return;
    }
    _positionWatchdog ??= Timer.periodic(const Duration(seconds: 1), (_) {
      if (_disposed ||
          !_isPlaying ||
          _isBuffering ||
          _loadedTrackId == null ||
          !_audio.hasSource) {
        _positionWatchdog?.cancel();
        _positionWatchdog = null;
        return;
      }
      if (DateTime.now().difference(_lastPositionEventAt) >=
          const Duration(milliseconds: 900)) {
        _syncPositionFromEngine();
      }
    });
  }

  void _handleTrackEnded() {
    debugPrint(
      '[playback] 本首播完（repeat=${_repeatMode.name}, '
      'position=${positionNotifier.value.inMilliseconds}ms）',
    );
    if (_stopAfterCurrent) {
      // Sleep timer "end of track": stop at the start of this track and do
      // not move on (even with repeat-one).
      _stopAfterCurrent = false;
      unawaited(pause());
      seekTo(Duration.zero);
      notifyListeners();
      return;
    }
    if (_repeatMode == SpotifyRepeatMode.track) {
      unawaited(_repeatCurrentTrack());
    } else {
      nextTrack();
    }
  }

  bool _endedTooEarly() {
    final guard = _earlyEnd;
    final track = _currentTrack;
    if (guard == null || track == null) return false;
    // The new song isn't playing yet, so this can't be its end.
    if (_isLoadingTrack) return true;
    if (_loadedTrackId != track.id) return false;
    return guard.endedTooEarly(
      track.durationMs > 0
          ? Duration(milliseconds: track.durationMs)
          : _duration,
    );
  }

  /// The player stopped in the middle of a song: picks it up where it was
  /// instead of moving on or starting over. [event] is what the player
  /// reported, for the log.
  Future<void> _recoverEarlyEnd(String event) async {
    final guard = _earlyEnd;
    final track = _currentTrack;
    if (guard == null || track == null) return;
    if (_isLoadingTrack) {
      debugPrint('[playback] 装载途中播放器报「$event」，忽略');
      return;
    }
    final furthest = guard.furthest;
    final next = guard.recover(positionNotifier.value);
    debugPrint(
      '[playback] 播放器提前报「$event」：最多放到 ${furthest.inMilliseconds}ms，'
      '全长 ${track.durationMs}ms，处理=${next.action.name}，'
      '从 ${next.position.inMilliseconds}ms 继续',
    );
    switch (next.action) {
      case EarlyEndAction.seek:
        final generation = ++_loadGeneration;
        positionNotifier.value = next.position;
        try {
          await _audio.seek(next.position).timeout(const Duration(seconds: 5));
          if (generation != _loadGeneration) return;
          _resumeAudio(track, generation);
        } on TimeoutException {
          // A source that is really gone may never answer: try the next step.
          if (generation != _loadGeneration) return;
          await _recoverEarlyEnd('定位无响应');
        } catch (error) {
          if (generation != _loadGeneration) return;
          await _handleLoadFailure(track, _asPlaybackFailure(error));
        }
      case EarlyEndAction.reload:
        positionNotifier.value = next.position;
        _resumeAt = next.position;
        await _playAudio(track);
      case EarlyEndAction.giveUp:
        ++_loadGeneration;
        _loadedTrackId = null;
        _resumeAt = next.position;
        // Loading worked each time and cleared the count of skipped songs, so
        // put it back: the limits on skipping have to hold here too.
        _consecutiveSkips = guard.givenUp - 1;
        await _handleLoadFailure(
          track,
          const TrackPlaybackException(
            TrackPlaybackFailure.unavailable,
            '播放器反复在中途停下，已跳过',
          ),
        );
    }
  }

  Future<void> _repeatCurrentTrack() async {
    final track = _currentTrack;
    if (track == null) return;
    final generation = ++_loadGeneration;
    try {
      await seekTo(Duration.zero);
      if (generation != _loadGeneration) return;
      _resumeAudio(track, generation);
    } catch (error) {
      if (generation != _loadGeneration) return;
      await _handleLoadFailure(track, _asPlaybackFailure(error));
    }
  }

  void _resumeAudio(SpotifyTrack track, int generation) {
    // just_audio can already be playing after repeat-one's seek. Its no-op
    // play() then emits no new state, so do not re-arm the pending-start flag.
    _isStartingPlayback = !_isPlaying;
    notifyListeners();
    if (generation != _loadGeneration) return;
    // play() only completes on pause / end; errors during asynchronous
    // start-up still have to enter a retryable error state.
    unawaited(
      _audio.play().catchError((Object error) async {
        if (generation != _loadGeneration || _currentTrack?.id != track.id) {
          return;
        }
        _loadedTrackId = null;
        _resumeAt = position;
        if (isConnectionFailure(error)) {
          await _playAudio(track, connectionError: error);
          return;
        }
        await _handleLoadFailure(
          track,
          TrackPlaybackException(
            TrackPlaybackFailure.network,
            '播放失败，请稍后重试',
            error,
          ),
        );
      }),
    );
  }

  // ---------------------------------------------------------------------------
  // Order helpers
  // ---------------------------------------------------------------------------

  /// Rebuilds the playback order with [currentIndex] as the current track.
  /// Shuffle: the current track goes first and the rest are shuffled;
  /// sequential: natural order.
  void _rebuildOrder(int currentIndex) {
    _nextCycleOrder = null;
    final n = _contextTracks.length;
    if (n == 0) {
      _order = [];
      _orderPos = 0;
      return;
    }
    if (_shuffle) {
      final rest = [
        for (var i = 0; i < n; i++)
          if (i != currentIndex) i,
      ]..shuffle(_random);
      _order = [currentIndex, ...rest];
      _orderPos = 0;
    } else {
      _order = List.generate(n, (i) => i);
      _orderPos = currentIndex;
    }
  }

  Future<void> _startTrack(
    SpotifyTrack track, {
    bool isRetry = false,
    Duration? startAt,
    bool deferLoad = false,
    bool? fromQueue,
  }) async {
    final intent = ++_playIntent;
    _clearPendingPick();
    _clearRetryOnResume();
    if (!isRetry) _loadSeenInBackground = false;
    _earlyEnd?.startSong(picked: !isRetry);
    // isRetry is used both for replaying the same track and for auto-skipping
    // to the next one when unplayable: only a replay of the same track (no
    // fromQueue given) keeps the original source; auto-skipping to another
    // track updates the source from the new track.
    _playingFromQueue = fromQueue ?? (isRetry && _playingFromQueue);
    _receiverAutoplay = fromQueue == null && isRetry && _receiverAutoplay;
    _isStartingPlayback = !deferLoad;
    if (deferLoad) _isPlaying = false;
    _retry.onStartTrack(isRetry: isRetry);
    _releaseCurrentAudio();
    _nextCycleOrder = null;
    _loadedTrackId = null;
    _syncPositionWatchdog();
    _currentTrack = track;
    _duration = Duration(milliseconds: track.durationMs);
    positionNotifier.value = startAt ?? Duration.zero;
    _resumeAt = startAt;
    _scheduleSave();
    if (!isRetry) {
      _consecutiveSkips = 0;
      // The user started a new track: old errors are void. Keep them when
      // auto-skipping so the UI can tell which track was skipped and why.
      _playbackError = null;
    }
    notifyListeners();
    if (intent != _playIntent) return;
    if (deferLoad) {
      _transition(false);
      // Only switch to this track, paused at startAt; it loads when play is
      // pressed (_loadedTrackId mismatch -> reload).
      ++_loadGeneration;
      _cancelRetry();
      _loadedTrackId = null;
      _setLoading(false);
      await _audio.pause();
      return;
    }
    await _playAudio(track);
  }

  /// Loads and plays a full track through the protocol path (metadata -> AP
  /// audio key -> CDN decryption).
  ///
  /// Cached tracks play the local file directly; uncached tracks start
  /// streaming as soon as the file header arrives, without waiting for the
  /// whole download. With [_resumeAt] (restored session / seeked before
  /// loading), playback starts from that position.
  ///
  /// Failure rules:
  /// - [TrackPlaybackFailure.unavailable] (no rights / DRM / region
  ///   restriction / corrupt file): record the error and auto-skip to the
  ///   next track.
  /// - [TrackPlaybackFailure.notSignedIn] / [TrackPlaybackFailure.network]:
  ///   record the error and stay on the current track; pressing play again
  ///   retries, without skipping (skipping would not help).
  Future<void> _playAudio(SpotifyTrack track, {Object? connectionError}) async {
    final generation = ++_loadGeneration;
    if (_inBackground) _loadSeenInBackground = true;
    _cancelRetry();
    _clearPendingPick();
    _clearRetryOnResume();
    _loadedTrackId = null;
    _releaseCurrentAudio();
    _currentDownloadReady = false;
    _prefetchedTrackId = null;
    _isStartingPlayback = true;
    loadProgressNotifier.value = 0;
    _setLoading(true);
    if (generation != _loadGeneration) return;
    PlaybackStartTrace.begin(track.id);
    _transition(true);
    // Stop the previous track while the new one loads, to avoid "picked a
    // new song but the old one keeps playing".
    try {
      await _audio.pause();
    } catch (error) {
      if (generation == _loadGeneration) {
        await _handleLoadFailure(track, _asPlaybackFailure(error));
      }
      return;
    }
    if (generation != _loadGeneration) return;

    if (connectionError != null) {
      final retry = await _waitForRetry(connectionError, generation);
      if (generation != _loadGeneration) return;
      if (!retry) {
        await _handleLoadFailure(track, _asPlaybackFailure(connectionError));
        return;
      }
    }
    if (!_playingDownload && regionGate != null) {
      final blocked = await _blockOnRegion(track, generation: generation);
      if (blocked || generation != _loadGeneration) return;
      PlaybackStartTrace.mark(track.id, '出口检测');
    }
    while (generation == _loadGeneration) {
      // A source that was opened but not yet handed to the player: release it
      // when switching tracks or failing midway, otherwise the download keeps
      // running to the end in the background.
      LoadedAudio? opened;
      try {
        final loader = audioLoader;
        final local = _playingDownload ? downloads : null;
        if (loader == null && local == null) {
          throw const TrackPlaybackException(
            TrackPlaybackFailure.notSignedIn,
            '请先登录 Spotify 账号再播放',
          );
        }
        if (local == null && !track.isPlayable) {
          throw const TrackPlaybackException(
            TrackPlaybackFailure.unavailable,
            '这首歌在你所在的地区暂不可播放',
          );
        }
        // Episodes must pass the full URI (the loader uses the mercury episode
        // path for the spotify:episode: prefix); tracks pass the id first
        // (keeps the cache key consistent with past behavior).
        final key = track.uri.startsWith('spotify:episode:')
            ? track.uri
            : (track.id.isNotEmpty ? track.id : track.uri);
        final audio = local != null
            ? local.open(track.id)
            : await _leases.open(
                key,
                () => loader!.open(
                  key,
                  progress: (p) {
                    if (generation == _loadGeneration) {
                      loadProgressNotifier.value = p;
                    }
                  },
                ),
              );
        opened = audio;
        if (generation != _loadGeneration) return; // Track changed; discard.
        final resumeAt = _resumeAt;
        // Normalization gain for the new file; with fade-in on, start from
        // silence and let the position stream ramp it up.
        _volumeCtrl.setNormalization(audio.normalization);
        _volumeCtrl.updateFade(resumeAt ?? Duration.zero, _duration);
        _volumeCtrl.apply();
        final eme = audio.emeContent;
        final stream = audio.stream;
        if (eme != null) {
          // DRM tracks: use the EME engine (WebView2 Widevine decryption).
          await _audio.playEme(eme, initialPosition: resumeAt, autoplay: false);
        } else if (stream != null) {
          await _audio.playStream(
            stream,
            initialPosition: resumeAt,
            autoplay: false,
          );
          _watchStream(stream, track, generation);
        } else {
          await _audio.playFile(
            audio.path,
            initialPosition: resumeAt,
            autoplay: false,
          );
        }
        if (generation != _loadGeneration) return;
        if (_resumeAt == resumeAt) _resumeAt = null;
        // A new seek may arrive while the source loads; apply the latest
        // position before sound starts.
        var startPosition = resumeAt;
        while (_resumeAt != null) {
          startPosition = _resumeAt;
          _resumeAt = null;
          await _audio.seek(startPosition!);
          if (generation != _loadGeneration) return;
        }
        PlaybackStartTrace.mark(track.id, '播放器装载');
        _loadedTrackId = track.id;
        _earlyEnd?.playFrom(startPosition ?? Duration.zero);
        _lastPositionEventAt = DateTime.now();
        _audioPlaybackInfo = audio.playbackInfo;
        _resumeAudio(track, generation);
        if (generation != _loadGeneration) return;
        if (startPosition != null) positionNotifier.value = startPosition;
        _consecutiveSkips = 0;
        // This attempt succeeded: give the retry budget back so the user
        // still has full retries on the next track.
        _retry.resetAll();
        // Prefetch only after the whole track has downloaded; pausing must
        // not drop the download-complete signal, while switching tracks
        // discards the old result. Register before the ready notification so
        // that the new state from a listener switching tracks synchronously
        // is not overwritten by the old track.
        _currentAudio = audio;
        final downloadComplete = audio.downloadComplete ?? stream?.done;
        _currentDownloadReady = downloadComplete == null;
        unawaited(
          downloadComplete?.then((_) {
            if (!identical(_currentAudio, audio)) return;
            _currentDownloadReady = true;
            _prefetchNext();
          }, onError: (Object _) {}),
        );
        _setLoading(false);
        retryNotifier.value = null;
        _prefetchNext();
        return;
      } catch (e) {
        if (generation != _loadGeneration) return;
        debugPrint('[playback] 加载失败（${track.id}）: $e');
        final retry = await _waitForRetry(e, generation);
        if (generation != _loadGeneration) return;
        if (retry) {
          loadProgressNotifier.value = 0;
          continue;
        }
        retryNotifier.value = null;
        await _handleLoadFailure(track, _asPlaybackFailure(e));
        return;
      } finally {
        if (opened != null && !identical(opened, _currentAudio)) {
          _leases.release(opened);
        }
      }
    }
  }

  TrackPlaybackException _asPlaybackFailure(Object error) =>
      error is TrackPlaybackException
      ? error
      : TrackPlaybackException(
          TrackPlaybackFailure.network,
          '播放失败，请稍后重试',
          error,
        );

  /// "This song can't be played": expired URL / region restriction / taken
  /// down.
  ///
  /// Retrying makes no difference for these failures; the only option is to
  /// skip to the next track.
  static bool _isUnsuitableTrack(TrackPlaybackException failure) =>
      failure.kind == TrackPlaybackFailure.unavailable;

  /// "This attempt failed to load": offline, timeout, the peer closed the
  /// connection midway.
  ///
  /// Kept separate from [TrackPlaybackFailure.kind]: that one is derived from
  /// status codes and also files transport-level blips under `network`,
  /// which does not necessarily mean the track itself has a problem.
  static bool _isTransientFailure(TrackPlaybackException failure) =>
      isConnectionFailure(failure);

  /// Handles a load failure: exposes the error state; "unplayable" failures
  /// auto-skip to the next track (with a limit).
  ///
  /// There are two limits:
  /// - With [pauseAfterFailures] on (the default): stop when the
  ///   [failureLimit]-th track in a row is still unplayable, and mark it
  ///   autoPaused.
  /// - Always: never skip more than one pass over the context, to avoid an
  ///   endless loop when the whole playlist is unplayable.
  ///
  /// Network failures do not count as "this song can't be played" and are
  /// exempt from both limits: first replay the current track once
  /// automatically; if the replay also fails, stay on the current track and
  /// ask the user to press "Retry".
  Future<void> _handleLoadFailure(
    SpotifyTrack track,
    TrackPlaybackException failure,
  ) async {
    _transition(false);
    final unsuitable = _isUnsuitableTrack(failure);
    final failures = unsuitable ? _consecutiveSkips + 1 : _consecutiveSkips;
    final hitLimit =
        unsuitable && _pauseAfterFailures && failures >= failureLimit;
    // A network failure gets one more replay: the backoff replay has used up
    // the budget, so give it back here so it gets the full
    // [PlaybackRetry.limit] attempts, just like the first time.
    // [_transientRetried] makes sure this happens only once: if the replay
    // fails again we report the error instead of looping on our own,
    // otherwise the user would be stuck watching "Retrying" with no sound and
    // no way to act.
    final retryable =
        _isTransientFailure(failure) && !unsuitable && _retry.canReplayOnce;
    final canSkip =
        !hitLimit &&
        unsuitable &&
        _consecutiveSkips < max(max(_order.length, _userQueue.length + 1), 1) &&
        (_userQueue.isNotEmpty ||
            _orderPos + 1 < _order.length ||
            _repeatMode != SpotifyRepeatMode.off);
    final error = PlaybackError(
      serial: ++_errorSerial,
      track: track,
      exception: failure,
      skipped: canSkip,
      autoPaused: hitLimit,
      consecutiveFailures: failures,
      retryable: retryable,
    );
    // The track will get a backoff replay: hold off on the error for now.
    // Streams dropping while switching tracks in the background are common
    // and a second try usually works; showing a "failed to load" message for
    // every blip is noise. Report only if the replay fails too.
    if (retryable) {
      _setLoading(false);
      await _retryTrack();
      return;
    }
    _playbackError = error;
    _errorController.add(_playbackError!);
    if (!canSkip) {
      // The replay failed too: we won't auto-retry this track again, so leave
      // the "this attempt failed to load" budget for the user's next "Retry"
      // (that is a new manual playback attempt; see [_startTrack]).
      _retry.resetBudget();
      _isStartingPlayback = false;
      _isPlaying = false;
      _isBuffering = false;
      if ((_inBackground || _loadSeenInBackground) &&
          _isTransientFailure(failure)) {
        _armRetryOnResume(track.id);
        // The failure landed after the app already came back: the resume
        // event has passed, so reload now.
        if (!_inBackground && willRetryOnResume) {
          scheduleMicrotask(_retryAfterBackgroundFailure);
        }
      }
    }
    _setLoading(false);
    if (canSkip) {
      _consecutiveSkips++;
      await nextTrack(isAutoSkip: true);
    } else {
      notifyListeners();
    }
  }

  /// EME engine runtime error (license exchange failed / fatal HLS error /
  /// Widevine unavailable): a failure that only surfaces after loading
  /// succeeded and playback was set up. Reuses [_handleLoadFailure] to show a
  /// visible message, clears [_loadedTrackId] and records the position, so
  /// the next play does a full reload.
  void _onEmeError(EmePlaybackException err) {
    final track = _currentTrack;
    // Ignore leftover events (track or source already changed) and duplicates
    // (one failure firing several HLS errors).
    if (track == null || _loadedTrackId != track.id) return;
    _loadedTrackId = null;
    _resumeAt = positionNotifier.value;
    final failure = err.webSignInSuggested
        ? TrackPlaybackException(
            TrackPlaybackFailure.webSignInRequired,
            'Web 登录态已失效，请重新完成 Web 登录',
            err,
          )
        : TrackPlaybackException(
            TrackPlaybackFailure.network,
            '全曲播放失败，请重试',
            err,
          );
    // Rate-limited license requests are waited out like a dropped connection
    // (on their own, longer schedule): the limit lifts by itself, and without
    // this the player just sat there until the app was restarted.
    if (isConnectionFailure(failure) || isLicenseThrottled(failure)) {
      unawaited(_playAudio(track, connectionError: failure));
    } else {
      unawaited(_handleLoadFailure(track, failure));
    }
  }

  /// Stops using the current source and returns it to the loader (a streaming
  /// download with no other users is cancelled after a grace period).
  void _releaseCurrentAudio() {
    final audio = _currentAudio;
    _currentAudio = null;
    if (audio != null) _leases.release(audio);
  }

  void _setLoading(bool value) {
    if (_isLoadingTrack == value) return;
    _isLoadingTrack = value;
    notifyListeners();
  }

  /// The download failed for good mid-stream (auto-resume and switching CDNs
  /// did not help): the buffered part plays to the end, a network error is
  /// shown here, and the next play reloads (no auto-skip).
  void _watchStream(
    ProgressiveAudio stream,
    SpotifyTrack track,
    int generation,
  ) {
    stream.done.catchError((Object e) {
      if (generation != _loadGeneration) return;
      _loadedTrackId = null;
      _resumeAt = positionNotifier.value;
      if (isConnectionFailure(e)) {
        unawaited(_playAudio(track, connectionError: e));
        return;
      }
      _playbackError = PlaybackError(
        serial: ++_errorSerial,
        track: track,
        exception: TrackPlaybackException(
          TrackPlaybackFailure.network,
          '音频下载中断，请检查网络后重试',
          e,
        ),
        skipped: false,
        autoPaused: false,
        consecutiveFailures: 1,
      );
      _errorController.add(_playbackError!);
      notifyListeners();
    });
  }

  List<int> _prepareNextCycle() {
    if (_nextCycleOrder == null) {
      _nextCycleOrder = List.of(_order);
      if (_shuffle) _nextCycleOrder!.shuffle(_random);
    }
    return _nextCycleOrder!;
  }

  /// Prefetches the next track (user queue first, then context order); only
  /// one background prefetch runs at a time.
  void _prefetchNext() {
    if (_downloadsContext) return;
    final loader = audioLoader;
    if (loader == null ||
        _currentAudio == null ||
        _loadedTrackId != _currentTrack?.id ||
        !_currentDownloadReady ||
        _isLoadingTrack ||
        _stopAfterCurrent ||
        _repeatMode == SpotifyRepeatMode.track ||
        _prefetching) {
      return;
    }
    SpotifyTrack? next;
    if (_userQueue.isNotEmpty) {
      next = _userQueue.first.track;
      if (downloads?.contains(next.id) == true) return;
    } else if (_orderPos + 1 < _order.length) {
      next = _contextTracks[_order[_orderPos + 1]];
    } else if (_repeatMode == SpotifyRepeatMode.context && _order.isNotEmpty) {
      next = _contextTracks[_prepareNextCycle().first];
    }
    // Long podcasts are read on demand; the whole episode is not downloaded
    // ahead of time.
    if (next != null &&
        next.isPlayable &&
        next.id.isNotEmpty &&
        next.id != _prefetchedTrackId &&
        !next.uri.startsWith('spotify:episode:')) {
      final nextId = next.id;
      _prefetchedTrackId = nextId;
      _prefetching = true;
      unawaited(() async {
        try {
          await loader.prefetch(nextId);
        } catch (_) {
          // A prefetch failure is not a playback failure; the real track
          // change can still reload through the normal flow.
        } finally {
          _prefetching = false;
          // The queue may have changed during the download; only chase the
          // latest next track.
          _prefetchNext();
        }
      }());
    }
  }

  /// Clears the playback error state (call once the UI message has been
  /// seen).
  void clearPlaybackError() {
    if (_playbackError == null) return;
    _playbackError = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Playback commands
  // ---------------------------------------------------------------------------

  /// Plays the given track. [contextQueue] is the list it belongs to
  /// (playlist / album / search results); when not given, the single track is
  /// used as the context.
  Future<void> playTrack(
    SpotifyTrack track, {
    List<SpotifyTrack>? contextQueue,
    PlaybackContext? context,
  }) async {
    final intent = ++_playIntent;
    final switching = _isSwitchingContext(context);
    final remote = remotePlay;
    _repeatModeForNextPlay = switching ? _defaultRepeatMode : null;
    try {
      if (remote != null &&
          await remote(
            context ?? PlaybackContext.none,
            contextQueue ?? [track],
            track,
          )) {
        return;
      }
    } finally {
      _repeatModeForNextPlay = null;
    }
    if (intent != _playIntent) return;
    if (switching) _applyDefaultRepeatMode();
    await _playLocal(
      track,
      contextQueue: contextQueue,
      context: context,
      applyDefaultRepeat: false,
    );
  }

  /// Plays locally without going through [remotePlay]: used when the Connect
  /// player receives a remote command, so it is not forwarded back to the
  /// remote. Starts at [startAt]; with [paused], stops there after loading.
  @override
  Future<void> playLocal(
    SpotifyTrack track, {
    List<SpotifyTrack>? contextQueue,
    PlaybackContext? context,
    Duration? startAt,
    bool paused = false,
  }) async {
    ++_playIntent;
    await _playLocal(
      track,
      contextQueue: contextQueue,
      context: context,
      startAt: startAt,
      deferLoad: paused,
    );
  }

  /// Plays locally (bypassing the remote takeover).
  Future<void> _playLocal(
    SpotifyTrack track, {
    List<SpotifyTrack>? contextQueue,
    PlaybackContext? context,
    Duration? startAt,
    bool deferLoad = false,
    bool applyDefaultRepeat = true,
  }) async {
    _receiverQueue = null;
    if (applyDefaultRepeat && _isSwitchingContext(context)) {
      _applyDefaultRepeatMode();
    }
    var tracks = (contextQueue == null || contextQueue.isEmpty)
        ? [track]
        : List.of(contextQueue);
    // The same song may appear several times in a list: first locate the row
    // the user tapped by object identity, and fall back to matching by id if
    // that fails (the caller passed a different object).
    var index = tracks.indexWhere((t) => identical(t, track));
    if (index == -1 && track.id.isNotEmpty) {
      index = tracks.indexWhere((t) => t.id == track.id);
    }
    if (index == -1) {
      tracks = [track, ...tracks];
      index = 0;
    }
    _contextTracks = tracks;
    _context = context ?? PlaybackContext.none;
    _rebuildOrder(index);
    await _startTrack(track, startAt: startAt, deferLoad: deferLoad);
  }

  void _onRegionNetworkChanged() {
    final track = _currentTrack;
    if (track == null || !isPlaybackActive || _playingDownload) return;
    unawaited(_recheckActivePlaybackRegion(track));
  }

  Future<void> _recheckActivePlaybackRegion(SpotifyTrack track) async {
    final gate = regionGate;
    if (gate == null || _disposed) return;
    final block = await gate.recheck();
    if (block == null || _disposed) return;
    if (_currentTrack?.id == track.id) {
      final savedPos = position;
      await pause();
      if (_disposed) return;
      _loadedTrackId = null;
      _resumeAt = savedPos;
      await _blockOnRegion(track);
    }
  }

  /// Egress region gate before playback starts and when the network changes:
  /// if mainland China is detected, stop on this track with a message and
  /// load no audio at all.
  ///
  /// Only blocks local playback, not background prefetch (a failed prefetch
  /// makes no sound anyway).
  Future<bool> _blockOnRegion(SpotifyTrack track, {int? generation}) async {
    final gate = regionGate;
    if (gate == null || track.id.isEmpty) return false;
    PlaybackRegionBlock? block;
    try {
      block = await gate.ensureAllowed();
    } catch (_) {
      // If the check itself fails, treat it as "unknown"; a failed probe is
      // no reason to block listening.
      return false;
    }
    if (_disposed) return true;
    if (block == null) return false;
    if (generation != null && generation != _loadGeneration) return true;
    _transition(false);
    _playbackError = PlaybackError(
      serial: ++_errorSerial,
      track: track,
      exception: TrackPlaybackException(
        TrackPlaybackFailure.regionBlocked,
        '当前网络出口在中国大陆，Spotify 无法播放',
      ),
      skipped: false,
      autoPaused: false,
      consecutiveFailures: 1,
      retryable: false,
    );
    _errorController.add(_playbackError!);
    _isStartingPlayback = false;
    _isPlaying = false;
    _isBuffering = false;
    _setLoading(false);
    notifyListeners();
    return true;
  }

  /// Takes the server's actual order instead of shuffling locally. A matching
  /// full context only fills in the tail that was not sent; when the server
  /// reorders or enables shuffle, the original playlist order is never
  /// appended.
  @override
  Future<void> playReceiverQueue(
    List<SpotifyTrack> currentAndNext, {
    required Duration startAt,
    required bool paused,
  }) async {
    if (currentAndNext.isEmpty) return;
    final hadSeed = _receiverQueue != null;
    final prevContextUri = _context.uri;
    final queue = _receiverOrder(currentAndNext);
    final switchingContext =
        hadSeed ||
        prevContextUri.isEmpty ||
        queue.context.uri.isEmpty ||
        queue.context.uri != prevContextUri;
    _contextTracks = queue.tracks;
    _context = queue.context;
    _order = List.generate(_contextTracks.length, (i) => i);
    _orderPos = queue.index;
    if (switchingContext) {
      _applyDefaultRepeatMode();
    }
    await _startTrack(
      currentAndNext.first,
      startAt: startAt,
      deferLoad: paused,
    );
  }

  ({List<SpotifyTrack> tracks, PlaybackContext context, int index})
  _receiverOrder(List<SpotifyTrack> window) {
    final seed = _receiverQueue;
    final matchesSeed =
        seed != null &&
        (seed.startUri == null || seed.startUri == window.first.uri) &&
        seed.tracks.any((t) => t.uri == window.first.uri);
    final existing = matchesSeed
        ? seed.tracks
        : [for (final i in _order) _contextTracks[i]];
    final context = matchesSeed ? seed.context : _context;
    if (matchesSeed) {
      _receiverQueue = null;
      final left = _context.uri;
      _leftContextUri = left.isNotEmpty && left != seed.context.uri
          ? left
          : null;
    } else {
      // Not started from a local track-pick entry point (another device
      // changed the track / context): the URI we recorded as having left no
      // longer applies, otherwise when another device switches this device
      // back to that context, the cluster push would be ignored as a late
      // stale push.
      _leftContextUri = null;
    }
    // Match forward from the current position; duplicate tracks are still
    // told apart by playback position.
    var index = existing.indexWhere(
      (t) => t.uri == window.first.uri,
      matchesSeed ? 0 : _orderPos.clamp(0, existing.length),
    );
    if (index < 0 && !matchesSeed) {
      index = existing.indexWhere((t) => t.uri == window.first.uri);
    }
    final prefix =
        index >= 0 &&
        window.length <= existing.length - index &&
        List.generate(
          window.length,
          (i) => existing[index + i].uri == window[i].uri,
        ).every((v) => v);
    // A shuffle order already confirmed by the server can be kept; the
    // original playlist seed does not represent the shuffled order.
    if (prefix && !(matchesSeed && _shuffle)) {
      return (
        tracks: [
          ...existing.take(index),
          ...window,
          ...existing.skip(index + window.length),
        ],
        context: context,
        index: index,
      );
    }
    if (matchesSeed) {
      // Diagnostics: the order the server sent for a track pick differs from
      // the picked list (only a short window is left).
      String names(Iterable<SpotifyTrack> ts) =>
          ts.map((t) => '${t.name}(${t.uri})').join(' → ');
      debugPrint(
        '[playback] Connect 窗口与所点列表不一致，队列只保留窗口：'
        'shuffle=$_shuffle context=${seed.context.uri} '
        '窗口=${names(window)}；列表从所点处=${names(seed.tracks.skip(index < 0 ? 0 : index).take(window.length))}'
        '${index < 0 ? '（列表中找不到当前曲目）' : ''}',
      );
    }
    final fallback =
        receiverContext?.call(window.first.uri) ?? PlaybackContext.none;
    return (
      tracks: List.of(window),
      context: matchesSeed
          ? seed.context
          : (_isReceiverContext(fallback.uri)
                ? fallback
                : PlaybackContext.none),
      index: 0,
    );
  }

  /// Updates Connect's sliding queue window without reloading audio or
  /// resetting the position. Played history is kept; when this device already
  /// has the full list and the window is a prefix of it, the tail that has
  /// not been sent yet is not cut off.
  @override
  void updateReceiverQueue(List<SpotifyTrack> currentAndNext) {
    if (currentAndNext.isEmpty ||
        currentAndNext.first.uri != _currentTrack?.uri) {
      return;
    }
    final seed = _receiverQueue;
    if (seed != null &&
        (seed.startUri == null || seed.startUri == currentAndNext.first.uri) &&
        seed.tracks.any((t) => t.uri == currentAndNext.first.uri)) {
      final queue = _receiverOrder(currentAndNext);
      _contextTracks = queue.tracks;
      _context = queue.context;
      _order = List.generate(_contextTracks.length, (i) => i);
      _orderPos = queue.index;
      _queueChanged();
      return;
    }
    final existing = [for (final i in _order) _contextTracks[i]];
    final matchesCurrent =
        existing.isNotEmpty && existing[_orderPos].uri == _currentTrack?.uri;
    // While a queued track plays, _orderPos still points at the previous
    // context track. That position is history too, so history and the tail
    // must not be cleared just because the current track is not in the
    // context.
    final history = existing
        .take(matchesCurrent ? _orderPos : _orderPos + 1)
        .toList();
    final remaining = matchesCurrent
        ? existing.sublist(_orderPos)
        : [currentAndNext.first, ...existing.skip(_orderPos + 1)];
    final isPrefix =
        currentAndNext.length <= remaining.length &&
        List.generate(
          currentAndNext.length,
          (i) => currentAndNext[i].uri == remaining[i].uri,
        ).every((v) => v);
    final next = [
      ...currentAndNext,
      if (isPrefix) ...remaining.skip(currentAndNext.length),
    ];
    if (listEquals(
      existing.map((t) => t.uri).toList(),
      [...history, ...next].map((t) => t.uri).toList(),
    )) {
      return;
    }
    _contextTracks = [...history, ...next];
    _order = List.generate(_contextTracks.length, (i) => i);
    _orderPos = history.length;
    _queueChanged();
  }

  /// When acting as a Connect player, replaces the list after the current
  /// track with the server's full queue (played history is kept).
  ///
  /// Unlike [updateReceiverQueue], the existing local tail is not kept. Once
  /// the server queue is known, extra tracks in the old local context (e.g. a
  /// radio this device was playing earlier) are not songs the server will
  /// play; keeping them would make this device play them next and diverge
  /// from the queue that other devices and the Web API see (issue #130).
  /// Does nothing while a local track pick is waiting for server confirmation
  /// ([prepareReceiverQueue]); during that time the picked list is
  /// authoritative.
  @override
  void replaceReceiverUpcoming(List<SpotifyTrack> currentAndNext) {
    if (currentAndNext.isEmpty ||
        currentAndNext.first.uri != _currentTrack?.uri ||
        _receiverQueue != null) {
      return;
    }
    final existing = [for (final i in _order) _contextTracks[i]];
    final matchesCurrent =
        existing.isNotEmpty &&
        _orderPos < existing.length &&
        existing[_orderPos].uri == _currentTrack?.uri;
    final history = existing
        .take(
          matchesCurrent
              ? _orderPos
              : (_orderPos + 1).clamp(0, existing.length),
        )
        .toList();
    final next = [...history, ...currentAndNext];
    if (listEquals(
      existing.map((t) => t.uri).toList(),
      next.map((t) => t.uri).toList(),
    )) {
      return;
    }
    _contextTracks = next;
    _order = List.generate(_contextTracks.length, (i) => i);
    _orderPos = history.length;
    _queueChanged();
  }

  /// Plays the whole context from the start (big play button on detail
  /// pages). In shuffle mode it starts from a random track.
  Future<void> playContext(
    List<SpotifyTrack> tracks,
    PlaybackContext context,
  ) async {
    if (tracks.isEmpty) return;
    final intent = ++_playIntent;
    final remote = remotePlay;
    _repeatModeForNextPlay = _defaultRepeatMode;
    try {
      if (remote != null && await remote(context, tracks, null)) return;
    } finally {
      _repeatModeForNextPlay = null;
    }
    if (intent != _playIntent) return;
    // Apply the default repeat mode from settings when switching playlists /
    // playing a context from the start (local settings are left alone when
    // handing off to a remote device).
    _applyDefaultRepeatMode();
    final start = _shuffle ? _random.nextInt(tracks.length) : 0;
    await _playLocal(
      tracks[start],
      contextQueue: tracks,
      context: context,
      applyDefaultRepeat: false,
    );
  }

  int _reorderRequest = 0;

  /// The user re-sorted the list that is playing: what comes next follows the
  /// new order of [tracks] from the current song on (issue #198). The song
  /// itself keeps playing, and with shuffle on the shuffled order stays.
  /// Does nothing when [context] is not what is playing.
  Future<void> reorderContext(
    List<SpotifyTrack> tracks,
    PlaybackContext context,
  ) async {
    final current = _currentTrack;
    if (current == null || _order.isEmpty || !isFromContext(context.uri)) {
      return;
    }
    final at = _positionIn(tracks, _contextTracks[_order[_orderPos]]);
    if (at < 0) return;
    final request = ++_reorderRequest;
    final intent = _playIntent;
    final next = _context.withReordered(
      context.reordered,
      sortingCriteria: context.sortingCriteria,
      originalOrder: context.originalOrder,
    );
    final remote = remoteReorder;
    if (remote != null) {
      // A song from "Add to queue" is not part of the list: put it in front
      // of what is left of it
      final list = _playingFromQueue
          ? [current, ...tracks.skip(at + 1)]
          : tracks;
      if (!await remote(next, list, current)) return;
    }
    // Something else was picked or sorted meanwhile
    if (_disposed || intent != _playIntent || request != _reorderRequest) {
      return;
    }
    if (_shuffle) {
      _keepOrderIn(tracks);
    } else {
      _order = List.generate(tracks.length, (i) => i);
      _orderPos = at;
    }
    _contextTracks = List.of(tracks);
    _context = next;
    _queueChanged();
  }

  /// Where [track] is in [tracks]: the same object first (a song may appear
  /// several times), then the same song; -1 when it is not there.
  static int _positionIn(List<SpotifyTrack> tracks, SpotifyTrack track) {
    final same = tracks.indexWhere((t) => identical(t, track));
    if (same >= 0) return same;
    return tracks.indexWhere((t) => _songKey(t) == _songKey(track));
  }

  static String _songKey(SpotifyTrack track) =>
      track.id.isNotEmpty ? track.id : track.uri;

  /// Rewrites [_order] for the same songs listed as [tracks], keeping the
  /// order they play in; songs that are new in [tracks] come last.
  void _keepOrderIn(List<SpotifyTrack> tracks) {
    final places = <String, List<int>>{};
    for (var i = 0; i < tracks.length; i++) {
      places.putIfAbsent(_songKey(tracks[i]), () => []).add(i);
    }
    final order = <int>[];
    var position = 0;
    for (var pos = 0; pos < _order.length; pos++) {
      if (pos == _orderPos) position = order.length;
      final left = places[_songKey(_contextTracks[_order[pos]])];
      if (left != null && left.isNotEmpty) order.add(left.removeAt(0));
    }
    order.addAll([for (final left in places.values) ...left]..shuffle(_random));
    _order = order;
    _orderPos = position;
  }

  @override
  Future<void> togglePlayPause() async {
    final track = _currentTrack;
    if (track == null) return;
    debugPrint(
      '[playback] 播放/暂停切换（playing=$isPlaybackActive, '
      'loaded=${_loadedTrackId == track.id}）',
    );

    if (_isLoadingTrack) {
      await pause();
      return;
    }
    if (isPlaybackActive) {
      await pause();
    } else if (_loadedTrackId != track.id) {
      // Not loaded yet / the last load failed (retry).
      _retry.resetForNewAttempt();
      _playbackError = null;
      await _playAudio(track);
    } else {
      _resumeAudio(track, _loadGeneration);
    }
  }

  /// Starts or resumes the current track for a remote command; never pauses.
  ///
  /// Unlike [togglePlayPause], a session that is only waiting for a pick to
  /// come back from the server ([hasPendingPick]) still counts as not
  /// playing here, so the server's "resume the current track" is not turned
  /// into a pause.
  @override
  Future<void> resume() async {
    final track = _currentTrack;
    if (track == null || _isLoadingTrack || _isPlaying) return;
    _clearPendingPick();
    if (_loadedTrackId != track.id) {
      _retry.resetForNewAttempt();
      _playbackError = null;
      await _playAudio(track);
    } else {
      _resumeAudio(track, _loadGeneration);
    }
  }

  /// Skip only, without changing tracks: replay the current track.
  Future<void> _retryTrack() async {
    try {
      await _retry.runReplay(() => _startTrack(_currentTrack!, isRetry: true));
    } finally {
      // Restore the "consecutive skips" count: a network blip is not "this
      // song can't be played" and should not count toward either limit.
      _consecutiveSkips = (_consecutiveSkips - 1).clamp(0, 1 << 30);
    }
  }

  /// Next track. [isAutoSkip] means it was triggered by "auto-skip
  /// unplayable" (the consecutive-skip count is not reset).
  ///
  /// Repeat-one only applies when a track "finishes naturally" (see
  /// [_handleTrackEnded]); a manual next / unplayable auto-skip both move to
  /// the next track, wrapping at the end of the list per the repeat mode.
  /// Otherwise pressing next under repeat-one would never leave the track,
  /// and broken tracks would be retried over and over.
  @override
  Future<void> nextTrack({bool isAutoSkip = false}) async {
    if (_userQueue.isNotEmpty) {
      await _startTrack(
        _userQueue.removeAt(0).track,
        isRetry: isAutoSkip,
        fromQueue: true,
      );
      return;
    }

    if (!_downloadsContext && _orderPos + 1 >= _order.length) {
      final window = receiverWindow?.call() ?? const <SpotifyTrack>[];
      if (window.length > 1) {
        debugPrint('[playback] 本机队列到头，按 Connect 状态机补齐 ${window.length - 1} 首');
        updateReceiverQueue(window);
      }
    }

    if (_orderPos + 1 < _order.length) {
      _orderPos++;
      await _startTrack(
        _contextTracks[_order[_orderPos]],
        isRetry: isAutoSkip,
        fromQueue: false,
      );
      return;
    }

    if (_repeatMode != SpotifyRepeatMode.off && _order.isNotEmpty) {
      _order = _prepareNextCycle();
      _nextCycleOrder = null;
      _orderPos = 0;
      await _startTrack(
        _contextTracks[_order[_orderPos]],
        isRetry: isAutoSkip,
        fromQueue: false,
      );
      return;
    }

    // The context has finished: with autoplay on, continue with similar
    // songs; otherwise stop at the start of the current track.
    if (await _startAutoplay() || _disposed) return;
    await pause();
    if (_disposed) return;
    await seekTo(Duration.zero);
  }

  /// How long autoplay waits for similar songs before it stops instead.
  static const Duration autoplayFetchTimeout = Duration(seconds: 20);

  /// Fetches similar songs seeded by the current track and plays from the
  /// first one; returns false when autoplay is off, nothing was found, or the
  /// user picked another song in the meantime.
  ///
  /// Goes through [playTrack] (the same path as a user pick): when the local
  /// Connect player is online it is sent via the server, so other devices see
  /// it in sync.
  Future<bool> _startAutoplay() async {
    if (_downloadsContext) return false;
    final source = autoplaySource;
    final seed = _currentTrack;
    if (!_autoplay || source == null || seed == null) return false;
    final intent = _playIntent;
    final generation = _loadGeneration;
    ({List<SpotifyTrack> tracks, PlaybackContext context})? result;
    try {
      // A fetch that never answers would otherwise keep the session
      // "starting" forever; give up like a failed fetch.
      result = await source(seed).timeout(autoplayFetchTimeout);
    } catch (e) {
      debugPrint('[autoplay] 取相似歌曲失败：$e');
      return false;
    }
    // The user picked another song / the track changed while we waited:
    // stay out of it.
    if (intent != _playIntent || generation != _loadGeneration) return true;
    final tracks = [
      for (final t in result?.tracks ?? const <SpotifyTrack>[])
        if (t.id != seed.id) t,
    ];
    if (tracks.isEmpty) return false;
    // The top bar only says "Recommended for you"; the radio playlist URI is
    // still used for handing off to Connect.
    await playTrack(
      tracks.first,
      contextQueue: tracks,
      context: PlaybackContext.autoplay(uri: result!.context.uri),
    );
    return true;
  }

  /// Previous track: by default switches tracks regardless of how long the
  /// current one has played (see the test conventions); at the start of the
  /// list it wraps to the end in repeat mode.
  ///
  /// With [smartPrevious] on and at least [smartPreviousThreshold] played, it
  /// restarts the current track instead. Gestures that clearly mean "switch
  /// track", such as swiping the cover / mini bar, pass [allowRestart] as
  /// false to skip this rule.
  @override
  Future<void> previousTrack({bool allowRestart = true}) async {
    if (allowRestart && _smartPrevious && position >= smartPreviousThreshold) {
      await seekTo(Duration.zero);
      return;
    }
    if (_order.isEmpty) {
      await seekTo(Duration.zero);
      return;
    }
    if (_orderPos == 0) {
      if (_repeatMode == SpotifyRepeatMode.off || _order.length < 2) {
        await seekTo(Duration.zero);
        return;
      }
      _orderPos = _order.length - 1;
      await _startTrack(_contextTracks[_order[_orderPos]]);
      return;
    }
    _orderPos--;
    await _startTrack(_contextTracks[_order[_orderPos]]);
  }

  @override
  Future<void> seekTo(Duration pos) async {
    final maxMs = _duration.inMilliseconds;
    final clamped = Duration(
      milliseconds: pos.inMilliseconds.clamp(
        0,
        maxMs > 0 ? maxMs : pos.inMilliseconds,
      ),
    );
    positionNotifier.value = clamped;
    _scheduleSave();
    // Audio not loaded yet (restored session / last load failed): remember
    // the position and start from here when play is pressed.
    if (_currentTrack != null && _loadedTrackId != _currentTrack!.id) {
      _resumeAt = clamped;
      return;
    }
    _earlyEnd?.userSeek(clamped);
    await _audio.seek(clamped);
  }

  Future<void> toggleShuffle() async {
    final next = !_shuffle;
    final sync = syncOptionsBeforeApply;
    if (sync != null) {
      final ok = await sync(shuffle: next);
      if (!ok || _disposed) return;
    }
    _shuffle = next;
    if (_order.isNotEmpty) _rebuildOrder(_order[_orderPos]);
    _scheduleSave();
    _prefetchNext();
    notifyListeners();
  }

  /// Sets shuffle directly (for Connect remote commands); no reordering when
  /// it is unchanged.
  @override
  void setShuffle(bool value) {
    if (value != _shuffle) {
      _shuffle = value;
      if (_order.isNotEmpty) _rebuildOrder(_order[_orderPos]);
      _scheduleSave();
      _prefetchNext();
      notifyListeners();
    }
  }

  /// Sets the repeat mode directly (for Connect remote commands).
  @override
  void setRepeatMode(SpotifyRepeatMode mode) {
    if (mode == _repeatMode) return;
    _repeatMode = mode;
    _nextCycleOrder = null;
    _scheduleSave();
    _prefetchNext();
    notifyListeners();
  }

  Future<void> cycleRepeatMode() async {
    final next = switch (_repeatMode) {
      SpotifyRepeatMode.off => SpotifyRepeatMode.context,
      SpotifyRepeatMode.context => SpotifyRepeatMode.track,
      SpotifyRepeatMode.track => SpotifyRepeatMode.off,
    };
    final sync = syncOptionsBeforeApply;
    if (sync != null) {
      final ok = await sync(repeat: next);
      if (!ok || _disposed) return;
    }
    setRepeatMode(next);
  }

  // ---------------------------------------------------------------------------
  // Last playback session
  // ---------------------------------------------------------------------------

  /// Restores at startup: paused at the last track and position, with the
  /// queue, shuffle, repeat and playback source restored too. Audio is not
  /// loaded right away (to avoid downloading at launch); it starts from the
  /// saved position when play is pressed.
  void _restoreSession() {
    final session = sessionStore?.read();
    if (session == null) return;
    // A default repeat mode set in settings wins; otherwise keep the last
    // session's.
    _applySession(session, repeatMode: _defaultRepeatMode);
  }

  /// Puts [session] in place, paused. Nothing may be loaded or playing.
  void _applySession(PlaybackSession session, {SpotifyRepeatMode? repeatMode}) {
    _currentTrack = session.current;
    _duration = Duration(milliseconds: session.current.durationMs);
    _context = session.context;
    _playingFromQueue = session.currentFromQueue;
    _shuffle = session.shuffle;
    _repeatMode = repeatMode ?? session.repeatMode;
    // The saved list is in playback order, so natural order after restoring
    // is the original order.
    _contextTracks = List.of(session.tracks);
    _order = List.generate(_contextTracks.length, (i) => i);
    _orderPos = _order.isEmpty ? 0 : session.index.clamp(0, _order.length - 1);
    for (final t in session.userQueue) {
      _userQueue.add(QueueEntry(_nextQueueUid++, t));
    }
    final maxMs = _duration.inMilliseconds;
    final position = maxMs > 0 && session.position.inMilliseconds >= maxMs
        ? Duration.zero
        : session.position;
    positionNotifier.value = position;
    _savedPosition = position;
    _resumeAt = position > Duration.zero ? position : null;
  }

  /// What another device needs to go on from here; null when there is no
  /// current track.
  PlaybackSession? get sessionSnapshot => _snapshot();

  /// Goes on with a session from another device instead of the current one.
  Future<void> adoptSession(
    PlaybackSession session, {
    required bool play,
  }) async {
    await discardSession();
    // The user may have picked something else in the meantime.
    if (_disposed || _currentTrack != null) return;
    _applySession(session);
    notifyListeners();
    await flushSession();
    if (play && _currentTrack?.id == session.current.id) await resume();
  }

  /// Current state -> session snapshot; null when there is no current track.
  PlaybackSession? _snapshot() {
    final current = _currentTrack;
    if (current == null) return null;
    var tracks = const <SpotifyTrack>[];
    var index = 0;
    if (_order.isNotEmpty) {
      final from = max(0, _orderPos - PlaybackSession.maxBefore);
      final to = min(_order.length, _orderPos + 1 + PlaybackSession.maxAfter);
      tracks = [for (final i in _order.sublist(from, to)) _contextTracks[i]];
      index = _orderPos - from;
    }
    return PlaybackSession(
      tracks: tracks,
      index: index,
      current: current,
      userQueue: [
        for (final e in _userQueue.take(PlaybackSession.maxUserQueue)) e.track,
      ],
      context: _context,
      currentFromQueue: _playingFromQueue,
      position: positionNotifier.value,
      shuffle: _shuffle,
      repeatMode: _repeatMode,
    );
  }

  /// Merges multiple changes in the same event turn into a single write.
  void _scheduleSave() {
    if (sessionStore == null || _saveScheduled) return;
    _saveScheduled = true;
    scheduleMicrotask(() {
      _saveScheduled = false;
      unawaited(flushSession());
    });
  }

  /// Saves the current session immediately (called when exiting the app /
  /// going to the background).
  Future<void> flushSession() async {
    final store = sessionStore;
    final session = _snapshot();
    if (store == null || session == null) return;
    _savedPosition = session.position;
    await store.write(session);
  }

  /// Sign-out / account switch: the last playback session belongs to the old
  /// account, so stop playback and clear it (memory + disk).
  Future<void> discardSession() async {
    _transition(false);
    ++_playIntent;
    ++_loadGeneration;
    _cancelRetry();
    _clearPendingPick();
    _clearRetryOnResume();
    _isLoadingTrack = false;
    _isStartingPlayback = false;
    _loadedTrackId = null;
    _currentTrack = null;
    _playingFromQueue = false;
    _receiverAutoplay = false;
    _leftContextUri = null;
    _releaseCurrentAudio();
    _nextCycleOrder = null;
    _context = PlaybackContext.none;
    _contextTracks = [];
    _order = [];
    _orderPos = 0;
    _userQueue.clear();
    _resumeAt = null;
    _savedPosition = Duration.zero;
    _duration = Duration.zero;
    _isPlaying = false;
    _isBuffering = false;
    _playbackError = null;
    _currentDownloadReady = false;
    _prefetchedTrackId = null;
    _consecutiveSkips = 0;
    _volumeCtrl.resetTrackGain();
    positionNotifier.value = Duration.zero;
    loadProgressNotifier.value = 0;
    try {
      await _audio.stop();
    } catch (_) {}
    await sessionStore?.clear();
    if (_disposed) return;
    notifyListeners();
  }

  // ---------------------------------------------------------------------------
  // Volume
  // ---------------------------------------------------------------------------

  static const int maxFadeSeconds = PlaybackVolumeController.maxFadeSeconds;

  /// [persist] is false while dragging and the value is written on release,
  /// to avoid writing SharedPreferences every frame.
  @override
  void setVolume(double value, {bool persist = false}) {
    _volumeCtrl.setVolume(value, persist: persist);
    notifyListeners();
  }

  /// Volume normalization: attenuates loud songs using the file's own
  /// loudness data (settings page "Playback" group, persisted).
  bool get normalizeVolume => _volumeCtrl.normalizeVolume;

  void setNormalizeVolume(bool value) {
    if (_volumeCtrl.setNormalizeVolume(value)) {
      notifyListeners();
    }
  }

  static const int minVolumeGainDb = PlaybackVolumeController.minGainDb;
  static const int maxVolumeGainDb = PlaybackVolumeController.maxGainDb;

  /// Overall gain on top of [volume] (settings page "Playback" group,
  /// persisted), off by default.
  bool get volumeGainEnabled => _volumeCtrl.gainEnabled;

  void setVolumeGainEnabled(bool value) {
    if (_volumeCtrl.setGainEnabled(value)) notifyListeners();
  }

  /// The overall gain in dB, used while [volumeGainEnabled]. It never changes
  /// [volume] itself, so the volume slider and the volume reported to Spotify
  /// Connect stay as the user set them.
  int get volumeGainDb => _volumeCtrl.gainDb;

  /// Multiplier for [volumeGainDb]; 1 while the gain is off.
  double get volumeGainFactor => _volumeCtrl.gainFactor;

  /// [persist] is false while dragging, like [setVolume].
  void setVolumeGainDb(int value, {bool persist = true}) {
    if (_volumeCtrl.setGainDb(value, persist: persist)) notifyListeners();
  }

  /// Crossfade duration between songs (seconds); 0 means off.
  int get fadeSeconds => _volumeCtrl.fadeSeconds;

  void setFadeSeconds(int value) {
    if (_volumeCtrl.setFadeSeconds(
      value,
      position: positionNotifier.value,
      duration: _duration,
    )) {
      notifyListeners();
    }
  }

  void toggleMute() {
    setVolume(_volumeCtrl.mutedOrRestoredVolume(), persist: true);
  }

  // ---------------------------------------------------------------------------
  // Queue management
  // ---------------------------------------------------------------------------
  /// Drop removed files from the playback order without interrupting the
  /// source already playing or changing the order of shuffled songs.
  void _syncDownloadedQueue() {
    if (!_downloadsContext || _order.isEmpty) return;
    final current = _order[_orderPos];
    final length = _order.length;
    _order.removeWhere(
      (i) => i != current && !downloads!.contains(_contextTracks[i].id),
    );
    if (_order.length == length) return;
    _orderPos = _order.indexOf(current);
    _queueChanged();
  }

  /// Queue changed: notify the UI and save the session.
  void _queueChanged() {
    _nextCycleOrder = null;
    _scheduleSave();
    _prefetchNext();
    notifyListeners();
  }

  @override
  void addToQueue(SpotifyTrack track) {
    _userQueue.add(QueueEntry(_nextQueueUid++, track));
    _queueChanged();
  }

  /// Play next: insert at the front of the user queue so it plays right
  /// after the current track.
  void playNext(SpotifyTrack track) {
    _userQueue.insert(0, QueueEntry(_nextQueueUid++, track));
    _queueChanged();
  }

  void clearUserQueue() {
    if (_userQueue.isEmpty) return;
    _userQueue.clear();
    _queueChanged();
  }

  void removeFromUserQueue(int index) {
    if (index < 0 || index >= _userQueue.length) return;
    _userQueue.removeAt(index);
    _queueChanged();
  }

  /// [newIndex] is the target position after the original entry is removed
  /// (same as SliverReorderableList.onReorderItem).
  void reorderUserQueue(int oldIndex, int newIndex) {
    if (oldIndex < 0 || oldIndex >= _userQueue.length) return;
    final item = _userQueue.removeAt(oldIndex);
    _userQueue.insert(newIndex.clamp(0, _userQueue.length), item);
    _queueChanged();
  }

  /// Removes from the context's upcoming list (only skips it in this round's
  /// playback order; the original playlist is not modified).
  void removeFromUpNext(int index) {
    final pos = _orderPos + 1 + index;
    if (index < 0 || pos >= _order.length) return;
    _order.removeAt(pos);
    _queueChanged();
  }

  /// [newIndex] is the target position after the original entry is removed
  /// (same as SliverReorderableList.onReorderItem).
  void reorderUpNext(int oldIndex, int newIndex) {
    final base = _orderPos + 1;
    final count = _order.length - base;
    if (oldIndex < 0 || oldIndex >= count) return;
    final item = _order.removeAt(base + oldIndex);
    _order.insert(base + newIndex.clamp(0, count - 1), item);
    _queueChanged();
  }

  /// Tapping a track in "Next in queue": skips the queued tracks before it
  /// and plays it immediately.
  @override
  Future<void> playFromUserQueue(int index) async {
    if (index < 0 || index >= _userQueue.length) return;
    _userQueue.removeRange(0, index);
    await _startTrack(_userQueue.removeAt(0).track, fromQueue: true);
  }

  /// Tapping a track in "Next from": jumps straight to that position.
  @override
  Future<void> playFromUpNext(int index) async {
    final pos = _orderPos + 1 + index;
    if (index < 0 || pos >= _order.length) return;
    _orderPos = pos;
    await _startTrack(_contextTracks[_order[_orderPos]]);
  }

  // ---------------------------------------------------------------------------
  // Queue as reported to and edited by other devices (Desktop session)
  // ---------------------------------------------------------------------------

  @override
  QueueWindow queueWindow({required int before, required int after}) {
    // While a queued track plays, _orderPos still points at the context track
    // that played before it, which is history by then.
    final end = min(
      _playingFromQueue ? _orderPos + 1 : _orderPos,
      _order.length,
    );
    QueueItem item(int index) => (uid: index, track: _contextTracks[index]);
    final queued = _userQueue.take(after);
    final upcoming = _order
        .skip(_orderPos + 1)
        .take(after - queued.length)
        .toList();
    final room = after - queued.length - upcoming.length;
    return (
      previous: [
        for (final i in _order.sublist(max(0, end - before), end)) item(i),
      ],
      queued: [for (final e in queued) (uid: e.uid, track: e.track)],
      upcoming: [for (final i in upcoming) item(i)],
      nextRound: _repeatMode == SpotifyRepeatMode.context && room > 0
          ? [for (final i in _prepareNextCycle().take(room)) item(i)]
          : const [],
      playingFromQueue: _playingFromQueue,
      contextIndex: _orderPos < _order.length ? _order[_orderPos] : 0,
    );
  }

  @override
  void editQueue({
    required List<({int? uid, SpotifyTrack track})> queued,
    required List<({int? uid, SpotifyTrack track})> upcoming,
    required int replacedQueued,
    required int replacedUpcoming,
  }) {
    final entries = {for (final e in _userQueue) e.uid: e};
    _userQueue.replaceRange(0, min(replacedQueued, _userQueue.length), [
      for (final item in queued)
        entries[item.uid] ?? QueueEntry(_nextQueueUid++, item.track),
    ]);
    final start = min(_orderPos + 1, _order.length);
    _order.replaceRange(start, min(start + replacedUpcoming, _order.length), [
      for (final item in upcoming)
        if (item.uid case final uid?
            when uid >= 0 && uid < _contextTracks.length)
          uid
        else
          _appendContextTrack(item.track),
    ]);
    _queueChanged();
  }

  int _appendContextTrack(SpotifyTrack track) {
    _contextTracks.add(track);
    return _contextTracks.length - 1;
  }

  @override
  void fillTrackInfo(Iterable<SpotifyTrack> tracks) {
    final known = {
      for (final t in tracks)
        if (t.uri.isNotEmpty && t.name.isNotEmpty) t.uri: t,
    };
    if (known.isEmpty) return;
    SpotifyTrack? filled(SpotifyTrack t) =>
        t.name.isEmpty ? known[t.uri] : null;
    var changed = false;
    for (var i = 0; i < _contextTracks.length; i++) {
      if (filled(_contextTracks[i]) case final track?) {
        _contextTracks[i] = track;
        changed = true;
      }
    }
    for (var i = 0; i < _userQueue.length; i++) {
      if (filled(_userQueue[i].track) case final track?) {
        _userQueue[i] = QueueEntry(_userQueue[i].uid, track);
        changed = true;
      }
    }
    final current = _currentTrack;
    if (current != null) {
      if (filled(current) case final track?) {
        _currentTrack = track;
        if (_duration == Duration.zero) {
          _duration = Duration(milliseconds: track.durationMs);
        }
        changed = true;
      }
    }
    if (!changed) return;
    _scheduleSave();
    _prefetchNext();
    notifyListeners();
  }

  @override
  void dispose() {
    _transition(false);
    _disposed = true;
    _clearPendingPick();
    _clearRetryOnResume();
    _positionWatchdog?.cancel();
    _positionWatchdog = null;
    _lifecycle?.dispose();
    _lifecycle = null;
    downloads?.removeListener(_syncDownloadedQueue);
    if (identical(regionGate?.onNetworkChanged, _onRegionNetworkChanged)) {
      regionGate?.onNetworkChanged = null;
    }
    ++_loadGeneration;
    ++_playIntent;
    _releaseCurrentAudio();
    _cancelRetry();
    unawaited(flushSession()); // Snapshot is synchronous; file write is async.
    _posSub?.cancel();
    _durSub?.cancel();
    _stateSub?.cancel();
    _emeErrSub?.cancel();
    _errorController.close();
    positionNotifier.dispose();
    loadProgressNotifier.dispose();
    _retry.dispose();
    _audio.dispose();
    super.dispose();
  }
}
