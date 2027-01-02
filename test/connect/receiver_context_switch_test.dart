import 'dart:async';
import 'dart:convert';

import 'package:flutify_app/app/wiring/connect_wiring.dart';
import 'package:flutify_app/models/playback_context.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/connect_provider.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/providers/preferences_provider.dart';
import 'package:flutify_app/services/auth/spotify_auth_service.dart';
import 'package:flutify_app/services/connect/connect_play_request.dart';
import 'package:flutify_app/services/connect/connect_service.dart';
import 'package:flutify_app/services/connect/dealer_client.dart';
import 'package:flutify_app/services/connect/receiver/connect_receiver.dart';
import 'package:flutify_app/services/connect/receiver/playback_receiver_host.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_dealer.dart';
import '../fakes/fake_track_audio_source.dart';

Map<String, Object?> machine(List<String> ids) => {
  'state_machine_id': ids.join('-'),
  'tracks': [
    for (final id in ids)
      {
        'metadata': {
          'uri': 'spotify:track:$id',
          'name': id,
          'duration': 180000,
        },
      },
  ],
  'states': [
    for (var i = 0; i < ids.length; i++)
      {
        'state_id': ids[i],
        'track': i,
        'transitions': {
          if (i + 1 < ids.length) 'advance': {'state_index': i + 1},
          if (i + 1 < ids.length) 'skip_next': {'state_index': i + 1},
          if (i > 0) 'skip_prev': {'state_index': i - 1},
        },
      },
  ],
};

/// Records what is sent to this device's receiver.
class _SentConnect extends ConnectProvider {
  _SentConnect()
    : super(null, available: () => true, resolveTrack: (_) async => null);

  final List<ConnectPlayRequest> requests = [];
  final List<({int? seekToMs, bool paused})> positions = [];
  bool fail = false;

  /// What the server says, which can be wrong for a while.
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
    if (fail) throw const ConnectException(500, 'synthetic failure');
    requests.add(request);
    positions.add((seekToMs: seekToMs, paused: paused));
  }
}

void main() {
  late StorageService storage;
  late PlaybackProvider playback;
  late PlaybackReceiverHost host;
  late ConnectReceiver receiver;
  late DealerClient dealer;
  late FakeDealerServer server;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    storage = await StorageService.init();
    playback = PlaybackProvider(
      FakeAudioPlayerService(),
      storage.playback,
      audioLoader: FakeTrackAudioSource(),
    );
    host = PlaybackReceiverHost(
      playback,
      handoverRetryDelay: const Duration(milliseconds: 5),
    );
    server = FakeDealerServer();
    final client = MockClient((r) async {
      if (r.url.host == 'clienttoken.spotify.com') {
        return http.Response(
          jsonEncode({
            'granted_token': {'token': 't'},
          }),
          200,
        );
      }
      if (r.method == 'POST') {
        return http.Response('{"initial_seq_num":0}', 200);
      }
      if (r.method == 'PUT') return http.Response('', 204);
      return http.Response('{}', 200);
    });
    dealer = DealerClient(
      client: client,
      headers: () async => {'Authorization': 'Bearer test'},
      connector: server.connect,
      initialBackoff: const Duration(milliseconds: 5),
      maxBackoff: const Duration(milliseconds: 10),
    );
    receiver = ConnectReceiver(
      host: host,
      deviceName: () => 'Test',
      client: client,
      webToken: () async => 'test',
      deviceId: 'test',
      dealer: dealer,
      registerRetryDelay: const Duration(milliseconds: 5),
    );
    host.receiver = receiver;
    final registered = Completer<void>();
    receiver.onRegistered = () {
      if (!registered.isCompleted) registered.complete();
    };
    await receiver.start();
    await registered.future;
  });

  tearDown(() async {
    await receiver.stop();
    host.dispose();
    playback.dispose();
    await dealer.dispose();
  });

  void replace(List<String> ids) =>
      server.channels.last.pushJson('hm://track-playback/v1/command', {
        'type': 'replace_state',
        'state_machine': machine(ids),
        'state_ref': {'state_index': 0, 'paused': false},
      });

  Future<void> settle(bool Function() ok) async {
    try {
      await until(ok, timeout: const Duration(seconds: 2));
    } catch (_) {}
  }

  SpotifyTrack t(String id) =>
      SpotifyTrack(id: id, uri: 'spotify:track:$id', name: id);

  Future<void> tap(String ctxName, List<String> list, String start) async {
    final ctx = PlaybackContext.playlist(
      ctxName,
      uri: 'spotify:playlist:$ctxName',
    );
    final tracks = [for (final id in list) t(id)];
    playback.prepareReceiverQueue(ctx, tracks, t(start));
    final i = list.indexOf(start);
    replace(list.sublist(i, (i + 3).clamp(0, list.length)));
    await settle(
      () =>
          playback.currentTrack?.id == start &&
          playback.playbackContext.name == ctxName,
    );
  }

  test('A → 点 B 里的另一首', () async {
    await tap('A', ['a1', 'a2', 'a3', 'a4'], 'a1');
    expect(playback.playbackContext.name, 'A');
    await tap('B', ['b1', 'b2', 'b3', 'b4'], 'b2');
    expect(playback.playbackContext.name, 'B');
  });

  test('A → 点 B 里一首 A 也有的歌（当前不是它）', () async {
    await tap('A', ['a1', 'x', 'a3', 'a4'], 'a1');
    await tap('B', ['b1', 'x', 'b3'], 'x');
    expect(playback.playbackContext.name, 'B');
  });

  test('A → 点 B 里正好是当前在放的那首', () async {
    await tap('A', ['a1', 'x', 'a3'], 'x');
    await tap('B', ['b1', 'x', 'b3'], 'x');
    expect(playback.playbackContext.name, 'B');
  });

  test('点 B 之后迟到的旧集群推送（context_uri 仍是 A）不把顶栏改回 A', () async {
    await tap('A', ['a1', 'x', 'a3'], 'a1');
    await tap('B', ['b1', 'x', 'b3'], 'x');
    expect(playback.playbackContext.name, 'B');
    // Simulates flutify_app's cluster listener: adopt the cluster context when
    // the current track is in the state machine
    if (receiver.hasTrack(playback.currentTrack!.uri)) {
      playback.adoptReceiverContext(
        PlaybackContext.fromUri('spotify:playlist:A', name: 'A'),
      );
    }
    expect(playback.playbackContext.name, 'B');
  });

  test('确认新上下文后，别的设备再换到 C 仍会采用', () async {
    await tap('A', ['a1', 'x', 'a3'], 'a1');
    await tap('B', ['b1', 'x', 'b3'], 'x');
    // Server confirms B
    playback.adoptReceiverContext(
      PlaybackContext.fromUri('spotify:playlist:B'),
    );
    // Another device switches to C (not through this device's play entry
    // point); the server pushes C's window and cluster context
    replace(['c1', 'c2']);
    await settle(() => playback.currentTrack?.id == 'c1');
    playback.adoptReceiverContext(
      PlaybackContext.fromUri('spotify:playlist:C', name: 'C'),
    );
    expect(playback.playbackContext.name, 'C');
    // Switching back to A later is adopted as usual (the URI being left was
    // cleared when B was confirmed)
    playback.adoptReceiverContext(
      PlaybackContext.fromUri('spotify:playlist:A', name: 'A'),
    );
    expect(playback.playbackContext.name, 'A');
  });

  test('B 里接着切下一首 / 自动播完，顶栏不变', () async {
    await tap('B', ['b1', 'b2', 'b3', 'b4'], 'b1');
    await playback.nextTrack();
    await settle(() => playback.currentTrack?.id == 'b2');
    expect(playback.playbackContext.name, 'B');
    replace(['b3', 'b4']);
    await settle(() => playback.currentTrack?.id == 'b3');
    expect(playback.playbackContext.name, 'B');
  });

  test('点 B 后服务端还没确认，别的设备就把本机换回 A：照常采用 A', () async {
    await tap('A', ['a1', 'a2', 'a3'], 'a1');
    await tap('B', ['b1', 'b2', 'b3'], 'b1');
    expect(playback.playbackContext.name, 'B');
    // Another device switches back to A (not through this device's play entry
    // point); the server pushes A's window and cluster context
    replace(['a2', 'a3']);
    await settle(() => playback.currentTrack?.id == 'a2');
    playback.adoptReceiverContext(
      PlaybackContext.fromUri('spotify:playlist:A', name: 'A'),
    );
    expect(playback.playbackContext.name, 'A');
  });

  test('点 B 后远程把播放转走：之后再换回 A 照常采用', () async {
    await tap('A', ['a1', 'x', 'a3'], 'a1');
    await tap('B', ['b1', 'x', 'b3'], 'x');
    expect(playback.playbackContext.name, 'B');
    // Remote transfer away (replace_state without state_ref = stop)
    server.channels.last.pushJson('hm://track-playback/v1/command', {
      'type': 'replace_state',
      'state_machine': machine(['x']),
    });
    await settle(() => !receiver.isActive);
    expect(receiver.isActive, isFalse);
    // Later the server hands playback back to this device, and the cluster says
    // A (same track x)
    playback.adoptReceiverContext(
      PlaybackContext.fromUri('spotify:playlist:A', name: 'A'),
    );
    expect(playback.playbackContext.name, 'A');
  });

  group('sorting the playlist that plays here (issue #198)', () {
    late _SentConnect connect;
    late ConnectRemotePlay wiring;

    setUp(() {
      connect = _SentConnect();
      addTearDown(connect.dispose);
      final preferences = PreferencesProvider(storage.preferences);
      addTearDown(preferences.dispose);
      wiring = ConnectRemotePlay(
        connect: connect,
        playback: playback,
        auth: SpotifyAuthService(
          storage.auth,
          MockClient((_) async => http.Response('', 404)),
          (_, _) async => 'me',
        ),
        preferences: preferences,
      )..receiverHost = host;
      playback.remoteReorder = wiring.reorder;
    });

    List<String> next() => [for (final e in playback.upNext) e.track.id];
    PlaybackContext sorted(String name) => PlaybackContext.playlist(
      name,
      uri: 'spotify:playlist:$name',
    ).withReordered(true);

    test('sends the new order, and the server window then agrees', () async {
      await tap('A', ['a1', 'a2', 'a3', 'a4', 'a5'], 'a2');
      expect(next(), ['a3', 'a4', 'a5']);

      await playback.reorderContext([
        for (final id in ['a5', 'a2', 'a4', 'a1', 'a3']) t(id),
      ], sorted('A'));

      final request = connect.requests.single;
      expect(request.contextUri, 'spotify:playlist:A');
      expect(request.trackUri, 'spotify:track:a2');
      expect(request.trackIndex, 1);
      expect(request.trackUris, [
        for (final id in ['a5', 'a2', 'a4', 'a1', 'a3']) 'spotify:track:$id',
      ]);
      expect(connect.positions.single.seekToMs, isNotNull);
      expect(playback.currentTrack?.id, 'a2');
      expect(next(), ['a4', 'a1', 'a3']);

      // The server answers with the same song and its new neighbours: the
      // rest of the list stays behind them
      replace(['a2', 'a4', 'a1']);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(playback.currentTrack?.id, 'a2');
      expect(next(), ['a4', 'a1', 'a3']);
    });

    test('plays here while the connection is down (issue #211)', () async {
      const context = PlaybackContext.playlist('A', uri: 'spotify:playlist:A');
      final list = [t('a1'), t('a2')];
      Future<bool> pick() => wiring.call(context, list, list.first);

      server.failConnect = true;
      server.channels.last.drop();
      await settle(() => receiver.isDeaf);
      expect(await pick(), isFalse);
      expect(connect.requests, isEmpty);

      server.failConnect = false;
      await settle(() => !receiver.isDeaf);
      expect(await pick(), isTrue);
      expect(connect.requests, hasLength(1));
    });

    test('keeps the server order when sending fails', () async {
      await tap('A', ['a1', 'a2', 'a3'], 'a1');
      connect.fail = true;
      await playback.reorderContext([
        for (final id in ['a1', 'a3', 'a2']) t(id),
      ], sorted('A'));
      expect(next(), ['a2', 'a3']);
    });

    test('sends nothing while the server does not drive this device', () async {
      final list = [
        for (final id in ['a1', 'a2', 'a3']) t(id),
      ];
      await playback.playLocal(
        list.first,
        contextQueue: list,
        context: const PlaybackContext.playlist('A', uri: 'spotify:playlist:A'),
        paused: true,
      );
      await playback.reorderContext([list[0], list[2], list[1]], sorted('A'));
      expect(connect.requests, isEmpty);
      expect(next(), ['a3', 'a2']);
    });
  });
}
