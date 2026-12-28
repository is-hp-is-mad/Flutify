import '../../models/lyrics.dart';

/// A piece of a lyric line that fits a status bar chip.
typedef LyricChunk = ({int startMs, String text});

/// Cuts lyric lines into the short pieces shown in a status bar chip, each
/// starting when it is sung.
abstract final class LyricChunks {
  /// Room in the chip, in widths of a Latin letter; a CJK character takes two.
  /// Longer text would be cut off by the system, or replaced by the icon.
  static const int maxWidth = 10;

  /// The system drops updates that come too fast, so quick words are kept
  /// together even if the end of the piece is then cut off.
  static const int minDurationMs = 400;

  /// Time a letter width takes when the line has no word timings.
  static const int _msPerWidth = 180;

  /// [endMs] is when the next line starts, if there is one.
  static List<LyricChunk> split(LyricLine line, {int? endMs}) {
    final units = line.hasWordTimings
        ? _timedUnits(line)
        : _estimatedUnits(line, endMs);
    final chunks = <LyricChunk>[];
    var text = '';
    var startMs = line.startTimeMs;
    for (final unit in units) {
      final next = '$text${unit.text}';
      if (text.trim().isNotEmpty &&
          width(next.trim()) > maxWidth &&
          unit.startMs - startMs >= minDurationMs) {
        chunks.add((startMs: startMs, text: text.trim()));
        text = unit.text.trimLeft();
        startMs = unit.startMs;
      } else {
        text = next;
      }
    }
    if (text.trim().isNotEmpty) {
      chunks.add((startMs: startMs, text: text.trim()));
    }
    return chunks;
  }

  static int width(String text) {
    var sum = 0;
    for (final rune in text.runes) {
      sum += _isWide(rune) ? 2 : 1;
    }
    return sum;
  }

  /// Hangul, kana, CJK ideographs and full-width forms.
  static bool _isWide(int rune) =>
      (rune >= 0x1100 && rune <= 0x115f) ||
      (rune >= 0x2e80 && rune <= 0xa4cf) ||
      (rune >= 0xac00 && rune <= 0xd7a3) ||
      (rune >= 0xf900 && rune <= 0xfaff) ||
      (rune >= 0xff00 && rune <= 0xff60) ||
      rune >= 0x20000;

  static Iterable<LyricChunk> _timedUnits(LyricLine line) sync* {
    var startMs = line.startTimeMs;
    for (final word in line.wordTimings) {
      if (!word.isWhitespace) startMs = word.startTimeMs;
      yield (startMs: startMs, text: word.text);
    }
  }

  /// Line-synced lyrics: words are spread evenly over the time the line is
  /// likely to take.
  static Iterable<LyricChunk> _estimatedUnits(
    LyricLine line,
    int? endMs,
  ) sync* {
    final words = _words(line.words);
    final total = width(line.words);
    if (total == 0) return;
    var duration = total * _msPerWidth;
    final end = line.endTimeMs ?? endMs;
    if (end != null) duration = duration.clamp(0, end - line.startTimeMs);
    var done = 0;
    for (final word in words) {
      yield (startMs: line.startTimeMs + duration * done ~/ total, text: word);
      done += width(word);
    }
  }

  /// CJK breaks anywhere, other scripts after a space.
  static Iterable<String> _words(String text) sync* {
    final word = StringBuffer();
    for (final rune in text.runes) {
      final char = String.fromCharCode(rune);
      if (_isWide(rune)) {
        if (word.isNotEmpty) yield word.toString();
        word.clear();
        yield char;
        continue;
      }
      word.write(char);
      if (char == ' ') {
        yield word.toString();
        word.clear();
      }
    }
    if (word.isNotEmpty) yield word.toString();
  }
}
