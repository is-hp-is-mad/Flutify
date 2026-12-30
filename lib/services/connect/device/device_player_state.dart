// The message layout and the rules for filling it follow librespot's
// connect-state implementation (MIT License, Copyright (c) 2015 Paul
// Lietar). See THIRD_PARTY_NOTICES.md.
import 'dart:typed_data';

import '../../auth/auth_constants.dart';
import '../../auth/proto_codec.dart';

/// A track as connect-state describes it (`ProvidedTrack`).
class DeviceTrack {
  final String uri;

  /// Identifies this entry when another device picks it from the queue.
  final String uid;

  /// `context`, `queue` or `autoplay`.
  final String provider;
  final Map<String, String> metadata;

  const DeviceTrack({
    required this.uri,
    this.uid = '',
    this.provider = providerContext,
    this.metadata = const {},
  });

  static const String providerContext = 'context';
  static const String providerQueue = 'queue';
  static const String providerAutoplay = 'autoplay';

  /// Stands between the end of a repeating context and its next round.
  static const String delimiterUri = 'spotify:delimiter';

  static const DeviceTrack delimiter = DeviceTrack(
    uri: delimiterUri,
    uid: 'delimiter0',
    metadata: {'hidden': 'true', 'iteration': '0'},
  );

  ProtoWriter toProto() => ProtoWriter()
    ..string(1, uri)
    ..string(2, uid)
    ..stringMap(3, metadata)
    ..string(6, provider);
}

/// What this device is playing, in the form it reports to connect-state
/// (`PlayerState`).
class DevicePlayerState {
  /// How many tracks before and after the current one are reported.
  static const int maxPrevious = 10;
  static const int maxNext = 80;

  final DeviceTrack? track;
  final String contextUri;
  final String contextName;

  /// Position of the current track in its context.
  final int trackIndex;
  final List<DeviceTrack> previous;
  final List<DeviceTrack> next;
  final bool playing;
  final bool buffering;
  final int positionMs;
  final int durationMs;
  final bool shuffle;
  final bool repeatContext;
  final bool repeatTrack;

  const DevicePlayerState({
    this.track,
    this.contextUri = '',
    this.contextName = '',
    this.trackIndex = 0,
    this.previous = const [],
    this.next = const [],
    this.playing = false,
    this.buffering = false,
    this.positionMs = 0,
    this.durationMs = 0,
    this.shuffle = false,
    this.repeatContext = false,
    this.repeatTrack = false,
  });

  bool get isAutoplay => track?.provider == DeviceTrack.providerAutoplay;

  /// Changes whenever the upcoming tracks do. Other devices compare it before
  /// they send an edited queue back.
  String get queueRevision {
    // FNV-1a over 32 bits: stable, and exact with Dart's ints
    var hash = 0x811c9dc5;
    for (final track in next) {
      for (final unit in track.uri.codeUnits) {
        hash = ((hash ^ unit) * 0x01000193) & 0xffffffff;
      }
      hash = ((hash ^ 0x2c) * 0x01000193) & 0xffffffff;
    }
    return '$hash';
  }

  /// Everything other devices should hear about, except the position, which
  /// they work out themselves while it moves at normal speed.
  String get signature => [
    track?.uri,
    track?.uid,
    track?.provider,
    contextUri,
    contextName,
    playing,
    buffering,
    durationMs,
    shuffle,
    repeatContext,
    repeatTrack,
    for (final t in previous) t.uid,
    '|',
    for (final t in next) '${t.uid}:${t.uri}',
  ].join('\n');

  ProtoWriter toProto({
    required int timestampMs,
    required String sessionId,
    required String playbackId,
  }) {
    const noPrevious = 'no previous tracks';
    const autoplay = 'autoplay';
    final current = track;
    final restrictions = ProtoWriter();
    if (current != null) {
      if (!playing) restrictions.string(1, 'not_playing');
      if (playing) restrictions.string(2, 'not_paused');
      if (previous.isEmpty) {
        restrictions
          ..string(4, noPrevious)
          ..string(6, noPrevious);
      }
      if (isAutoplay) {
        for (final field in const [8, 9, 10]) {
          restrictions.string(field, autoplay);
        }
      }
    }
    final proto = ProtoWriter()
      ..int64(1, timestampMs)
      ..string(2, contextUri)
      ..string(3, contextUri.isEmpty ? '' : 'context://$contextUri')
      ..message(4, ProtoWriter())
      ..message(5, ProtoWriter());
    if (current != null) {
      proto
        ..message(6, ProtoWriter()..int32(2, trackIndex))
        ..message(7, current.toProto())
        ..string(8, playbackId)
        ..doubleValue(9, playing ? 1 : 0)
        ..int64(10, positionMs)
        ..int64(11, durationMs)
        // A paused player still counts as "playing" here: `is_paused` and the
        // speed tell the two apart
        ..boolValue(12, true)
        ..boolValue(13, !playing)
        ..boolValue(14, buffering || !playing);
    }
    proto
      ..boolValue(15, current == null)
      ..message(
        16,
        ProtoWriter()
          ..boolValue(1, shuffle)
          ..boolValue(2, repeatContext)
          ..boolValue(3, repeatTrack),
      )
      ..message(17, restrictions)
      ..message(18, ProtoWriter());
    for (final t in previous) {
      proto.message(19, t.toProto());
    }
    for (final t in next) {
      proto.message(20, t.toProto());
    }
    return proto
      ..stringMap(21, {
        if (contextName.isNotEmpty) 'context_description': contextName,
      })
      ..string(23, sessionId)
      ..string(24, queueRevision);
  }
}

/// Why the state is being reported (`PutStateReason`).
enum PutStateReason {
  newDevice(3),
  playerStateChanged(4),
  volumeChanged(5);

  const PutStateReason(this.value);
  final int value;
}

/// How this device introduces itself (`DeviceInfo`).
class DeviceDescription {
  final String id;
  final String name;

  /// Shown as a phone rather than a computer.
  final bool mobile;

  const DeviceDescription({
    required this.id,
    required this.name,
    required this.mobile,
  });

  /// Connect's volume range.
  static const int maxVolume = 65535;

  /// Version of the Connect protocol implementation this follows.
  static const String _spircVersion = '3.2.6';

  ProtoWriter toProto({required double volume}) => ProtoWriter()
    ..boolValue(1, true) // can_play
    ..int32(2, (volume.clamp(0, 1) * maxVolume).round())
    ..string(3, name)
    ..message(4, _capabilities())
    ..string(6, SpotifyAuthConstants.desktopVersion)
    ..enumValue(7, mobile ? 3 : 1) // SMARTPHONE / COMPUTER
    ..string(9, _spircVersion)
    ..string(10, id)
    ..string(13, SpotifyAuthConstants.desktopClientId);

  static ProtoWriter _capabilities() => ProtoWriter()
    ..boolValue(2, true) // can_be_player
    ..boolValue(5, true) // gaia_eq_connect_id
    ..boolValue(7, true) // is_observable
    ..int32(8, 64) // volume_steps
    ..string(9, 'audio/track')
    ..string(9, 'audio/episode')
    ..boolValue(10, true) // command_acks
    ..boolValue(15, true) // supports_playlist_v2
    ..boolValue(16, true) // is_controllable
    ..boolValue(19, true) // supports_transfer_command
    ..boolValue(20, true) // supports_command_request
    ..boolValue(22, true) // needs_full_player_state
    ..boolValue(23, true) // supports_gzip_pushes
    ..boolValue(25, true) // supports_set_options_command
    ..enumValue(30, 4); // supported_audio_quality: VERY_HIGH
}

/// Builds a `PutStateRequest`.
Uint8List putStateRequest({
  required DeviceDescription device,
  required DevicePlayerState state,
  required double volume,
  required PutStateReason reason,
  required bool active,
  required int messageId,
  required int nowMs,
  required String sessionId,
  required String playbackId,
  String lastCommandDevice = '',
  int lastCommandId = 0,
  int? activeSinceMs,
}) {
  final request = ProtoWriter()
    ..message(
      2,
      ProtoWriter()
        ..message(1, device.toProto(volume: volume))
        ..message(
          2,
          state.toProto(
            timestampMs: nowMs,
            sessionId: sessionId,
            playbackId: playbackId,
          ),
        ),
    )
    ..enumValue(3, 2) // CONNECT_STATE
    ..boolValue(4, active)
    ..enumValue(5, reason.value)
    ..int32(6, messageId)
    ..string(7, lastCommandDevice)
    ..int32(8, lastCommandId);
  if (active && activeSinceMs != null) {
    request
      ..int64(9, activeSinceMs)
      ..int64(11, nowMs - activeSinceMs);
  }
  return (request..int64(12, nowMs)).toBytes();
}

/// The active device named by a `Cluster`; null when there is none.
String? activeDeviceOf(Uint8List cluster) {
  String? active;
  ProtoReader(cluster).forEach((f) {
    if (f.number == 2 && f.asString.isNotEmpty) active = f.asString;
  });
  return active;
}

/// The `Cluster` inside a pushed `ClusterUpdate`; null when it has none.
Uint8List? clusterOfUpdate(Uint8List update) {
  Uint8List? cluster;
  ProtoReader(update).forEach((f) {
    if (f.number == 1 && f.wireType == 2) cluster = f.bytesValue;
  });
  return cluster;
}

/// The raw volume in a pushed `SetVolumeCommand`.
int volumeOfCommand(Uint8List command) {
  var volume = 0;
  ProtoReader(command).forEach((f) {
    if (f.number == 1) volume = f.varintValue;
  });
  return volume;
}
