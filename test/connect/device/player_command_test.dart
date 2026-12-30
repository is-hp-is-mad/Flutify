import 'dart:convert';

import 'package:flutify_app/services/auth/proto_codec.dart';
import 'package:flutify_app/services/connect/device/context_resolver.dart';
import 'package:flutify_app/services/connect/device/player_command.dart';
import 'package:flutter_test/flutter_test.dart';

ProtoWriter _track(String uri, {String uid = '', List<int> gid = const []}) =>
    ProtoWriter()
      ..string(1, uri)
      ..string(2, uid)
      ..bytes(3, gid);

/// A `TransferState` as an official client sends it.
String _transfer({
  String contextUri = 'spotify:playlist:p',
  bool paused = false,
  bool fromQueue = false,
}) => base64.encode(
  (ProtoWriter()
        ..message(
          1,
          ProtoWriter()
            ..boolValue(1, true)
            ..boolValue(2, true),
        )
        ..message(
          2,
          ProtoWriter()
            ..int64(1, 1000)
            ..int32(2, 5000)
            ..doubleValue(3, 1)
            ..boolValue(4, paused)
            ..message(5, _track('', gid: List.filled(16, 0))),
        )
        ..message(
          3,
          ProtoWriter()
            ..message(
              2,
              ProtoWriter()
                ..string(1, contextUri)
                ..message(
                  5,
                  ProtoWriter()..message(4, _track('spotify:track:x')),
                ),
            )
            ..string(3, 'uid-3'),
        )
        ..message(
          4,
          ProtoWriter()
            ..message(1, _track('spotify:track:q1'))
            ..boolValue(2, fromQueue),
        ))
      .toBytes(),
);

void main() {
  test('play：上下文、起点、选项都读出来', () {
    final command =
        PlayerCommand.parse({
              'endpoint': 'play',
              'context': {
                'uri': 'spotify:playlist:p',
                'pages': [
                  {
                    'tracks': [
                      {'uri': 'spotify:track:a', 'uid': 'u1'},
                      {'uid': 'no uri'},
                    ],
                  },
                ],
              },
              'options': {
                'skip_to': {
                  'track_uri': 'spotify:track:a',
                  'track_uid': 'u1',
                  'track_index': 3,
                },
                'seek_to': 1500,
                'initially_paused': true,
                'player_options_override': {
                  'shuffling_context': true,
                  'repeating_track': false,
                },
              },
            })
            as PlayCommand;
    expect(command.context.uri, 'spotify:playlist:p');
    expect(command.context.tracks.single.uid, 'u1');
    expect(command.startUri, 'spotify:track:a');
    expect(command.startUid, 'u1');
    expect(command.startIndex, 3);
    expect(command.positionMs, 1500);
    expect(command.paused, isTrue);
    expect(command.options.shuffle, isTrue);
    expect(command.options.repeatContext, isNull);
    expect(command.options.repeatTrack, isFalse);
  });

  test('transfer：位置按时间推算，暂停时不动', () {
    TransferCommand parse(Map<String, Object?> extra) =>
        PlayerCommand.parse({'endpoint': 'transfer', ...extra})
            as TransferCommand;

    final playing = parse({'data': _transfer()});
    expect(playing.context.uri, 'spotify:playlist:p');
    expect(playing.context.tracks.single.uri, 'spotify:track:x');
    expect(playing.contextUid, 'uid-3');
    expect(playing.current!.uri, 'spotify:track:${'0' * 22}');
    expect(playing.queue.single.uri, 'spotify:track:q1');
    expect(playing.options.shuffle, isTrue);
    expect(playing.options.repeatContext, isTrue);
    expect(playing.options.repeatTrack, isFalse);
    expect(playing.positionAt(3000), 7000);

    final paused = parse({'data': _transfer(paused: true)});
    expect(paused.paused, isTrue);
    expect(paused.positionAt(3000), 5000);

    expect(
      parse({
        'data': _transfer(paused: true),
        'options': {'restore_paused': 'resume'},
      }).paused,
      isFalse,
    );
    expect(
      parse({
        'data': _transfer(),
        'options': {'restore_paused': 'pause'},
      }).paused,
      isTrue,
    );
  });

  test('不认识的、缺字段的指令返回 null', () {
    expect(PlayerCommand.parse({'endpoint': 'dance'}), isNull);
    expect(PlayerCommand.parse({'endpoint': 'seek_to'}), isNull);
    expect(PlayerCommand.parse({'endpoint': 'transfer'}), isNull);
    expect(
      PlayerCommand.parse({'endpoint': 'transfer', 'data': '***'}),
      isNull,
    );
    expect(PlayerCommand.parse({'endpoint': 'play', 'context': {}}), isNull);
    expect(PlayerCommand.parse('pause'), isNull);
  });

  test('上下文逐页取完；只跟 hm:// 的地址', () async {
    final asked = <String>[];
    final resolver = ContextResolver((path) async {
      asked.add(path);
      return switch (path) {
        '/context-resolve/v1/spotify:artist:a' => {
          'uri': 'spotify:artist:a',
          'metadata': {'context_description': 'Artist'},
          'pages': [
            {
              'tracks': [
                {'uri': 'spotify:track:1', 'uid': 'a'},
                {'uri': 'spotify:local:x'},
              ],
              'next_page_url': 'https://example.com/elsewhere',
            },
            {'page_url': 'hm://artistplaycontext/v1/page/2'},
          ],
        },
        '/artistplaycontext/v1/page/2' => {
          'tracks': [
            {'uri': 'spotify:track:2'},
          ],
          'next_page_url': 'hm://artistplaycontext/v1/page/3',
        },
        _ => {
          'tracks': [
            {'uri': 'spotify:track:3'},
          ],
        },
      };
    });
    final context = await resolver.resolve('spotify:artist:a');
    expect(context.name, 'Artist');
    expect(
      [for (final t in context.tracks) t.uri],
      ['spotify:track:1', 'spotify:track:2', 'spotify:track:3'],
    );
    expect(asked, hasLength(3));
  });
}
