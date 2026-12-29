import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:flutter/foundation.dart';

import 'audio_service_media_controls.dart' show ArtworkFileResolver;
import 'system_media_controls.dart';

/// Linux system media controls over MPRIS2
/// (https://specifications.freedesktop.org/mpris-spec/latest/): the media card
/// of GNOME / KDE Plasma, keyboard media keys, headset buttons and `playerctl`.
///
/// Pure D-Bus on the session bus, so it needs no extra library. Off until
/// [setEnabled]; without a session bus (a bare X session, a container) it
/// quietly stays off.
class MprisMediaControls implements SystemMediaControls {
  static const String busName = 'org.mpris.MediaPlayer2.flutify';

  /// Name of the `.desktop` file, which gives the media card its icon.
  static const String desktopEntry = 'com.flutify.music.flutify_app';

  final DBusClient Function() _connect;
  final ArtworkFileResolver? artworkFile;
  final StreamController<MediaControlEvent> _events =
      StreamController.broadcast();

  /// "Raise" / "Quit" from the media card; the window belongs to the UI layer.
  VoidCallback? onRaise;
  VoidCallback? onQuit;

  DBusClient? _client;
  _MprisObject? _object;

  MediaTrackInfo? _track;
  MediaPlaybackInfo? _playback;
  DateTime _playbackAt = DateTime.now();

  /// Local file of the current cover. Media cards of some desktops can't load
  /// `https:` covers.
  String? _artFile;
  int _trackSerial = 0;

  /// Turning on and off runs one after the other, in call order.
  Future<void> _switching = Future.value();
  bool _enabled = false;

  MprisMediaControls({
    this.artworkFile,
    @visibleForTesting DBusClient Function()? connect,
  }) : _connect = connect ?? DBusClient.session;

  static bool get supported => !kIsWeb && Platform.isLinux;

  @override
  Stream<MediaControlEvent> get events => _events.stream;

  /// Clients read Position when they need it and extrapolate in between.
  @override
  bool get needsPeriodicTimeline => false;

  /// Whether the player is on the bus right now.
  bool get isActive => _object != null;

  Future<void> setEnabled(bool enabled) {
    if (enabled == _enabled) return _switching;
    _enabled = enabled;
    return _switching = _switching.then((_) => enabled ? _start() : _stop());
  }

  Future<void> _start() async {
    if (_object != null) return;
    DBusClient? client;
    try {
      client = _connect();
      final object = _MprisObject(this);
      await client.registerObject(object);
      final reply = await client.requestName(
        busName,
        flags: {DBusRequestNameFlag.doNotQueue},
      );
      if (reply == DBusRequestNameReply.exists) {
        // Another Flutify already has the name; the spec reserves this form
        // for further instances.
        await client.requestName(
          '$busName.instance$pid',
          flags: {DBusRequestNameFlag.doNotQueue},
        );
      }
      _client = client;
      _object = object;
    } catch (e) {
      debugPrint('[mpris] 会话总线不可用，系统媒体控制已关闭：$e');
      await client?.close();
    }
  }

  Future<void> _stop() async {
    final client = _client;
    _client = null;
    _object = null;
    // Leaving the bus releases the name and removes the media card.
    await client?.close();
  }

  @override
  Future<void> setTrack(MediaTrackInfo? track) async {
    final serial = ++_trackSerial;
    if (track?.artUrl != _track?.artUrl) _artFile = null;
    if (track?.id != _track?.id) _playback = null;
    _track = track;
    await _changed({
      'Metadata': _metadata,
      'PlaybackStatus': _status,
      ..._capabilities,
    });
    final url = track?.artUrl ?? '';
    final resolve = artworkFile;
    if (url.isEmpty || resolve == null || _artFile != null) return;
    try {
      final path = await resolve(url);
      // Another track (or cover) took over while this one was downloading
      if (path == null || serial != _trackSerial) return;
      _artFile = path;
      await _changed({'Metadata': _metadata});
    } catch (_) {
      // The card keeps the `https:` address
    }
  }

  @override
  Future<void> setPlayback(MediaPlaybackInfo info) async {
    final before = _playback;
    final expected = position;
    final previous = {'PlaybackStatus': _status, ..._capabilities};
    _playback = info;
    _playbackAt = DateTime.now();
    final next = {'PlaybackStatus': _status, ..._capabilities};
    // Progress updates repeat the same state every few seconds
    next.removeWhere((name, value) => previous[name] == value);
    if (next.isNotEmpty) await _changed(next);
    // Position is not announced as a property; jumps have their own signal.
    if (before != null &&
        (info.position - expected).abs() > const Duration(seconds: 1)) {
      await _send(
        (o) => o.emitSignal(_MprisObject.playerInterface, 'Seeked', [
          DBusInt64(info.position.inMicroseconds),
        ]),
      );
    }
  }

  /// The playback position, extrapolated since the last update.
  @visibleForTesting
  Duration get position {
    final info = _playback;
    if (info == null) return Duration.zero;
    final value = info.playing && !info.buffering
        ? info.position + DateTime.now().difference(_playbackAt)
        : info.position;
    final duration = _track?.duration ?? Duration.zero;
    return duration > Duration.zero && value > duration ? duration : value;
  }

  DBusValue get _status => DBusString(
    _track == null
        ? 'Stopped'
        : _playback?.playing ?? false
        ? 'Playing'
        : 'Paused',
  );

  Map<String, DBusValue> get _capabilities {
    final hasTrack = _track != null;
    return {
      'CanGoNext': DBusBoolean(hasTrack && (_playback?.canNext ?? true)),
      'CanGoPrevious': DBusBoolean(
        hasTrack && (_playback?.canPrevious ?? true),
      ),
      // Desktops hide the card while nothing can be played
      'CanPlay': DBusBoolean(hasTrack),
      'CanPause': DBusBoolean(hasTrack),
      'CanSeek': DBusBoolean(hasTrack && _track!.duration > Duration.zero),
    };
  }

  static final DBusObjectPath _noTrack = DBusObjectPath(
    '/org/mpris/MediaPlayer2/TrackList/NoTrack',
  );

  /// Object paths only allow letters, digits and underscores.
  DBusObjectPath get _trackPath {
    final id = _track?.id.replaceAll(RegExp('[^A-Za-z0-9_]'), '_') ?? '';
    return id.isEmpty ? _noTrack : DBusObjectPath('/com/flutify/track/$id');
  }

  DBusValue get _metadata {
    final track = _track;
    if (track == null) {
      return DBusDict.stringVariant({'mpris:trackid': _noTrack});
    }
    final file = _artFile;
    final art = file == null ? track.artUrl : Uri.file(file).toString();
    return DBusDict.stringVariant({
      'mpris:trackid': _trackPath,
      if (track.duration > Duration.zero)
        'mpris:length': DBusInt64(track.duration.inMicroseconds),
      if (art.isNotEmpty) 'mpris:artUrl': DBusString(art),
      'xesam:title': DBusString(track.title),
      if (track.artist.isNotEmpty)
        'xesam:artist': DBusArray.string([track.artist]),
      if (track.album.isNotEmpty) 'xesam:album': DBusString(track.album),
    });
  }

  Future<void> _changed(Map<String, DBusValue> properties) => _send(
    (o) => o.emitPropertiesChanged(
      _MprisObject.playerInterface,
      changedProperties: properties,
    ),
  );

  /// Media controls are a nice-to-have: a bus that went away must not affect
  /// playback.
  Future<void> _send(Future<void> Function(_MprisObject object) send) async {
    final object = _object;
    if (object == null) return;
    try {
      await send(object);
    } catch (e) {
      debugPrint('[mpris] 发送失败：$e');
    }
  }

  void _press(MediaButton button) => _events.add(MediaButtonEvent(button));

  void _seekTo(Duration target) {
    final duration = _track?.duration ?? Duration.zero;
    if (duration <= Duration.zero) return;
    // Seeking past the end acts like "next", as the spec asks
    if (target > duration) {
      if (_playback?.canNext ?? false) _press(MediaButton.next);
      return;
    }
    _events.add(MediaSeekEvent(target.isNegative ? Duration.zero : target));
  }

  @override
  void dispose() {
    unawaited(setEnabled(false));
    _events.close();
  }
}

/// `/org/mpris/MediaPlayer2` with its two interfaces.
class _MprisObject extends DBusObject {
  static const String rootInterface = 'org.mpris.MediaPlayer2';
  static const String playerInterface = 'org.mpris.MediaPlayer2.Player';

  final MprisMediaControls _controls;

  _MprisObject(this._controls)
    : super(DBusObjectPath('/org/mpris/MediaPlayer2'));

  Map<String, DBusValue> get _root => {
    'CanQuit': DBusBoolean(_controls.onQuit != null),
    'CanRaise': DBusBoolean(_controls.onRaise != null),
    'HasTrackList': const DBusBoolean(false),
    'Identity': const DBusString('Flutify'),
    'DesktopEntry': const DBusString(MprisMediaControls.desktopEntry),
    'SupportedUriSchemes': DBusArray.string([]),
    'SupportedMimeTypes': DBusArray.string([]),
  };

  Map<String, DBusValue> get _player => {
    'PlaybackStatus': _controls._status,
    'Rate': const DBusDouble(1),
    'MinimumRate': const DBusDouble(1),
    'MaximumRate': const DBusDouble(1),
    'Metadata': _controls._metadata,
    'Volume': const DBusDouble(1),
    'Position': DBusInt64(_controls.position.inMicroseconds),
    'CanControl': const DBusBoolean(true),
    ..._controls._capabilities,
  };

  Map<String, DBusValue>? _properties(String interface) => switch (interface) {
    rootInterface => _root,
    playerInterface => _player,
    _ => null,
  };

  @override
  Map<String, Map<String, DBusValue>> get interfacesAndProperties => {
    rootInterface: _root,
    playerInterface: _player,
  };

  static DBusIntrospectMethod _method(
    String name, [
    List<String> args = const [],
  ]) => DBusIntrospectMethod(
    name,
    args: [
      for (final type in args)
        DBusIntrospectArgument(DBusSignature(type), DBusArgumentDirection.in_),
    ],
  );

  @override
  List<DBusIntrospectInterface> introspect() {
    List<DBusIntrospectProperty> properties(Map<String, DBusValue> values) => [
      for (final MapEntry(:key, :value) in values.entries)
        DBusIntrospectProperty(
          key,
          value.signature,
          access: key == 'Rate' || key == 'Volume'
              ? DBusPropertyAccess.readwrite
              : DBusPropertyAccess.read,
        ),
    ];
    return [
      DBusIntrospectInterface(
        rootInterface,
        methods: [_method('Raise'), _method('Quit')],
        properties: properties(_root),
      ),
      DBusIntrospectInterface(
        playerInterface,
        methods: [
          for (final name in const [
            'Next',
            'Previous',
            'Pause',
            'PlayPause',
            'Stop',
            'Play',
          ])
            _method(name),
          _method('Seek', ['x']),
          _method('SetPosition', ['o', 'x']),
          _method('OpenUri', ['s']),
        ],
        signals: [
          DBusIntrospectSignal(
            'Seeked',
            args: [
              DBusIntrospectArgument(
                DBusSignature('x'),
                DBusArgumentDirection.out,
              ),
            ],
          ),
        ],
        properties: properties(_player),
      ),
    ];
  }

  @override
  Future<DBusMethodResponse> handleMethodCall(DBusMethodCall call) async {
    if (call.interface == rootInterface) {
      switch (call.name) {
        case 'Raise':
          _controls.onRaise?.call();
        case 'Quit':
          _controls.onQuit?.call();
        default:
          return DBusMethodErrorResponse.unknownMethod();
      }
      return DBusMethodSuccessResponse();
    }
    if (call.interface != playerInterface) {
      return DBusMethodErrorResponse.unknownInterface();
    }
    switch (call.name) {
      case 'Next':
        _controls._press(MediaButton.next);
      case 'Previous':
        _controls._press(MediaButton.previous);
      case 'Pause':
        _controls._press(MediaButton.pause);
      case 'PlayPause':
        _controls._press(MediaButton.toggle);
      case 'Stop':
        _controls._press(MediaButton.stop);
      case 'Play':
        _controls._press(MediaButton.play);
      case 'Seek':
        if (call.signature != DBusSignature('x')) {
          return DBusMethodErrorResponse.invalidArgs();
        }
        _controls._seekTo(
          _controls.position + Duration(microseconds: call.values[0].asInt64()),
        );
      case 'SetPosition':
        if (call.signature != DBusSignature('ox')) {
          return DBusMethodErrorResponse.invalidArgs();
        }
        final target = Duration(microseconds: call.values[1].asInt64());
        final duration = _controls._track?.duration ?? Duration.zero;
        // A request for a track that is over, or outside the track, is
        // ignored, as the spec asks
        if (call.values[0].asObjectPath() == _controls._trackPath &&
            !target.isNegative &&
            target <= duration) {
          _controls._seekTo(target);
        }
      case 'OpenUri':
        return DBusMethodErrorResponse.notSupported();
      default:
        return DBusMethodErrorResponse.unknownMethod();
    }
    return DBusMethodSuccessResponse();
  }

  @override
  Future<DBusMethodResponse> getProperty(String interface, String name) async {
    final properties = _properties(interface);
    if (properties == null) return DBusMethodErrorResponse.unknownInterface();
    final value = properties[name];
    return value == null
        ? DBusMethodErrorResponse.unknownProperty()
        : DBusGetPropertyResponse(value);
  }

  @override
  Future<DBusMethodResponse> setProperty(
    String interface,
    String name,
    DBusValue value,
  ) async {
    final properties = _properties(interface);
    if (properties == null) return DBusMethodErrorResponse.unknownInterface();
    if (!properties.containsKey(name)) {
      return DBusMethodErrorResponse.unknownProperty();
    }
    // Rate and Volume are writable in the spec; a player without them ignores
    // the write
    return name == 'Rate' || name == 'Volume'
        ? DBusMethodSuccessResponse()
        : DBusMethodErrorResponse.propertyReadOnly();
  }

  @override
  Future<DBusMethodResponse> getAllProperties(String interface) async {
    final properties = _properties(interface);
    return properties == null
        ? DBusMethodErrorResponse.unknownInterface()
        : DBusGetAllPropertiesResponse(properties);
  }
}
