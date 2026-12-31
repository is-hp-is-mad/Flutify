import 'package:flutify_app/app/wiring/connect_wiring.dart';
import 'package:flutify_app/models/app_preferences.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/connect_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/auth/spotify_auth_service.dart';
import 'package:flutify_app/services/auth/web_token_service.dart';
import 'package:flutify_app/services/connect/connect_play_request.dart';
import 'package:flutify_app/services/connect/dealer_client.dart';
import 'package:flutify_app/services/connect/device/connect_state_device.dart';
import 'package:flutify_app/services/connect/device/device_player_state.dart';
import 'package:flutify_app/services/connect/device/playback_device_host.dart';
import 'package:flutify_app/services/connect/device/player_command.dart';
import 'package:flutify_app/services/spotify_api_service.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:just_audio/just_audio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_track_audio_source.dart';

/// Reports playing and paused like the real player.
class _AudiblePlayer extends FakeAudioPlayerService {
  void _emit(bool playing) =>
      stateController.add(PlayerState(playing, ProcessingState.ready));

  @override
  Future<void> play() async {
    await super.play();
    _emit(true);
  }

  @override
  Future<void> pause() async {
    await super.pause();
    _emit(false);
  }
}

/// Connect with this device in the account's device list. What is sent to this
/// device comes back to it as a play command, as the server does.
class _LoopbackConnect extends ConnectProvider {
  _LoopbackConnect()
    : super(null, available: () => true, resolveTrack: (_) async => null);

  void Function(PlayCommand command)? deliver;
  int sent = 0;

  @override
  bool get receiverOnline => true;

  @override
  Future<void> playOnReceiver(
    ConnectPlayRequest request, {
    int? seekToMs,
    bool paused = false,
    bool? repeatingContext,
    bool? repeatingTrack,
    bool? shufflingContext,
  }) async {
    sent++;
    await Future<void>.delayed(const Duration(milliseconds: 5));
    deliver?.call(_play(request.trackUri!, positionMs: seekToMs ?? 0));
  }
}

PlayCommand _play(String uri, {int positionMs = 0}) => PlayCommand(
  context: CommandContext(tracks: [DeviceTrack(uri: uri)]),
  startUri: uri,
  positionMs: positionMs,
);

void main() {
  late StorageService storage;
  late PlaybackProvider playback;
  late FakeTrackAudioSource source;
  late _LoopbackConnect connect;

  const desktopSession = {
    'sp_session_mode': 'desktop_api',
    'sp_desktop_session_refresh_token': 'refresh',
    'sp_desktop_session_dpop_pem': 'pem',
  };

  SpotifyTrack track(String id) =>
      SpotifyTrack(id: id, name: id, uri: 'spotify:track:$id');

  Future<void> start(Map<String, Object> session) async {
    SharedPreferences.setMockInitialValues(session);
    storage = await StorageService.init();
    source = FakeTrackAudioSource();
    playback = PlaybackProvider(
      _AudiblePlayer(),
      storage.playback,
      audioLoader: source,
    );
    // Registering needs the network; whether this device is listed comes from
    // [_LoopbackConnect]
    final preferences = PreferencesProvider(storage.preferences)
      ..update(const AppPreferences(connectEnabled: false));
    connect = _LoopbackConnect();
    final client = MockClient((_) async => http.Response('', 404));
    final receiverHost = startConnectReceiver(
      connect: connect,
      playback: playback,
      preferences: preferences,
      tokens: WebTokenService(storage.auth, client),
      sessionStore: storage.auth,
      auth: SpotifyAuthService(storage.auth, client),
      api: SpotifyApiService(storage.auth, client),
    )!;
    addTearDown(() {
      receiverHost.dispose();
      playback.dispose();
      connect.dispose();
    });
  }

  /// This device as a Desktop session registers it.
  PlaybackDeviceHost startDevice() {
    final client = MockClient((_) async => http.Response('', 404));
    Future<Map<String, String>> headers() async => const {};
    final host = PlaybackDeviceHost(
      playback,
      resolveTracks: (uris) async => [
        for (final uri in uris) track(uri.split(':').last),
      ],
      username: () => 'me',
    );
    host.device = ConnectStateDevice(
      host: host,
      describe: () =>
          const DeviceDescription(id: 'd', name: 'D', mobile: false),
      client: client,
      headers: headers,
      dealer: DealerClient(client: client, headers: headers),
    );
    connect.deliver = host.handle;
    addTearDown(() async {
      connect.deliver = null;
      host.dispose();
      await host.device.dispose();
    });
    return host;
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 200));

  test('Desktop 登录：从别的设备接过来的歌只装载一次，不会一直从头放', () async {
    await start(desktopSession);
    expect(storage.auth.isDesktopSession, isTrue);
    startDevice().handle(_play('spotify:track:a', positionMs: 94087));
    await settle();

    expect(playback.isPlaying, isTrue);
    expect(source.loaded, ['a']);
    expect(connect.sent, 0);
  });

  test('Desktop 登录：在本机点的歌也只装载一次', () async {
    await start(desktopSession);
    startDevice();
    await playback.playTrack(track('a'));
    await settle();

    expect(playback.isPlaying, isTrue);
    expect(source.loaded, ['a']);
    expect(connect.sent, 0);
  });

  test('Web 登录：本机放的歌照旧交给 Connect；运行中换成 Desktop 登录后不再交', () async {
    await start({'sp_dc': 'cookie'});
    await playback.playTrack(track('a'));
    await settle();
    expect(connect.sent, 1);

    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('sp_dc');
    for (final MapEntry(:key, :value) in desktopSession.entries) {
      await prefs.setString(key, value);
    }
    expect(storage.auth.isDesktopSession, isTrue);
    await playback.playTrack(track('b'));
    await settle();
    expect(connect.sent, 1);
  });
}
