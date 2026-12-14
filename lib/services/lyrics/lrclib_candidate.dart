import '../../models/lyrics.dart';
import 'lrc_parser.dart';
import 'translation_merge.dart';

/// One lyrics record returned by LRCLIB (`/api/get` returns a single object,
/// `/api/search` an array).
///
/// Only records with synced lyrics (`syncedLyrics`) are kept: Spotify
/// already has plain-text lyrics itself; the point of filling in is the
/// timeline.
class LrclibCandidate {
  final String trackName;
  final String artistName;
  final String albumName;
  final String synced;

  /// Duration (seconds), 0 when unknown.
  final double duration;
  final bool instrumental;

  /// Parsed lyric lines (empty for instrumentals); supports enhanced LRC
  /// inline `<mm:ss.xx>` word tags.
  late final List<LyricLine> lines = instrumental
      ? const []
      : LrcParser.parseEnhanced(synced).lines;

  /// Lyric lines after splitting bilingual pairs (translations stored in
  /// [LyricLine.translation]); null when it isn't a paired structure.
  /// The selector's language voting / scoring and the final display all go
  /// by the split result.
  late final List<LyricLine>? mergedLines = lines.isEmpty
      ? null
      : TranslationMerge.tryMerge(lines);

  /// All original lines after splitting (the raw lyrics when there's no
  /// paired structure). Language voting and scoring only look at the
  /// original, not the translation.
  late final String originalText = TranslationMerge.originalText(
    mergedLines ?? lines,
  );

  /// Judged to be a translated / transliterated / fully mixed version
  /// (written by the selector; bilingual pairs don't count, see
  /// [mergedLines]).
  bool rejected = false;

  LrclibCandidate({
    required this.trackName,
    this.artistName = '',
    this.albumName = '',
    required this.synced,
    this.duration = 0,
    this.instrumental = false,
  });

  /// Parses a single record; returns null when it has no synced lyrics and
  /// isn't marked instrumental, or when the structure is wrong.
  ///
  /// Instrumental records (`instrumental: true`, usually without a lyrics
  /// field) must be kept too: the selector uses them to decide "this song is
  /// instrumental", so an instrumental isn't forced onto lyrics of a
  /// same-name song.
  static LrclibCandidate? fromJson(Object? json) {
    if (json is! Map) return null;
    final instrumental = json['instrumental'] == true;
    final synced = json['syncedLyrics'];
    if ((synced is! String || synced.isEmpty) && !instrumental) return null;
    String str(String key) => json[key] is String ? json[key] as String : '';
    final duration = json['duration'];
    return LrclibCandidate(
      trackName: str('trackName'),
      artistName: str('artistName'),
      albumName: str('albumName'),
      synced: synced is String ? synced : '',
      duration: duration is num ? duration.toDouble() : 0,
      instrumental: instrumental,
    );
  }

  /// Parses a `/api/get` (object) or `/api/search` (array) response.
  static List<LrclibCandidate> listFrom(Object? json) {
    final items = json is List ? json : [json];
    return [for (final item in items) ?fromJson(item)];
  }
}
