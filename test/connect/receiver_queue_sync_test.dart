import 'dart:async';
import 'dart:convert';

import 'package:flutify_app/models/connect_cluster.dart';
import 'package:flutify_app/models/track.dart';
import 'package:flutify_app/providers/playback_provider.dart';
import 'package:flutify_app/services/connect/dealer_client.dart';
import 'package:flutify_app/services/connect/receiver/connect_receiver.dart';
import 'package:flutify_app/services/connect/receiver/playback_receiver_host.dart';
import 'package:flutify_app/services/connect/receiver/receiver_queue_sync.dart';
import 'package:flutify_app/services/storage_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../fakes/fake_audio_player_service.dart';
import '../fakes/fake_dealer.dart';
import '../fakes/fake_track_audio_source.dart';

Map<String, Object?> machine(List<String> ids, {String? id}) => {
  'state_machine_id': id ?? ids.join('-'),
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

ConnectCluster cluster(String current, List<String> next, {String rev = '1'}) =>
    ConnectCluster.fromJson({
      'active_device_id': 'test',
      'devices': {
        'test': {'name': 'Test', 'can_play': true},
      },
      'player_state': {
        'track': {'uri': 'spotify:track:$current'},
        'is_playing': true,
        'queue_revision': rev,
        'next_tracks': [
          for (final id in next)
            {'uri': 'spotify:track:$id', 'provider': 'queue'},
        ],
      },
    });

void main() {
  group('ConnectPlayerState.nextTrackUris', () {
    test('只取曲目，跳过分隔标记、广告和隐藏项', () {
      final state = ConnectPlayerState.fromJson({
        'queue_revision': 42,
        'next_tracks': [
          {'uri': 'spotify:track:q1', 'provider': 'queue'},
          {'uri': 'spotify:delimiter', 'provider': 'context'},
          {'uri': 'spotify:ad:x'},
          {
            'uri': 'spotify:track:hidden',
            'metadata': {'hidden': 'true'},
          },
          {'uri': 'spotify:episode:e1'},
          {'uri': 'spotify:track:c1', 'provider': 'context'},
          'junk',
        ],
      });
      expect(state.nextTrackUris, ['spotify:track:q1', 'spotify:track:c1']);
      expect(state.queueRevision, '42');
    });

    test('最多取 ${ConnectPlayerState.maxNextTracks} 首', () {
      final state = ConnectPlayerState.fromJson({
        'next_tracks': [
          for (var i = 0; i < 300; i++) {'uri': 'spotify:track:t$i'},
        ],
      });
      expect(state.nextTrackUris.length, ConnectPlayerState.maxNextTracks);
    });
  });

  group('ReceiverQueueSync', () {
    late PlaybackProvider playback;
    late PlaybackReceiverHost host;
    late ConnectReceiver receiver;
    late DealerClient dealer;
    late FakeDealerServer server;
    late ReceiverQueueSync sync;
    Map<String, Object?>? putResponse;
    final puts = <Map<String, dynamic>>[];
    final resolved = <List<String>>[];

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      puts.clear();
      resolved.clear();
      putResponse = null;
      playback = PlaybackProvider(
        FakeAudioPlayerService(),
        (await StorageService.init()).playback,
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
        if (r.method == 'PUT') {
          puts.add(jsonDecode(r.body) as Map<String, dynamic>);
          final res = putResponse;
          return res == null
              ? http.Response('', 204)
              : http.Response(jsonEncode(res), 200);
        }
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
      sync = ReceiverQueueSync(
        playback: playback,
        isActive: () => receiver.isActive,
        refreshState: receiver.refreshState,
        resolveTracks: (uris) async {
          resolved.add(uris);
          return [
            for (final uri in uris)
              SpotifyTrack(
                id: uri.split(':').last,
                uri: uri,
                name: 'resolved ${uri.split(':').last}',
              ),
          ];
        },
        refreshCooldown: Duration.zero,
      );
      playback.addListener(sync.sync);
      final registered = Completer<void>();
      receiver.onRegistered = () {
        if (!registered.isCompleted) registered.complete();
      };
      await receiver.start();
      await registered.future;
    });

    tearDown(() async {
      sync.dispose();
      await receiver.stop();
      host.dispose();
      playback.dispose();
      await dealer.dispose();
    });

    Future<void> replace(List<String> ids) async {
      server.channels.last.pushJson('hm://track-playback/v1/command', {
        'type': 'replace_state',
        'state_machine': machine(ids),
        'state_ref': {'state_index': 0, 'paused': false},
      });
      await until(() => playback.currentTrack?.id == ids.first);
    }

    List<String> upNext() => [for (final e in playback.upNext) e.track.id];

    Future<void> settle(bool Function() ok) async {
      try {
        await until(ok, timeout: const Duration(seconds: 2));
      } catch (_) {}
    }

    test('窗口只有下一首时，按集群队列补齐后面的曲目', () async {
      await replace(['a', 'b']);
      expect(upNext(), ['b']);
      sync.onCluster(cluster('a', ['b', 'c', 'd']), 'test');
      await settle(() => upNext().length == 3);
      expect(upNext(), ['b', 'c', 'd']);
      expect(resolved.single, ['spotify:track:c', 'spotify:track:d']);
      expect(playback.upNext.last.track.name, 'resolved d');
    });

    test('本机旧上下文多出来的尾部服务端不会放：按集群去掉', () async {
      await replace(['a', 'b']);
      playback.updateReceiverQueue([
        for (final id in ['a', 'b', 'r1', 'r2'])
          SpotifyTrack(id: id, uri: 'spotify:track:$id', name: id),
      ]);
      expect(upNext(), ['b', 'r1', 'r2']);
      sync.onCluster(cluster('a', ['b']), 'test');
      expect(upNext(), ['b']);
    });

    test('集群队列和状态机对不上：按状态机排，并请服务端刷新一次；刷新后接上完整队列', () async {
      await replace(['a', 'b']);
      final before = puts.length;
      // Another device added q as next via the Web API; the state machine is
      // still a → b
      putResponse = {
        'state_machine': machine(['a', 'q', 'b'], id: 'refreshed'),
        'updated_state_ref': {'state_index': 0, 'paused': false},
      };
      sync.onCluster(cluster('a', ['q', 'b', 'c']), 'test');
      await settle(() => upNext().length == 3);
      final refreshes = puts
          .skip(before)
          .where((p) => p['debug_source'] == 'ping')
          .toList();
      expect(refreshes, hasLength(1));
      expect(upNext(), ['q', 'b', 'c']);
      // The refreshed state machine is adopted: after a finishes this device goes
      // to q (it is in the state machine), without leaving Connect
      expect(receiver.window!.machine.id, 'refreshed');
    });

    test('同一份不一致的队列只请求刷新一次', () async {
      await replace(['a', 'b']);
      final before = puts.length;
      sync.onCluster(cluster('a', ['q', 'b']), 'test');
      sync.onCluster(cluster('a', ['q', 'b']), 'test');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(
        puts.skip(before).where((p) => p['debug_source'] == 'ping'),
        hasLength(1),
      );
      expect(upNext(), ['b']);
    });

    test('集群里的当前曲目不是本机在放的（迟到的旧快照）：不动列表', () async {
      await replace(['a', 'b']);
      sync.onCluster(cluster('z', ['x', 'y']), 'test');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(upNext(), ['b']);
      expect(resolved, isEmpty);
    });

    test('本机不是活动设备：不动列表', () async {
      await replace(['a', 'b']);
      sync.onCluster(cluster('a', ['b', 'c']), 'other');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(upNext(), ['b']);
    });

    test('服务端 ping 汇报本机实际进度，不是 0', () async {
      await replace(['a', 'b']);
      await playback.seekTo(const Duration(seconds: 42));
      final before = puts.length;
      server.channels.last.pushJson('hm://track-playback/v1/command', {
        'type': 'ping',
      });
      await settle(() => puts.length > before);
      final ping = puts
          .skip(before)
          .firstWhere((p) => p['debug_source'] == 'ping');
      expect((ping['sub_state'] as Map)['position'], greaterThan(0));
    });
  });
}
