import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../models/app_preferences.dart';
import '../../models/lyrics.dart';

/// Taskbar lyrics appearance: color mode, the colors for each mode, overall
/// opacity, and the right-click menu labels.
@immutable
class TaskbarLyricsStyle {
  final TaskbarLyricsColor mode;
  final int customColor;

  /// When following the accent color: the light tone used on a dark taskbar
  /// and the dark tone used on a light taskbar (ARGB).
  final int accentOnDark;
  final int accentOnLight;
  final int opacity;

  /// Font size percentage (100 = default).
  final int fontScale;

  /// Moved this far along the taskbar (percent of its width, negative = left).
  final int offset;

  /// Particles where a line is being sung, on top of the word sweep.
  final LyricsParticles particles;
  final String openLabel;
  final String refetchLabel;
  final String disableLabel;

  const TaskbarLyricsStyle({
    this.mode = TaskbarLyricsColor.auto,
    this.customColor = AppPreferences.defaultTaskbarLyricsCustomColor,
    this.accentOnDark = 0xFF1ED760,
    this.accentOnLight = 0xFF1DB954,
    this.opacity = 100,
    this.fontScale = 100,
    this.offset = 0,
    this.particles = LyricsParticles.off,
    this.openLabel = '',
    this.refetchLabel = '',
    this.disableLabel = '',
  });

  Map<String, Object> toMap() => {
    'mode': mode.name,
    'custom': customColor,
    'accentOnDark': accentOnDark,
    'accentOnLight': accentOnLight,
    'opacity': opacity,
    'fontScale': fontScale,
    'offset': offset,
    'particleDensity': particles.density,
    'particleKind': particles.kind.name,
    'labels': {
      'open': openLabel,
      'refetch': refetchLabel,
      'disable': disableLabel,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is TaskbarLyricsStyle &&
      other.mode == mode &&
      other.customColor == customColor &&
      other.accentOnDark == accentOnDark &&
      other.accentOnLight == accentOnLight &&
      other.opacity == opacity &&
      other.fontScale == fontScale &&
      other.offset == offset &&
      other.particles == particles &&
      other.openLabel == openLabel &&
      other.refetchLabel == refetchLabel &&
      other.disableLabel == disableLabel;

  @override
  int get hashCode => Object.hash(
    mode,
    customColor,
    accentOnDark,
    accentOnLight,
    opacity,
    fontScale,
    offset,
    particles,
    openLabel,
    refetchLabel,
    disableLabel,
  );
}

/// User actions on the taskbar.
enum TaskbarLyricsEvent { previous, toggle, next, open, refetch, disable }

/// Interface for talking to the native taskbar lyrics window (tests inject
/// an in-memory implementation).
abstract interface class TaskbarLyricsPlatform {
  Stream<TaskbarLyricsEvent> get events;

  Future<void> setEnabled(bool enabled);
  Future<void> setStyle(TaskbarLyricsStyle style);

  /// null clears the track (hides the window).
  Future<void> setTrack(({String title, String artist})? track);

  /// Raw cover bytes (JPEG / PNG); null shows a placeholder.
  Future<void> setArt(Uint8List? bytes);

  /// Line-synced lyrics; null / empty means none, and the window shows the
  /// control bar.
  /// When lines carry [LyricLine.wordTimings], the native side draws the
  /// sweep along the word timeline (whether they are kept is decided by
  /// [TaskbarLyricsControls]).
  Future<void> setLyrics(List<LyricLine>? lines);

  Future<void> setPlayback({
    required bool playing,
    required Duration position,
    bool muteButton = false,
    bool muted = false,
  });
}

/// Native Windows implementation: `windows/runner/taskbar_lyrics.cpp`,
/// MethodChannel `flutify/taskbar_lyrics`.
///
/// When the native side is unavailable (tests, older runner) calls are
/// silently ignored: taskbar lyrics are just a nice extra and must not affect
/// the app.
class MethodChannelTaskbarLyrics implements TaskbarLyricsPlatform {
  static const MethodChannel _channel = MethodChannel('flutify/taskbar_lyrics');

  final StreamController<TaskbarLyricsEvent> _events =
      StreamController.broadcast();

  MethodChannelTaskbarLyrics() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'layout') {
        debugPrint('[taskbar-lyrics] ${call.arguments}');
        return;
      }
      if (call.method != 'event') return;
      final event = TaskbarLyricsEvent.values
          .where((e) => e.name == call.arguments)
          .firstOrNull;
      if (event != null) _events.add(event);
    });
  }

  @override
  Stream<TaskbarLyricsEvent> get events => _events.stream;

  @override
  Future<void> setEnabled(bool enabled) => _invoke('setEnabled', enabled);

  @override
  Future<void> setStyle(TaskbarLyricsStyle style) =>
      _invoke('setStyle', style.toMap());

  @override
  Future<void> setTrack(({String title, String artist})? track) => _invoke(
    'setTrack',
    track == null ? null : {'title': track.title, 'artist': track.artist},
  );

  @override
  Future<void> setArt(Uint8List? bytes) => _invoke('setArt', bytes);

  @override
  Future<void> setLyrics(List<LyricLine>? lines) => _invoke(
    'setLyrics',
    lines == null || lines.isEmpty ? null : encodeTaskbarLyrics(lines),
  );

  @override
  Future<void> setPlayback({
    required bool playing,
    required Duration position,
    bool muteButton = false,
    bool muted = false,
  }) => _invoke('setPlayback', {
    'playing': playing,
    'positionMs': position.inMilliseconds,
    'muteButton': muteButton,
    'muted': muted,
  });

  Future<void> _invoke(String method, Object? args) async {
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Ignore.
    } on PlatformException {
      // Ignore.
    }
  }
}

/// Number of ints each word takes in `wordData`: start ms, end ms, text
/// start, text end.
const int taskbarLyricsWordStride = 4;

/// Argument encoding for `setLyrics` (split out for testing).
///
/// The per-line part is unchanged: `times` (Int32List of ms), `texts`
/// (original text), `texts2` (translation, always the same length as texts).
/// Lines with a word timeline also carry two flat arrays; when there are no
/// word-synced lines at all, neither key is present (the native side shows
/// line by line):
/// - `wordIndex`: Int32List of length = line count + 1; the words of line i
///   are `[wordIndex[i], wordIndex[i + 1])`;
/// - `wordData`: Int32List with [taskbarLyricsWordStride] ints per word:
///   start / end ms, and the UTF-16 start/end indices in `texts[i]`
///   (half-open, matching native std::wstring indices).
/// Whitespace-only / empty words are not sent (the native side only clips
/// the highlight by word position, so spaces between words get swept
/// naturally); if any word cannot be found in the line's original text, the
/// whole line falls back to line-level (its words are not sent): better no
/// sweep than a sweep in the wrong place.
@visibleForTesting
Map<String, Object> encodeTaskbarLyrics(List<LyricLine> lines) {
  final index = Int32List(lines.length + 1);
  final data = <int>[];
  for (var i = 0; i < lines.length; i++) {
    data.addAll(_encodeWords(lines[i]));
    index[i + 1] = data.length ~/ taskbarLyricsWordStride;
  }
  return {
    'times': Int32List.fromList([for (final l in lines) l.startTimeMs]),
    'texts': [for (final l in lines) l.words],
    // Translation (bilingual lyrics); the native side draws a small line
    // under the current line. Always an array the same length as texts (may
    // be all empty strings).
    'texts2': [for (final l in lines) l.translation],
    if (data.isNotEmpty) ...{
      'wordIndex': index,
      'wordData': Int32List.fromList(data),
    },
  };
}

/// A line's words: locates each word in order within the line's original text
/// (skipping whitespace between words); returns empty if any word fails to
/// locate.
List<int> _encodeWords(LyricLine line) {
  if (line.wordTimings.isEmpty) return const [];
  final text = line.words;
  final out = <int>[];
  var cursor = 0;
  for (final word in line.wordTimings) {
    final piece = word.text.trim();
    if (word.isWhitespace || piece.isEmpty) continue;
    final at = text.indexOf(piece, cursor);
    if (at < 0) return const [];
    cursor = at + piece.length;
    final start = word.startTimeMs;
    out
      ..add(start)
      ..add(word.endTimeMs < start ? start : word.endTimeMs)
      ..add(at)
      ..add(cursor);
  }
  return out;
}
