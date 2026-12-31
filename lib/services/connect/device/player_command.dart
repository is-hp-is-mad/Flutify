// The commands and their fields follow librespot's dealer protocol (MIT
// License, Copyright (c) 2015 Paul Lietar). See THIRD_PARTY_NOTICES.md.
import 'dart:convert';
import 'dart:typed_data';

import '../../../core/utils/spotify_id.dart';
import '../../auth/proto_codec.dart';
import 'device_player_state.dart';

/// A context another device wants played: a [uri] to look up, or the tracks
/// themselves in [tracks].
class CommandContext {
  final String uri;
  final List<DeviceTrack> tracks;

  /// Optional `context.metadata["sorting.criteria"]` from the sending device.
  final String sortingCriteria;

  const CommandContext({
    this.uri = '',
    this.tracks = const [],
    this.sortingCriteria = '',
  });

  /// "No real context": a list started through the Web API with bare URIs.
  bool get isPlaceholder =>
      uri.isEmpty || uri == '-' || uri.startsWith('spotify:web-api');

  static CommandContext fromJson(Object? json) {
    if (json is! Map) return const CommandContext();
    final pages = json['pages'];
    final metadata = json['metadata'];
    final criteria = metadata is Map
        ? metadata['sorting.criteria'] as String? ?? ''
        : '';
    return CommandContext(
      uri: json['uri'] as String? ?? '',
      tracks: [
        if (pages is List)
          for (final page in pages)
            if (page is Map) ...tracksFromJson(page['tracks']),
      ],
      sortingCriteria: criteria,
    );
  }
}

/// Reads `ContextTrack` / `ProvidedTrack` lists; entries with no URI are
/// skipped.
List<DeviceTrack> tracksFromJson(Object? json) => [
  if (json is List)
    for (final entry in json) ?trackFromJson(entry),
];

DeviceTrack? trackFromJson(Object? json) {
  if (json is! Map) return null;
  final uri = json['uri'];
  if (uri is! String || uri.isEmpty) return null;
  final metadata = json['metadata'];
  return DeviceTrack(
    uri: uri,
    uid: json['uid'] as String? ?? '',
    provider: json['provider'] as String? ?? DeviceTrack.providerContext,
    metadata: {
      if (metadata is Map)
        for (final entry in metadata.entries) '${entry.key}': '${entry.value}',
    },
  );
}

/// A playback command sent to this device by another one.
sealed class PlayerCommand {
  const PlayerCommand();

  /// Parses `command` from a `player/command` request; null when the endpoint
  /// is unknown or needed fields are missing.
  static PlayerCommand? parse(Object? json) {
    if (json is! Map) return null;
    bool? flag(String name) => json[name] is bool ? json[name] as bool : null;
    switch (json['endpoint']) {
      case 'play':
        return PlayCommand.fromJson(json);
      case 'transfer':
        final data = json['data'];
        if (data is! String) return null;
        try {
          return TransferCommand.fromProto(
            base64.decode(base64.normalize(data)),
            restorePaused: switch (json['options']) {
              final Map<Object?, Object?> o => '${o['restore_paused'] ?? ''}',
              _ => '',
            },
          );
        } on FormatException {
          return null;
        }
      case 'pause':
        return const PauseCommand();
      case 'resume':
        return const ResumeCommand();
      case 'seek_to':
        final value = json['value'] ?? json['position'];
        return value is num ? SeekCommand(value.toInt()) : null;
      case 'skip_next':
        return SkipNextCommand(trackFromJson(json['track']));
      case 'skip_prev':
        return const SkipPreviousCommand();
      case 'set_shuffling_context':
        return OptionsCommand(shuffle: flag('value'));
      case 'set_repeating_context':
        return OptionsCommand(repeatContext: flag('value'));
      case 'set_repeating_track':
        return OptionsCommand(repeatTrack: flag('value'));
      case 'set_options':
        return OptionsCommand(
          shuffle: flag('shuffling_context'),
          repeatContext: flag('repeating_context'),
          repeatTrack: flag('repeating_track'),
        );
      case 'add_to_queue':
        final track = trackFromJson(json['track']);
        return track == null ? null : AddToQueueCommand(track);
      case 'set_queue':
        if (json['next_tracks'] is! List) return null;
        return SetQueueCommand(tracksFromJson(json['next_tracks']));
    }
    return null;
  }
}

class PauseCommand extends PlayerCommand {
  const PauseCommand();
}

class ResumeCommand extends PlayerCommand {
  const ResumeCommand();
}

class SkipPreviousCommand extends PlayerCommand {
  const SkipPreviousCommand();
}

class SeekCommand extends PlayerCommand {
  final int positionMs;
  const SeekCommand(this.positionMs);
}

class SkipNextCommand extends PlayerCommand {
  /// The upcoming track to jump to; null for just the next one.
  final DeviceTrack? track;
  const SkipNextCommand([this.track]);
}

/// Shuffle and repeat; a null field stays as it is.
class OptionsCommand extends PlayerCommand {
  final bool? shuffle;
  final bool? repeatContext;
  final bool? repeatTrack;
  const OptionsCommand({this.shuffle, this.repeatContext, this.repeatTrack});
}

class AddToQueueCommand extends PlayerCommand {
  final DeviceTrack track;
  const AddToQueueCommand(this.track);
}

/// Replaces the upcoming tracks this device reported.
class SetQueueCommand extends PlayerCommand {
  final List<DeviceTrack> next;
  const SetQueueCommand(this.next);
}

class PlayCommand extends PlayerCommand {
  final CommandContext context;
  final OptionsCommand options;
  final String startUri;
  final String startUid;
  final int? startIndex;
  final int positionMs;
  final bool paused;

  const PlayCommand({
    required this.context,
    this.options = const OptionsCommand(),
    this.startUri = '',
    this.startUid = '',
    this.startIndex,
    this.positionMs = 0,
    this.paused = false,
  });

  static PlayCommand? fromJson(Map<Object?, Object?> json) {
    final context = CommandContext.fromJson(json['context']);
    if (context.uri.isEmpty && context.tracks.isEmpty) return null;
    final options = json['options'];
    final Map<Object?, Object?> o = options is Map ? options : const {};
    final skipTo = o['skip_to'];
    final Map<Object?, Object?> skip = skipTo is Map ? skipTo : const {};
    final override = o['player_options_override'];
    final Map<Object?, Object?> flags = override is Map ? override : const {};
    bool? flag(String name) => flags[name] is bool ? flags[name] as bool : null;
    return PlayCommand(
      context: context,
      options: OptionsCommand(
        shuffle: flag('shuffling_context'),
        repeatContext: flag('repeating_context'),
        repeatTrack: flag('repeating_track'),
      ),
      startUri: skip['track_uri'] as String? ?? '',
      startUid: skip['track_uid'] as String? ?? '',
      startIndex: (skip['track_index'] as num?)?.toInt(),
      positionMs: (o['seek_to'] as num?)?.toInt() ?? 0,
      paused: o['initially_paused'] == true,
    );
  }
}

/// Continue here what another device was playing (`TransferState`).
class TransferCommand extends PlayerCommand {
  final CommandContext context;
  final OptionsCommand options;
  final DeviceTrack? current;
  final bool currentFromQueue;

  /// The context entry playback is at. Differs from [current] while a queued
  /// track plays: the context goes on after this one.
  final String contextUid;
  final List<DeviceTrack> queue;
  final int positionMs;

  /// When [positionMs] was true, in Spotify's clock.
  final int timestampMs;
  final bool paused;

  const TransferCommand({
    required this.context,
    this.options = const OptionsCommand(),
    this.current,
    this.currentFromQueue = false,
    this.contextUid = '',
    this.queue = const [],
    this.positionMs = 0,
    this.timestampMs = 0,
    this.paused = false,
  });

  /// Where playback should continue at [nowMs].
  int positionAt(int nowMs) => paused || positionMs <= 0 || timestampMs <= 0
      ? positionMs
      : positionMs + (nowMs - timestampMs).clamp(0, 24 * 3600 * 1000);

  /// [restorePaused] is the sender's wish: `restore` keeps the state,
  /// `pause` / `resume` override it.
  static TransferCommand fromProto(
    Uint8List data, {
    String restorePaused = '',
  }) {
    var context = const CommandContext();
    var currentUid = '';
    DeviceTrack? current;
    var positionMs = 0;
    var timestampMs = 0;
    var paused = false;
    var fromQueue = false;
    // proto2 messages from official clients spell every option out
    var shuffle = false;
    var repeatContext = false;
    var repeatTrack = false;
    final queue = <DeviceTrack>[];
    ProtoReader(data).forEach((field) {
      switch (field.number) {
        case 1:
          field.asMessage.forEach((f) {
            final on = f.varintValue != 0;
            if (f.number == 1) shuffle = on;
            if (f.number == 2) repeatContext = on;
            if (f.number == 3) repeatTrack = on;
          });
        case 2:
          field.asMessage.forEach((f) {
            switch (f.number) {
              case 1:
                timestampMs = f.varintValue;
              case 2:
                positionMs = f.varintValue;
              case 4:
                paused = f.varintValue != 0;
              case 5:
                current = _contextTrack(f.asMessage);
            }
          });
        case 3:
          field.asMessage.forEach((f) {
            if (f.number == 2) context = _context(f.asMessage);
            if (f.number == 3) currentUid = f.asString;
          });
        case 4:
          field.asMessage.forEach((f) {
            if (f.number == 1) {
              final track = _contextTrack(f.asMessage);
              if (track != null) queue.add(track);
            }
            if (f.number == 2) fromQueue = f.varintValue != 0;
          });
      }
    });
    return TransferCommand(
      context: context,
      options: OptionsCommand(
        shuffle: shuffle,
        repeatContext: repeatContext,
        repeatTrack: repeatTrack,
      ),
      current: current,
      contextUid: currentUid,
      currentFromQueue: fromQueue,
      queue: queue,
      positionMs: positionMs,
      timestampMs: timestampMs,
      paused: switch (restorePaused) {
        'pause' => true,
        'resume' => false,
        _ => paused,
      },
    );
  }

  static CommandContext _context(ProtoReader reader) {
    var uri = '';
    final tracks = <DeviceTrack>[];
    reader.forEach((f) {
      if (f.number == 1) uri = f.asString;
      if (f.number == 5) {
        f.asMessage.forEach((page) {
          if (page.number != 4) return;
          final track = _contextTrack(page.asMessage);
          if (track != null) tracks.add(track);
        });
      }
    });
    return CommandContext(uri: uri, tracks: tracks);
  }

  static DeviceTrack? _contextTrack(ProtoReader reader) {
    var uri = '';
    var uid = '';
    Uint8List? gid;
    final metadata = <String, String>{};
    reader.forEach((f) {
      switch (f.number) {
        case 1:
          uri = f.asString;
        case 2:
          uid = f.asString;
        case 3:
          gid = f.bytesValue;
        case 4:
          var key = '';
          var value = '';
          f.asMessage.forEach((entry) {
            if (entry.number == 1) key = entry.asString;
            if (entry.number == 2) value = entry.asString;
          });
          if (key.isNotEmpty) metadata[key] = value;
      }
    });
    final id = gid;
    if (uri.isEmpty && id != null && id.length == 16) {
      final hex = [
        for (final byte in id) byte.toRadixString(16).padLeft(2, '0'),
      ].join();
      uri = 'spotify:track:${SpotifyId.fromBase16(hex).toBase62()}';
    }
    if (uri.isEmpty) return null;
    return DeviceTrack(uri: uri, uid: uid, metadata: metadata);
  }
}
