import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../core/platform/flutify_platform.dart';
import '../../core/utils/local_device_name.dart';
import '../../models/playback_context.dart';
import '../../models/playback_state.dart';
import '../../models/track.dart';
import '../../providers/connect_provider.dart';
import '../../providers/playback_provider.dart';
import '../../providers/preferences_provider.dart';
import '../../services/auth/session_http_client.dart';
import '../../services/auth/spotify_auth_service.dart';
import '../../services/auth/web_token_service.dart';
import '../../services/connect/connect_play_request.dart';
import '../../services/connect/connect_service.dart';
import '../../services/connect/device/connect_state_device.dart';
import '../../services/connect/device/device_player_state.dart';
import '../../services/connect/device/playback_device_host.dart';
import '../../services/connect/receiver/connect_receiver.dart';
import '../../services/connect/receiver/playback_receiver_host.dart';
import '../../services/connect/receiver/receiver_queue_sync.dart';
import '../../services/network/http2_client.dart';
import '../../services/spotify_api_service.dart';
import '../../services/storage/auth_session_store.dart';
import '../../ui/shell/desktop/desktop_window.dart';

/// Routes "play this" requests from the local player through Spotify Connect.
///
/// Installed as [PlaybackProvider.remotePlay]. When another device is in
/// control, the request is sent to that device. Otherwise it is sent to this
/// app's own Connect receiver, so the Spotify server knows what plays here and
/// other devices can follow. Returns false when the request should be played
/// locally instead.
class ConnectRemotePlay {
  ConnectRemotePlay({
    required this.connect,
    required this.playback,
    required this.auth,
    required this.preferences,
  });

  final ConnectProvider connect;
  final PlaybackProvider playback;
  final SpotifyAuthService auth;
  final PreferencesProvider preferences;

  /// The local receiver host, once the receiver has been started.
  PlaybackReceiverHost? receiverHost;

  Future<bool> call(
    PlaybackContext context,
    List<SpotifyTrack> tracks,
    SpotifyTrack? start,
  ) async {
    final remote = connect.controlsRemote(
      localPlaying: playback.isPlaying,
      localHasTrack: playback.currentTrack != null,
    );
    debugPrint(
      '[Connect] 点歌：request=${remote ? 'remote' : 'ok'} '
      'active=${connect.activeDevice?.name} '
      'localPlaying=${playback.isPlaying} '
      'receiverOnline=${connect.receiverOnline}',
    );
    // A Desktop session keeps the queue on this device and reports it itself
    // (see [startConnectDevice]): just play
    if (!remote && auth.isDesktopSession) return false;
    if (!remote && !connect.receiverOnline) {
      debugPrint(
        '[Connect] 本机播放端不在设备列表（${connect.receiverDeviceId}），列表：'
        '${connect.devices.map((d) => '${d.name}:${d.id}').join(', ')}',
      );
      return false;
    }
    // The server would push the song back over a connection that is gone, and
    // it would load for ever. Play it here; once the connection is back,
    // [PlaybackReceiverHost] tells the server what plays.
    if (!remote && (receiverHost?.receiver.isDeaf ?? false)) {
      debugPrint('[Connect] 本机播放端的连接还没恢复，先在本机播放');
      return false;
    }
    final request = ConnectPlayRequest.from(
      context: context,
      tracks: tracks,
      start: start,
      username: auth.username,
      shuffle: playback.shuffle,
    );
    if (request == null) return false;
    debugPrint(
      '[Connect] 点歌请求：context=${request.contextUri} '
      'track=${request.trackUri ?? '(从头)'} '
      'shuffle=${playback.shuffle} repeat=${playback.repeatMode.name}',
    );
    if (remote) return _playOnRemote(request);
    return _playOnReceiver(request, context, tracks, start);
  }

  Future<bool> _playOnRemote(ConnectPlayRequest request) async {
    try {
      await connect.play(request);
      return true;
    } on ConnectException catch (e) {
      debugPrint('[Connect] 远程播放失败，改在本机播放：$e');
      return false;
    }
  }

  Future<bool> _playOnReceiver(
    ConnectPlayRequest request,
    PlaybackContext context,
    List<SpotifyTrack> tracks,
    SpotifyTrack? start,
  ) async {
    final ticket = playback.prepareReceiverQueue(context, tracks, start);
    // While waiting for the server to push the new state back, keep the
    // automatic hand-over from re-sending the previous track over this request.
    final releaseHandOver = receiverHost?.holdHandOver();
    try {
      final repeat = preferences.prefs.defaultRepeatMode;
      await connect.playOnReceiver(
        request,
        repeatingContext: repeat != SpotifyRepeatMode.off,
        repeatingTrack: repeat == SpotifyRepeatMode.track,
        shufflingContext: playback.shuffle,
      );
      return true;
    } on ConnectException catch (e) {
      playback.cancelReceiverQueue(ticket);
      debugPrint('[Connect] 播放端启动失败，改在本机播放：$e');
      return false;
    } finally {
      releaseHandOver?.call();
    }
  }

  /// Installed as [PlaybackProvider.remoteReorder]: while this app plays as a
  /// Connect receiver, sends the list again in its new order, at the current
  /// song and position. The server answers with the track already playing, so
  /// only what comes next changes.
  Future<bool> reorder(
    PlaybackContext context,
    List<SpotifyTrack> tracks,
    SpotifyTrack current,
  ) async {
    final host = receiverHost;
    // The server does not drive this device: the local list is what counts
    if (host == null || !host.receiver.isActive) return true;
    // A shuffled queue does not follow the sort
    if (playback.shuffle) return false;
    // Without the sorted list the server opens the playlist itself, which a
    // song from "Add to queue" may not be in
    if (!context.reordered &&
        playback.displayContext.kind == PlaybackContextKind.queue) {
      return false;
    }
    final request = ConnectPlayRequest.from(
      context: context,
      tracks: tracks,
      start: current,
      username: auth.username,
    );
    if (request == null) return false;
    debugPrint('[Connect] 换了排序，按新顺序重发：context=${request.contextUri}');
    final repeat = playback.repeatMode;
    final releaseHandOver = host.holdHandOver();
    try {
      await connect.playOnReceiver(
        request,
        seekToMs: playback.position.inMilliseconds,
        paused: !playback.isPlaybackActive,
        repeatingContext: repeat != SpotifyRepeatMode.off,
        repeatingTrack: repeat == SpotifyRepeatMode.track,
        shufflingContext: false,
      );
      return true;
    } on ConnectException catch (e) {
      debugPrint('[Connect] 换排序没有送到，播放顺序不变：$e');
      return false;
    } finally {
      releaseHandOver();
    }
  }
}

/// The name other devices show for this one.
String _deviceName(PreferencesProvider preferences) {
  final name = preferences.prefs.connectDeviceName;
  if (name.isNotEmpty) return name;
  return cachedLocalDeviceName.isNotEmpty
      ? cachedLocalDeviceName
      : ConnectReceiver.defaultDeviceName;
}

/// Registers this app as a Spotify Connect device in a Desktop session.
///
/// Web sessions use [startConnectReceiver] instead: Spotify only takes web
/// tokens there and only desktop tokens here. Which of the two runs follows
/// the current sign-in.
void startConnectDevice({
  required ConnectProvider connect,
  required PlaybackProvider playback,
  required PreferencesProvider preferences,
  required AuthSessionStore sessionStore,
  required SpotifyApiService api,
}) {
  String nameOf() => _deviceName(preferences);
  final host = PlaybackDeviceHost(
    playback,
    resolveTracks: api.getTracksByUris,
    username: () => sessionStore.username,
  );
  final device = ConnectStateDevice(
    host: host,
    describe: () => DeviceDescription(
      id: sessionStore.deviceId,
      name: nameOf(),
      mobile: FlutifyPlatform.isMobile,
    ),
    client: SessionHttpClient(sessionStore, appHttpClient()),
    headers: api.sessionHeaders,
  );
  host.device = device;

  var name = nameOf();
  var wanted = false;
  Future<void> changing = Future.value();
  void apply() {
    final desktop = sessionStore.isDesktopSession;
    connect.receiverDeviceId = desktop
        ? sessionStore.deviceId
        : sessionStore.receiverDeviceId;
    final want =
        desktop &&
        sessionStore.deviceId.isNotEmpty &&
        preferences.prefs.connectEnabled;
    final renamed = nameOf() != name;
    name = nameOf();
    if (want == wanted && !(want && renamed)) return;
    wanted = want;
    // One change at a time, each ending in what is wanted by then
    changing = changing.then((_) async {
      if (device.isRunning) await device.stop();
      if (wanted) unawaited(device.start());
    });
  }

  preferences.addListener(apply);
  connect.onSessionChanged = apply;
  sessionStore.sessionInvalidated.addListener(apply);
  apply();
  DesktopWindow.addBeforeCloseHook(
    device.stop,
    timeout: const Duration(seconds: 3),
  );
}

/// Registers this app as a Spotify Connect receiver and keeps it in sync with
/// the local player.
///
/// Returns null when there is no web token service (tests, mock mode), in
/// which case no receiver runs.
PlaybackReceiverHost? startConnectReceiver({
  required ConnectProvider connect,
  required PlaybackProvider playback,
  required PreferencesProvider preferences,
  required WebTokenService? tokens,
  required AuthSessionStore sessionStore,
  required SpotifyAuthService auth,
  required SpotifyApiService api,
}) {
  if (tokens == null) return null;
  final deviceId = sessionStore.receiverDeviceId;
  final host = PlaybackReceiverHost(playback);
  String nameOf() => _deviceName(preferences);

  final receiver = ConnectReceiver(
    host: host,
    deviceName: nameOf,
    client: SessionHttpClient(sessionStore, appHttpClient()),
    webToken: tokens.ensureWebAccessToken,
    deviceId: deviceId,
  );
  host.receiver = receiver;
  connect.receiverDeviceId = deviceId;

  /// Hands the local track over to the receiver, so the Spotify server (and
  /// every other device) sees it as playing here.
  Future<bool> handOver(int positionMs, {bool paused = false}) async {
    // In a Desktop session [startConnectDevice] reports what plays here, and
    // [ConnectProvider.playOnReceiver] reaches that device: the song would come
    // back as a play command, start over and be handed over again, for ever.
    if (auth.isDesktopSession) return false;
    final current = playback.currentTrack;
    if (current == null || !connect.receiverOnline) return false;
    var context = playback.playbackContext;
    final clusterContext = connect.player.contextUri;
    if (context.uri.isEmpty &&
        clusterContext.isNotEmpty &&
        receiver.hasTrack(current.uri)) {
      context = connect.playerContext;
    }
    final request = ConnectPlayRequest.from(
      context: context,
      tracks: [current, for (final e in playback.upNext) e.track],
      start: current,
      username: auth.username,
    );
    if (request == null) return false;
    debugPrint(
      '[Receiver] 交接给 Connect：${current.name} @${positionMs}ms paused=$paused',
    );
    final repeat = playback.repeatMode;
    try {
      await connect.playOnReceiver(
        request,
        seekToMs: positionMs,
        paused: paused,
        repeatingContext: repeat != SpotifyRepeatMode.off,
        repeatingTrack: repeat == SpotifyRepeatMode.track,
        shufflingContext: playback.shuffle,
      );
      return true;
    } catch (e) {
      debugPrint('[Receiver] 交接失败：$e');
      return false;
    }
  }

  host.handOver = handOver;
  void adoptClusterContext() {
    if (!receiver.isActive || connect.cluster.activeDeviceId != deviceId) {
      return;
    }
    final current = playback.currentTrack;
    // The cluster snapshot must describe exactly the track playing here: a
    // late snapshot from before a track change (previous track plus old
    // context) must not overwrite the new context.
    if (current == null ||
        !receiver.hasTrack(current.uri) ||
        connect.player.trackUri != current.uri) {
      return;
    }
    // For queued tracks and autoplay, trust the cluster's idea of where this
    // track came from (the local window cannot tell them apart).
    playback.adoptReceiverContext(
      connect.playerContext,
      fromQueue: connect.player.isFromQueue,
    );
  }

  connect.addListener(adoptClusterContext);
  // While playing here, fill in and correct the local queue from the full
  // queue in the cluster (issue #130).
  final queueSync = ReceiverQueueSync(
    playback: playback,
    isActive: () => receiver.isActive,
    refreshState: receiver.refreshState,
    resolveTracks: api.getTracksByUris,
  );
  connect.addListener(() => queueSync.onCluster(connect.cluster, deviceId));
  playback.addListener(queueSync.sync);
  // A cluster push may arrive before the local player switches to that track
  // (and be rejected above), so check again after every local track change.
  String? lastTrackUri;
  playback.addListener(() {
    final uri = playback.currentTrack?.uri;
    if (uri == lastTrackUri) return;
    lastTrackUri = uri;
    adoptClusterContext();
  });
  playback.receiverContext = (trackUri) =>
      receiver.isActive &&
          connect.cluster.activeDeviceId == deviceId &&
          connect.player.trackUri == trackUri
      ? connect.playerContext
      : PlaybackContext.none;
  host.onLocalOptions = ({shuffle, repeatContext, repeatTrack}) =>
      connect.setReceiverOptions(
        shuffle: shuffle,
        repeatContext: repeatContext,
        repeatTrack: repeatTrack,
      );

  var launchSynced = false;
  receiver.onRegistered = () async {
    try {
      await connect.refresh();
    } on ConnectException catch (_) {}
    host.onReceiverRegistered();
    if (launchSynced || !preferences.prefs.connectReportOnLaunch) return;
    launchSynced = true;
    for (var i = 0; i < 20 && !connect.receiverOnline; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    final remoteAudible =
        connect.activeDevice != null && connect.player.isAudible;
    // The user already picked something while we waited (and it is on its way
    // through Connect): do not hand the previous session's track to the server.
    if (playback.isPlaying ||
        receiver.isActive ||
        remoteAudible ||
        host.handOverHeld) {
      return;
    }
    await handOver(playback.position.inMilliseconds, paused: true);
  };

  var running = false;
  var name = nameOf();
  void apply() {
    final want = tokens.hasSpDc && preferences.prefs.connectEnabled;
    if (running && want && nameOf() != name) {
      name = nameOf();
      unawaited(receiver.stop().then((_) => receiver.start()));
      return;
    }
    name = nameOf();
    if (want == running) return;
    running = want;
    unawaited(want ? receiver.start() : receiver.stop());
  }

  preferences.addListener(apply);
  tokens.sessionInvalidated.addListener(() {
    receiver.invalidateSession();
    apply();
  });
  apply();
  DesktopWindow.addBeforeCloseHook(
    receiver.stop,
    timeout: const Duration(seconds: 3),
  );
  return host;
}
