import '../../models/lyrics.dart';
import '../../models/lyrics_query.dart';
import 'lyrics_disk_cache.dart';

/// Lines use the original indices/timestamps, including empty instrumental
/// lines and repeated timestamps. Missing translations have empty words;
/// implementations return null for a miss and mark transient failures separately.
class TranslationSourceLookup {
  final List<LyricLine>? lines;
  final bool networkError;

  const TranslationSourceLookup(this.lines, {this.networkError = false});
}

/// Result of one line-level pronunciation / romanization lookup: [lines] has
/// the same length as the original (empty string for missing lines);
/// [networkError] distinguishes transient network errors from a definite "no
/// pronunciation".
class PronunciationSourceLookup {
  final List<String>? lines;
  final bool networkError;

  const PronunciationSourceLookup(this.lines, {this.networkError = false});
}

abstract interface class TranslationSource {
  LyricsProvider get provider;
  LyricsDiskCache? get cache;
  Future<TranslationSourceLookup> find(
    LyricsQuery query,
    List<LyricLine> originals,
  );
  Future<void> forget(LyricsQuery query);
}

/// A source that can provide external line-level pronunciation / romanization
/// (e.g. QQ `roma`, NetEase `romalrc`/`yromalrc`).
abstract interface class PronunciationSource {
  LyricsProvider get provider;

  /// Aligns pronunciation only from the just-hit session cache; never makes an
  /// extra network request.
  List<String>? cachedPronunciation(
    LyricsQuery query,
    List<LyricLine> originals,
  );

  /// Actively looks up and aligns line-level pronunciation (reusing the local
  /// cache).
  Future<PronunciationSourceLookup> findPronunciation(
    LyricsQuery query,
    List<LyricLine> originals,
  );
}
