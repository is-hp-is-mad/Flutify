import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../../../models/playback_context.dart';
import '../../../models/playback_state.dart';
import '../../../models/track.dart';
import '../../../ui/widgets/track_table/track_sort.dart';
import '../../playback/playback_port.dart';
import 'connect_state_device.dart';
import 'context_resolver.dart';
import 'device_player_state.dart';
import 'player_command.dart';

/// Connects a [ConnectStateDevice] to the local player: reports the player's
/// queue and carries out what other devices ask for.
///
/// The local queue stays the only queue. Its entries are reported with uids
/// made from their identity there (`q…` for tracks the user queued, `c…` for
/// context tracks), so an edited queue or a picked track that comes back can
/// be matched to the entry it means, even when a song appears twice.
class PlaybackDeviceHost implements ConnectDeviceHost {
  PlaybackDeviceHost(
    this.playback, {
    required this.resolveTracks,
    required this.username,
    int Function()? nowMs,
    Random? random,
  }) : _nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
       _random = random ?? Random() {
    playback.addListener(_onPlaybackChanged);
    playback.positionNotifier.addListener(_onPosition);
  }

  final DevicePlaybackPort playback;

  /// Looks up track details for up to [_batch] URIs; missing ones are left
  /// out.
  final Future<List<SpotifyTrack>> Function(List<String> uris) resolveTracks;
  final String Function() username;
  final int Function() _nowMs;
  final Random _random;

  late final ConnectStateDevice device;
  late final ContextResolver _contexts = ContextResolver(device.getJson);

  static const int _batch = 50;

  /// Batches looked up ahead of time for one context; the rest follows as
  /// playback gets there.
  static const int _batchesAhead = 10;
  static const Duration _firstBatchTimeout = Duration(seconds: 4);

  /// Repeat has three states locally, but two switches on the wire: while a
  /// track repeats, the context may repeat as well.
  bool _repeatContext = false;

  int _generation = 0;
  bool _disposed = false;
  int _lastPositionMs = 0;

  final Set<String> _unknown = {};
  List<String> _ahead = const [];
  bool _filling = false;

  void dispose() {
    _disposed = true;
    playback.removeListener(_onPlaybackChanged);
    playback.positionNotifier.removeListener(_onPosition);
  }

  // ---------------------------------------------------------------------------
  // Local state -> report
  // ---------------------------------------------------------------------------

  void _onPlaybackChanged() {
    device.stateChanged();
    if (device.isActive) unawaited(_fillTrackInfo());
  }

  void _onPosition() {
    final position = playback.position.inMilliseconds;
    // The position ticks a few times per second: a jump is a seek
    if ((position - _lastPositionMs).abs() > 2000) device.stateChanged();
    _lastPositionMs = position;
  }

  @override
  double get volume => playback.volume;

  @override
  void setVolume(double volume) => playback.setVolume(volume);

  @override
  void deactivated() {
    ++_generation;
    unawaited(playback.pause());
  }

  @override
  DevicePlayerState get state {
    final current = playback.currentTrack;
    final uri = current == null ? null : _uriOf(current);
    // Local files mean nothing to other devices
    if (current == null || uri == null) return const DevicePlayerState();
    final window = playback.queueWindow(
      before: DevicePlayerState.maxPrevious,
      after: DevicePlayerState.maxNext,
    );
    final context = playback.playbackContext;
    final contextUri = _contextUriOf(context, uri);
    final provider = context.kind == PlaybackContextKind.autoplay
        ? DeviceTrack.providerAutoplay
        : DeviceTrack.providerContext;
    List<DeviceTrack> contextTracks(List<QueueItem> items) => [
      for (final item in items)
        ?_reported(item, provider: provider, contextUri: contextUri),
    ];
    final nextRound = contextTracks(window.nextRound);
    final repeat = playback.repeatMode;
    if (repeat != SpotifyRepeatMode.track) {
      _repeatContext = repeat == SpotifyRepeatMode.context;
    }
    return DevicePlayerState(
      track: DeviceTrack(
        uri: uri,
        uid: window.playingFromQueue ? 'q-current' : 'c${window.contextIndex}',
        provider: window.playingFromQueue
            ? DeviceTrack.providerQueue
            : provider,
        metadata: {
          'context_uri': contextUri,
          'entity_uri': contextUri,
          if (window.playingFromQueue) 'is_queued': 'true',
          if (current.name.isNotEmpty) 'title': current.name,
          if (current.album case final album?) ...{
            if (album.name.isNotEmpty) 'album_title': album.name,
            if (album.uri.isNotEmpty) 'album_uri': album.uri,
          },
          if (current.coverUrl.isNotEmpty) 'image_url': current.coverUrl,
        },
      ),
      contextUri: contextUri,
      contextName: context.name,
      trackIndex: window.contextIndex,
      previous: contextTracks(window.previous),
      next: [
        for (final item in window.queued)
          ?_reported(
            item,
            provider: DeviceTrack.providerQueue,
            contextUri: contextUri,
          ),
        ...contextTracks(window.upcoming),
        if (nextRound.isNotEmpty) ...[DeviceTrack.delimiter, ...nextRound],
      ].take(DevicePlayerState.maxNext).toList(),
      playing: playback.isPlaybackActive,
      buffering: playback.isBuffering,
      positionMs: playback.position.inMilliseconds,
      durationMs: playback.duration.inMilliseconds,
      shuffle: playback.shuffle,
      repeatContext: _repeatContext,
      repeatTrack: repeat == SpotifyRepeatMode.track,
    );
  }

  static DeviceTrack? _reported(
    QueueItem item, {
    required String provider,
    required String contextUri,
  }) {
    final uri = _uriOf(item.track);
    if (uri == null) return null;
    final queued = provider == DeviceTrack.providerQueue;
    return DeviceTrack(
      uri: uri,
      uid: '${queued ? 'q' : 'c'}${item.uid}',
      provider: provider,
      metadata: {
        'context_uri': contextUri,
        'entity_uri': contextUri,
        if (queued) 'is_queued': 'true',
      },
    );
  }

  static String? _uriOf(SpotifyTrack track) {
    final uri = track.uri.isNotEmpty
        ? track.uri
        : (track.id.isEmpty ? '' : 'spotify:track:${track.id}');
    return _isPlayable(uri) ? uri : null;
  }

  static bool _isPlayable(String uri) =>
      uri.startsWith('spotify:track:') || uri.startsWith('spotify:episode:');

  /// Other devices need a context they can open. Lists without one (search
  /// results, …) are reported as the track itself.
  String _contextUriOf(PlaybackContext context, String trackUri) {
    final uri = context.uri;
    if (uri == 'spotify:collection:tracks') {
      final user = username();
      return user.isEmpty ? trackUri : 'spotify:user:$user:collection';
    }
    final opens =
        uri.endsWith(':collection') ||
        const [
          'spotify:playlist:',
          'spotify:album:',
          'spotify:artist:',
          'spotify:show:',
        ].any(uri.startsWith);
    return opens ? uri : trackUri;
  }

  // ---------------------------------------------------------------------------
  // Commands -> local player
  // ---------------------------------------------------------------------------

  @override
  bool handle(PlayerCommand command) {
    switch (command) {
      case PlayCommand():
        unawaited(_run(() => _play(command)));
        return true;
      case TransferCommand():
        if (command.current == null &&
            command.context.isPlaceholder &&
            command.context.tracks.isEmpty) {
          return false;
        }
        unawaited(_run(() => _transfer(command)));
        return true;
      case AddToQueueCommand(:final track):
        if (!_isPlayable(track.uri)) return false;
        playback.addToQueue(_stub(track.uri));
        unawaited(_fillTrackInfo());
        return true;
      case SetQueueCommand():
        _setQueue(command);
        return true;
      case OptionsCommand():
        _applyOptions(command);
        return true;
      case _ when playback.currentTrack == null:
        return false;
      case PauseCommand():
        ++_generation;
        unawaited(_run(playback.pause));
      case ResumeCommand():
        unawaited(_run(playback.resume));
      case SeekCommand(:final positionMs):
        unawaited(
          _run(() => playback.seekTo(Duration(milliseconds: positionMs))),
        );
      case SkipPreviousCommand():
        unawaited(_run(playback.previousTrack));
      case SkipNextCommand(:final track):
        unawaited(_run(() => _skipNext(track)));
    }
    return true;
  }

  static Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } catch (e) {
      debugPrint('[Device] 指令执行失败：$e');
    }
  }

  void _applyOptions(OptionsCommand options) {
    if (options.shuffle case final shuffle?) playback.setShuffle(shuffle);
    if (options.repeatContext == null && options.repeatTrack == null) return;
    final track =
        options.repeatTrack ?? playback.repeatMode == SpotifyRepeatMode.track;
    _repeatContext = options.repeatContext ?? _repeatContext;
    playback.setRepeatMode(
      track
          ? SpotifyRepeatMode.track
          : _repeatContext
          ? SpotifyRepeatMode.context
          : SpotifyRepeatMode.off,
    );
  }

  Future<void> _skipNext(DeviceTrack? target) {
    if (target == null) return playback.nextTrack();
    final window = playback.queueWindow(
      before: 0,
      after: DevicePlayerState.maxNext,
    );
    int indexIn(List<QueueItem> items, String prefix) {
      final byUid = items.indexWhere((i) => '$prefix${i.uid}' == target.uid);
      return byUid >= 0 || target.uid.isNotEmpty && _isOwnUid(target.uid)
          ? byUid
          : items.indexWhere((i) => _uriOf(i.track) == target.uri);
    }

    final queued = indexIn(window.queued, 'q');
    if (queued >= 0) return playback.playFromUserQueue(queued);
    final upcoming = indexIn(window.upcoming, 'c');
    if (upcoming >= 0) return playback.playFromUpNext(upcoming);
    return playback.nextTrack();
  }

  static final RegExp _ownUid = RegExp(r'^([qc])(\d+)$');
  static bool _isOwnUid(String uid) => _ownUid.hasMatch(uid);

  void _setQueue(SetQueueCommand command) {
    final window = playback.queueWindow(
      before: 0,
      after: DevicePlayerState.maxNext,
    );
    final known = {
      for (final i in window.queued) 'q${i.uid}': i,
      for (final i in window.upcoming) 'c${i.uid}': i,
    };
    final queued = <({int? uid, SpotifyTrack track})>[];
    final upcoming = <({int? uid, SpotifyTrack track})>[];
    for (final track in command.next) {
      // What follows is the repeating context's next round
      if (track.uri == DeviceTrack.delimiterUri) break;
      if (!_isPlayable(track.uri)) continue;
      final item = known[track.uid];
      final same = item != null && _uriOf(item.track) == track.uri;
      final entry = same
          ? (uid: item.uid as int?, track: item.track)
          : (uid: null, track: _stub(track.uri));
      final fromQueue =
          track.provider == DeviceTrack.providerQueue ||
          track.metadata['is_queued'] == 'true';
      // An entry can't move between the two lists and keep its identity
      final keepsUid = same && track.uid.startsWith(fromQueue ? 'q' : 'c');
      (fromQueue ? queued : upcoming).add(
        keepsUid ? entry : (uid: null, track: entry.track),
      );
    }
    playback.editQueue(
      queued: queued,
      upcoming: upcoming,
      replacedQueued: window.queued.length,
      replacedUpcoming: window.upcoming.length,
    );
    unawaited(_fillTrackInfo());
  }

  Future<void> _play(PlayCommand command) async {
    final generation = ++_generation;
    var context = await _contextOf(command.context, command.startUri);
    if (_isStale(generation) || context.tracks.isEmpty) return;
    final shuffle = command.options.shuffle ?? playback.shuffle;
    Map<String, SpotifyTrack>? preResolved;
    if (command.context.tracks.isEmpty &&
        !shuffle &&
        command.context.sortingCriteria.isNotEmpty) {
      final sort = TrackSort.fromSpotifyCriteria(
        command.context.sortingCriteria,
      );
      if (sort != null && context.tracks.length <= _maxSortTracks) {
        final sorted = await _sortResolvedContext(generation, context, sort);
        if (_isStale(generation)) return;
        if (sorted != null) {
          context = sorted.context;
          preResolved = sorted.known;
        }
      }
    }
    final tracks = context.tracks;
    var index = command.startUid.isEmpty
        ? -1
        : tracks.indexWhere((t) => t.uid == command.startUid);
    if (index < 0 && command.startUri.isNotEmpty) {
      final hint = command.startIndex ?? -1;
      index =
          hint >= 0 &&
              hint < tracks.length &&
              tracks[hint].uri == command.startUri
          ? hint
          : tracks.indexWhere((t) => t.uri == command.startUri);
    } else if (index < 0) {
      index = command.startIndex ?? -1;
    }
    if (index < 0 || index >= tracks.length) {
      index = shuffle ? _random.nextInt(tracks.length) : 0;
    }
    await _start(
      generation,
      context,
      index,
      options: command.options,
      position: Duration(milliseconds: command.positionMs),
      paused: command.paused,
      preResolved: preResolved,
    );
  }

  static const int _maxSortTracks = 500;

  Future<({ResolvedContext context, Map<String, SpotifyTrack> known})?>
  _sortResolvedContext(
    int generation,
    ResolvedContext context,
    TrackSort sort,
  ) async {
    final uris = [for (final t in context.tracks) t.uri];
    final known = <String, SpotifyTrack>{};
    for (var offset = 0; offset < uris.length; offset += _batch) {
      if (_isStale(generation)) return null;
      final batch = uris
          .skip(offset)
          .take(_batch)
          .where((u) => !known.containsKey(u))
          .toList();
      if (batch.isEmpty) continue;
      final found = await resolveTracks(batch)
          .timeout(_firstBatchTimeout, onTimeout: () => const [])
          .catchError((Object _) => const <SpotifyTrack>[]);
      for (final t in found) {
        known[t.uri] = t;
      }
    }
    if (_isStale(generation) || known.isEmpty) return null;
    final meta = [for (final t in context.tracks) known[t.uri] ?? _stub(t.uri)];
    final order = sort.sortIndices(meta);
    return (
      context: ResolvedContext(
        uri: context.uri,
        name: context.name,
        tracks: [for (final i in order) context.tracks[i]],
      ),
      known: known,
    );
  }

  Future<void> _transfer(TransferCommand command) async {
    final generation = ++_generation;
    final current = command.current;
    var context = await _contextOf(command.context, current?.uri ?? '');
    if (_isStale(generation) || context.tracks.isEmpty) return;
    final tracks = context.tracks;
    var index = command.contextUid.isEmpty
        ? -1
        : tracks.indexWhere((t) => t.uid == command.contextUid);
    if (current != null) {
      if (command.currentFromQueue) {
        // A queued track is playing: the context goes on after the entry it
        // was at
        context = ResolvedContext(
          uri: context.uri,
          name: context.name,
          tracks: [
            ...tracks.take(index + 1),
            current,
            ...tracks.skip(index + 1),
          ],
        );
        index++;
      } else if (index < 0 || tracks[index].uri != current.uri) {
        index = tracks.indexWhere((t) => t.uri == current.uri);
        if (index < 0) {
          context = ResolvedContext(
            uri: context.uri,
            name: context.name,
            tracks: [current, ...tracks],
          );
        }
      }
    }
    await _start(
      generation,
      context,
      max(index, 0),
      options: command.options,
      position: Duration(milliseconds: command.positionAt(_nowMs())),
      paused: command.paused,
      queue: command.queue,
    );
  }

  bool _isStale(int generation) => _disposed || generation != _generation;

  /// The tracks to play for [context]; falls back to just [startUri] when the
  /// context can't be looked up.
  Future<ResolvedContext> _contextOf(
    CommandContext context,
    String startUri,
  ) async {
    // Autoplay stations name the context they grew from
    final uri = context.uri.replaceFirst('spotify:station:', 'spotify:');
    final sent = [
      for (final t in context.tracks)
        if (_isPlayable(t.uri)) t,
    ];
    if (sent.isNotEmpty) {
      return ResolvedContext(
        uri: context.isPlaceholder ? '' : uri,
        tracks: sent,
      );
    }
    if (!context.isPlaceholder && !_isPlayable(uri)) {
      try {
        final resolved = await _contexts.resolve(uri);
        if (resolved.tracks.isNotEmpty) return resolved;
      } catch (e) {
        debugPrint('[Device] 取播放列表失败，只放当前这首：$e');
      }
    }
    final single = _isPlayable(startUri)
        ? startUri
        : (_isPlayable(uri) ? uri : '');
    return ResolvedContext(
      uri: context.isPlaceholder ? single : uri,
      tracks: [if (single.isNotEmpty) DeviceTrack(uri: single)],
    );
  }

  Future<void> _start(
    int generation,
    ResolvedContext context,
    int index, {
    required OptionsCommand options,
    required Duration position,
    required bool paused,
    List<DeviceTrack>? queue,
    Map<String, SpotifyTrack>? preResolved,
  }) async {
    _unknown.clear();
    // Names and covers of what plays now and next, so the player does not
    // start out blank
    final uris = [for (final t in context.tracks) t.uri];
    final known = preResolved != null
        ? Map<String, SpotifyTrack>.of(preResolved)
        : await resolveTracks({...uris.skip(index).take(_batch)}.toList())
              .timeout(_firstBatchTimeout, onTimeout: () => const [])
              .then(
                (tracks) => {for (final t in tracks) t.uri: t},
                onError: (Object _) => <String, SpotifyTrack>{},
              );
    if (_isStale(generation)) return;
    // A song may be in the list twice: the player tells the two apart by object
    final tracks = [
      for (final uri in uris) known[uri]?.copyWith() ?? _stub(uri),
    ];
    if (options.shuffle case final shuffle?) playback.setShuffle(shuffle);
    final started = playback.playLocal(
      tracks[index],
      contextQueue: tracks,
      context: PlaybackContext.fromUri(context.uri, name: context.name),
      startAt: position,
      paused: paused,
    );
    // Only now: switching contexts puts the default repeat mode in place.
    // Sync _repeatContext with the new context's mode so a subsequent
    // repeat_track=false cannot resurrect the previous context's flag.
    _repeatContext = playback.repeatMode == SpotifyRepeatMode.context;
    _applyOptions(
      OptionsCommand(
        repeatContext: options.repeatContext,
        repeatTrack: options.repeatTrack,
      ),
    );
    if (queue != null) {
      playback.editQueue(
        queued: [
          for (final t in queue)
            if (_isPlayable(t.uri)) (uid: null, track: _stub(t.uri)),
        ],
        upcoming: const [],
        replacedQueued: 1 << 30,
        replacedUpcoming: 0,
      );
    }
    _ahead = {...uris.skip(index), ...uris.take(index)}
        .where((uri) => !known.containsKey(uri))
        .take(_batch * _batchesAhead)
        .toList();
    unawaited(_fillTrackInfo());
    await started;
  }

  static SpotifyTrack _stub(String uri) =>
      SpotifyTrack(id: uri.split(':').last, name: '', uri: uri);

  /// Looks up entries that only have a URI: what plays soon first, then the
  /// rest of the context.
  Future<void> _fillTrackInfo() async {
    if (_filling || _disposed) return;
    _filling = true;
    try {
      while (!_disposed) {
        final batch = _nextBatch();
        if (batch.isEmpty) return;
        List<SpotifyTrack> found;
        try {
          found = await resolveTracks(batch);
        } catch (_) {
          found = const [];
        }
        // Not asked for again until the next context
        _unknown.addAll(batch);
        if (_disposed) return;
        playback.fillTrackInfo(found);
      }
    } finally {
      _filling = false;
    }
  }

  List<String> _nextBatch() {
    final window = playback.queueWindow(
      before: DevicePlayerState.maxPrevious,
      after: DevicePlayerState.maxNext,
    );
    final current = playback.currentTrack;
    final near = {
      for (final track in [
        ?current,
        for (final i in window.queued) i.track,
        for (final i in window.upcoming) i.track,
        for (final i in window.previous) i.track,
      ])
        if (track.name.isEmpty && !_unknown.contains(track.uri)) track.uri,
    };
    if (near.isNotEmpty) return near.take(_batch).toList();
    _ahead = [
      for (final uri in _ahead)
        if (!_unknown.contains(uri)) uri,
    ];
    return _ahead.take(_batch).toList();
  }
}
