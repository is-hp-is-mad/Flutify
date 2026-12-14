import '../../core/rust_core.dart';
import '../../models/lyrics.dart';
import '../../src/rust/api/lyrics.dart' as rust;
import 'rich_lyrics_mapper.dart';

/// Parser for line-synced LRC lyrics: `[mm:ss.xx]lyrics`; a line may carry
/// several time tags (reused choruses).
///
/// Lines without time tags (metadata like `[ar:…]`, plain text) are ignored;
/// results are in ascending time order.
/// Empty lyric lines are kept and mean an interlude / pause (same as empty
/// lines in Spotify's synced lyrics).
/// [parseEnhanced] also parses enhanced LRC with inline `<mm:ss.xx>` word
/// tags.
class LrcParser {
  LrcParser._();

  static final RegExp _tag = RegExp(r'\[(\d+):(\d+(?:\.\d+)?)\]');

  static List<LyricLine> parse(String lrc) {
    if (lrc.isEmpty) return const [];
    if (RustCore.ready) {
      try {
        return [
          for (final l in rust.parseLrc(lrc: lrc))
            LyricLine(startTimeMs: l.startTimeMs.toInt(), words: l.words),
        ];
      } catch (_) {
        // Fall back to the Dart implementation below
      }
    }
    return _parseDart(lrc);
  }

  /// Parses enhanced LRC (with inline `<mm:ss.xx>` word tags); returns
  /// `SYLLABLE_SYNCED` when word tags are present, and plain LRC gracefully
  /// degrades to `LINE_SYNCED`.
  static SpotifyLyrics parseEnhanced(
    String lrc, {
    LyricsProvider provider = LyricsProvider.lrclib,
  }) {
    if (lrc.isEmpty) {
      return SpotifyLyrics(syncType: 'UNSYNCED', provider: provider);
    }
    if (RustCore.ready) {
      try {
        final dto = rust.parseEnhancedLrc(lrcText: lrc);
        return RichLyricsMapper.fromDto(dto, provider: provider) ??
            SpotifyLyrics(syncType: 'UNSYNCED', provider: provider);
      } catch (_) {
        // Fall back to the pure Dart implementation
      }
    }
    return RichLyricsMapper.parseEnhancedLrcDart(lrc, provider: provider);
  }

  static List<LyricLine> _parseDart(String lrc) {
    final lines = <LyricLine>[];
    for (final raw in lrc.split('\n')) {
      final line = raw.replaceAll('\r', '');
      final tags = _tag.allMatches(line).toList();
      if (tags.isEmpty) continue;
      final text = line.replaceAll(_tag, '').trim();
      for (final t in tags) {
        final ms =
            int.parse(t.group(1)!) * 60000 +
            (double.parse(t.group(2)!) * 1000).round();
        lines.add(LyricLine(startTimeMs: ms, words: text));
      }
    }
    // Stable sort: multiple lines at the same timestamp keep their original
    // order (translation lines come after the original)
    final indexed = lines.indexed.toList()
      ..sort((a, b) {
        final c = a.$2.startTimeMs.compareTo(b.$2.startTimeMs);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    return [for (final (_, line) in indexed) line];
  }
}
