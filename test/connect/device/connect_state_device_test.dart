import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutify_app/services/auth/proto_codec.dart';
import 'package:flutify_app/services/connect/dealer_client.dart';
import 'package:flutify_app/services/connect/device/connect_state_device.dart';
import 'package:flutify_app/services/connect/device/device_player_state.dart';
import 'package:flutify_app/services/connect/device/player_command.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import '../../fakes/fake_dealer.dart';

class _Host implements ConnectDeviceHost {
  @override
  DevicePlayerState state = const DevicePlayerState();
  @override
  double volume = 0.5;
  final List<PlayerCommand> commands = [];
  int deactivations = 0;
  bool accepts = true;

  @override
  bool handle(PlayerCommand command) {
    commands.add(command);
    return accepts;
  }

  @override
  void setVolume(double value) => volume = value;

  @override
  void deactivated() => deactivations++;
}

/// The first field [number] of a message.
ProtoField? _field(Uint8List data, int number) {
  ProtoField? found;
  ProtoReader(data).forEach((f) {
    if (f.number == number) found ??= f;
  });
  return found;
}

Uint8List _cluster(String active) =>
    (ProtoWriter()..string(2, active)).toBytes();

void main() {
  const id = 'device-1';
  late _Host host;
  late FakeDealerServer server;
  late List<http.Request> requests;
  late int status;
  late int now;
  late ConnectStateDevice device;

  DevicePlayerState playing({
    String uri = 'spotify:track:a',
    int positionMs = 0,
    bool playing = true,
  }) => DevicePlayerState(
    track: DeviceTrack(uri: uri, uid: 'c0'),
    contextUri: 'spotify:playlist:p',
    playing: playing,
    positionMs: positionMs,
    durationMs: 200000,
  );

  setUp(() {
    host = _Host();
    server = FakeDealerServer();
    requests = [];
    status = 200;
    now = 1000000;
    final client = MockClient((request) async {
      if (request.url.host.startsWith('apresolve')) {
        return http.Response('{"spclient":["spclient.test:443"]}', 200);
      }
      requests.add(request);
      return http.Response.bytes(_cluster(''), status);
    });
    device = ConnectStateDevice(
      host: host,
      describe: () =>
          const DeviceDescription(id: id, name: 'Test', mobile: false),
      client: client,
      headers: () async => {'Authorization': 'Bearer t'},
      dealer: DealerClient(
        client: client,
        headers: () async => {'Authorization': 'Bearer t'},
        connector: server.connect,
      ),
      updateDelay: const Duration(milliseconds: 5),
      volumeDelay: const Duration(milliseconds: 5),
      retryDelay: const Duration(milliseconds: 5),
      nowMs: () => now,
    );
    addTearDown(device.dispose);
  });

  List<http.Request> puts() => [
    for (final r in requests)
      if (r.method == 'PUT' && r.url.path.endsWith(id)) r,
  ];
  int reasonOf(http.Request r) => _field(r.bodyBytes, 5)!.varintValue;
  bool activeIn(http.Request r) => _field(r.bodyBytes, 4)?.varintValue == 1;
  Uint8List playerIn(http.Request r) =>
      _field(_field(r.bodyBytes, 2)!.bytesValue, 2)!.bytesValue;

  void pushCluster(String active) => server.channels.last.push(
    jsonEncode({
      'type': 'message',
      'uri': 'hm://connect-state/v1/cluster',
      'headers': <String, String>{},
      'payloads': [
        base64.encode((ProtoWriter()..bytes(1, _cluster(active))).toBytes()),
      ],
    }),
  );

  void pushCommand(Map<String, Object?> command, {String key = 'k'}) =>
      server.channels.last.push(
        jsonEncode({
          'type': 'request',
          'key': key,
          'message_ident': 'hm://connect-state/v1/player/command',
          'headers': {'Transfer-Encoding': 'gzip'},
          'payload': {
            'compressed': base64.encode(
              gzip.encode(
                utf8.encode(
                  jsonEncode({
                    'message_id': 7,
                    'sent_by_device_id': 'phone',
                    'command': command,
                  }),
                ),
              ),
            ),
          },
        }),
      );

  List<Object?> replies() => [
    for (final text in server.channels.last.sent)
      if (jsonDecode(text) case {'type': 'reply'} && final reply) reply,
  ];

  Future<void> register() async {
    await device.start();
    await until(() => device.isRegistered);
  }

  Future<void> settle() =>
      Future<void>.delayed(const Duration(milliseconds: 40));

  test('注册：带连接 id 上报设备，还不算在播', () async {
    await register();
    final put = puts().single;
    expect(put.url.host, 'spclient.test');
    expect(put.headers['X-Spotify-Connection-Id'], 'conn-id-1');
    expect(put.headers['Content-Type'], 'application/x-protobuf');
    expect(reasonOf(put), PutStateReason.newDevice.value);
    expect(activeIn(put), isFalse);
    final info = _field(_field(put.bodyBytes, 2)!.bytesValue, 1)!.bytesValue;
    expect(_field(info, 3)!.asString, 'Test');
    expect(_field(info, 10)!.asString, id);
  });

  test('本机开始放：变成活动设备，上报曲目和队列', () async {
    await register();
    host.state = DevicePlayerState(
      track: const DeviceTrack(uri: 'spotify:track:a', uid: 'c0'),
      contextUri: 'spotify:playlist:p',
      next: const [DeviceTrack(uri: 'spotify:track:b', uid: 'c1')],
      playing: true,
      durationMs: 1000,
      shuffle: true,
    );
    device.stateChanged();
    await until(() => puts().length == 2);
    final put = puts().last;
    expect(activeIn(put), isTrue);
    expect(reasonOf(put), PutStateReason.playerStateChanged.value);
    final player = playerIn(put);
    expect(
      _field(_field(player, 7)!.bytesValue, 1)!.asString,
      'spotify:track:a',
    );
    expect(
      _field(_field(player, 20)!.bytesValue, 1)!.asString,
      'spotify:track:b',
    );
    expect(_field(_field(player, 16)!.bytesValue, 1)!.varintValue, 1);
  });

  test('没有变化不重复上报；跳转进度会上报', () async {
    await register();
    host.state = playing();
    device.stateChanged();
    await until(() => puts().length == 2);

    now += 3000;
    host.state = playing(positionMs: 3000);
    device.stateChanged();
    await settle();
    expect(puts(), hasLength(2));

    host.state = playing(positionMs: 60000);
    device.stateChanged();
    await until(() => puts().length == 3);
  });

  test('指令：解压、交给播放器、回执，并在下次上报里带上指令 id', () async {
    await register();
    host.state = playing(playing: false);
    pushCommand({
      'endpoint': 'play',
      'context': {'uri': 'spotify:playlist:p'},
    });
    await until(() => replies().isNotEmpty);
    expect(replies(), [
      {
        'type': 'reply',
        'key': 'k',
        'payload': {'success': true},
      },
    ]);
    expect(host.commands.single, isA<PlayCommand>());
    expect(device.isActive, isTrue);
    await until(() => puts().length == 2);
    expect(_field(puts().last.bodyBytes, 7)!.asString, 'phone');
    expect(_field(puts().last.bodyBytes, 8)!.varintValue, 7);
  });

  test('不认识的指令和做不到的指令回失败', () async {
    await register();
    pushCommand({'endpoint': 'dance'}, key: 'a');
    host.accepts = false;
    pushCommand({
      'endpoint': 'play',
      'context': {'uri': 'spotify:playlist:p'},
    }, key: 'b');
    await until(() => replies().length == 2);
    for (final reply in replies()) {
      expect((reply! as Map)['payload'], {'success': false});
    }
    expect(device.isActive, isFalse);
  });

  test('别的设备接过去播放：停下本机并报告', () async {
    await register();
    host.state = playing();
    device.stateChanged();
    await until(() => puts().length == 2);
    pushCluster(id);
    await settle();
    expect(host.deactivations, 0);

    pushCluster('phone');
    await until(() => host.deactivations == 1);
    expect(device.isActive, isFalse);
    await until(() => requests.any((r) => r.url.path.endsWith('$id/inactive')));
  });

  test('刚接管时迟到的旧状态不会把本机停掉', () async {
    await register();
    host.state = playing();
    device.stateChanged();
    pushCluster('phone');
    await settle();
    expect(host.deactivations, 0);

    now += 10000;
    pushCluster('phone');
    await until(() => host.deactivations == 1);
  });

  test('音量指令', () async {
    await register();
    server.channels.last.push(
      jsonEncode({
        'type': 'message',
        'uri': 'hm://connect-state/v1/connect/volume',
        'headers': <String, String>{},
        'payloads': [base64.encode((ProtoWriter()..int32(1, 65535)).toBytes())],
      }),
    );
    await until(() => host.volume == 1);
    await until(() => puts().length == 2);
    expect(reasonOf(puts().last), PutStateReason.volumeChanged.value);
  });

  test('注册失败会重试；停用时注销', () async {
    status = 503;
    await device.start();
    await until(() => puts().length >= 2);
    expect(device.isRegistered, isFalse);
    status = 200;
    await until(() => device.isRegistered);
    await device.stop();
    expect(requests.last.method, 'DELETE');
    expect(device.isRunning, isFalse);
  });

  test('重新连上后用新的连接 id 再注册一次', () async {
    await register();
    server.channels.last.pushConnectionId('conn-id-9');
    await until(() => puts().length == 2);
    expect(puts().last.headers['X-Spotify-Connection-Id'], 'conn-id-9');
  });
}
