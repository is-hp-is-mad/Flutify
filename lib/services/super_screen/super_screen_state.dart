import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../models/lyrics.dart';
import '../../models/shortcut_settings.dart';
import '../../models/super_screen_settings.dart';

/// A change sent to the super screen. Plain values only, so that the platform
/// can hand it to the engine behind another display as it is.
typedef SuperScreenMessage = Map<String, Object?>;

/// The track on the super screen.
@immutable
class SuperScreenTrack {
  final String title;
  final String artist;
  final int durationMs;

  const SuperScreenTrack({
    required this.title,
    required this.artist,
    required this.durationMs,
  });
}

/// Everything the super screen shows, on the main window as well as on another
/// display.
///
/// It only changes through [apply]. The app applies each message to its own
/// state and sends the same message to the other displays, so every screen
/// goes through the same steps; a display that joins later gets [snapshot].
class SuperScreenState extends ChangeNotifier {
  /// [clockMs] replaces the running clock in tests.
  SuperScreenState({int Function()? clockMs})
    : _clockMs = clockMs ?? _runningClock();

  static int Function() _runningClock() {
    final watch = Stopwatch()..start();
    return () => watch.elapsedMilliseconds;
  }

  final int Function() _clockMs;

  SuperScreenTrack? _track;
  Uint8List? _art;
  List<LyricLine> _lines = const [];
  bool _karaoke = false;
  bool _playing = false;
  int _anchorMs = 0;
  int _anchorAt = 0;
  SuperScreenSettings _settings = SuperScreenSettings.defaults;
  ShortcutSettings _shortcuts = const ShortcutSettings();
  int? _coverColor;
  int _accent = 0xFF1ED760;
  String _locale = '';
  bool _reduceMotion = false;
  bool _rear = false;

  /// Null while nothing plays.
  SuperScreenTrack? get track => _track;

  /// Encoded cover image.
  Uint8List? get art => _art;

  /// Time-synced lines; empty when the track has none (or not yet).
  List<LyricLine> get lines => _lines;

  /// Sweep word by word through lines that carry word timings.
  bool get karaoke => _karaoke;

  bool get playing => _playing;
  SuperScreenSettings get settings => _settings;
  ShortcutSettings get shortcuts => _shortcuts;

  /// Dark color taken from the cover (ARGB).
  int? get coverColor => _coverColor;

  /// Accent of the app's dark theme (ARGB).
  int get accent => _accent;

  /// Language of the app as a BCP 47 tag; empty until it is known.
  String get locale => _locale;
  bool get reduceMotion => _reduceMotion;

  /// This screen is the rear display of a phone.
  bool get rear => _rear;

  /// Playback position now, extrapolated from the last playback message.
  int get positionMs =>
      _playing ? _anchorMs + (_clockMs() - _anchorAt) : _anchorMs;

  /// Position the lyrics follow: [positionMs] shifted by the lead setting.
  int get lyricsMs => positionMs + _settings.leadMs;

  /// Index of the line sung at [ms], -1 before the first one.
  int lineAt(int ms) {
    var low = 0;
    var high = _lines.length;
    while (low < high) {
      final middle = (low + high) >> 1;
      if (_lines[middle].startTimeMs <= ms) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low - 1;
  }

  // ---- Messages ----

  static SuperScreenMessage trackMessage(SuperScreenTrack? track) => {
    'type': 'track',
    'json': jsonEncode(
      track == null
          ? null
          : {
              'title': track.title,
              'artist': track.artist,
              'durationMs': track.durationMs,
            },
    ),
  };

  static SuperScreenMessage artMessage(Uint8List? bytes) => {
    'type': 'art',
    'bytes': bytes,
  };

  static SuperScreenMessage lyricsMessage(
    List<LyricLine> lines, {
    bool karaoke = false,
  }) => {
    'type': 'lyrics',
    'json': jsonEncode({
      'karaoke': karaoke,
      'lines': [
        for (final line in lines)
          {
            'startTimeMs': line.startTimeMs,
            'words': line.words,
            if (line.translation.isNotEmpty) 'translation': line.translation,
            if (karaoke && line.hasWordTimings)
              'wordTimings': [for (final w in line.wordTimings) w.toJson()],
          },
      ],
    }),
  };

  static SuperScreenMessage playbackMessage({
    required bool playing,
    required int positionMs,
  }) => {
    'type': 'playback',
    'json': jsonEncode({'playing': playing, 'positionMs': positionMs}),
  };

  static SuperScreenMessage styleMessage({
    required SuperScreenSettings settings,
    required ShortcutSettings shortcuts,
    required int? coverColor,
    required int accent,
    required String locale,
    required bool reduceMotion,
  }) => {
    'type': 'style',
    'json': jsonEncode({
      'settings': settings.toJson(),
      'shortcuts': shortcuts.toJson(),
      'coverColor': coverColor,
      'accent': accent,
      'locale': locale,
      'reduceMotion': reduceMotion,
    }),
  };

  static SuperScreenMessage displayMessage({required bool rear}) => {
    'type': 'display',
    'json': jsonEncode({'rear': rear}),
  };

  /// Messages that bring a display with an empty state up to date.
  List<SuperScreenMessage> snapshot() => [
    styleMessage(
      settings: _settings,
      shortcuts: _shortcuts,
      coverColor: _coverColor,
      accent: _accent,
      locale: _locale,
      reduceMotion: _reduceMotion,
    ),
    trackMessage(_track),
    artMessage(_art),
    lyricsMessage(_lines, karaoke: _karaoke),
    playbackMessage(playing: _playing, positionMs: positionMs),
  ];

  /// Applies [message]; one that is unknown or broken changes nothing.
  void apply(Map<Object?, Object?> message) {
    try {
      final raw = message['json'];
      final json = raw is String ? jsonDecode(raw) : null;
      switch (message['type']) {
        case 'track':
          _track = json is Map
              ? SuperScreenTrack(
                  title: json['title'] as String,
                  artist: json['artist'] as String,
                  durationMs: json['durationMs'] as int,
                )
              : null;
        case 'art':
          _art = message['bytes'] as Uint8List?;
        case 'lyrics':
          final map = json as Map<String, dynamic>;
          _lines = [
            for (final line in map['lines'] as List)
              LyricLine.fromJson(line as Map<String, dynamic>),
          ];
          _karaoke = map['karaoke'] as bool;
        case 'playback':
          final map = json as Map<String, dynamic>;
          _playing = map['playing'] as bool;
          _anchorMs = map['positionMs'] as int;
          _anchorAt = _clockMs();
        case 'style':
          final map = json as Map<String, dynamic>;
          _settings = SuperScreenSettings.fromJson(map['settings']);
          _shortcuts = ShortcutSettings.fromJson(map['shortcuts']);
          _coverColor = map['coverColor'] as int?;
          _accent = map['accent'] as int;
          _locale = map['locale'] as String;
          _reduceMotion = map['reduceMotion'] as bool;
        case 'display':
          _rear = (json as Map<String, dynamic>)['rear'] as bool;
        default:
          return;
      }
    } on FormatException {
      return;
    } on TypeError {
      return;
    }
    notifyListeners();
  }
}
