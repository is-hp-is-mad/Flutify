import '../../core/rust_core.dart';
import '../../src/rust/api/lyrics.dart' as rust;
import 'lyric_script.dart';
import 'zh_script.dart';

/// Whether a candidate lyric's artist matches the current track.
enum ArtistMatch {
  /// At least one artist matches.
  match,

  /// Both sides use the same script but no artist matches: most likely a
  /// different song with the same title, so it can't be used.
  mismatch,

  /// Can't compare (one side is empty, or the scripts differ: Spotify
  /// localizes artist names, e.g. `周杰伦` vs "Jay Chou").
  unknown,
}

/// Artist matching: LRCLIB has many songs with the same title ("Rule The
/// World" alone has Take That, The Wanted, Kamelot...), so going only by
/// title and duration would pick someone else's song.
///
/// Rules:
/// - Split both sides into artists (separated by `,` `&` `/` `feat.` `ft.`
///   `x` `and` `、` etc.), and each artist into words (ignoring case and
///   punctuation);
/// - It's a match when every word of some artist on one side appears on the
///   other side ("GAMPER & DADONI" vs "Gamper, Dadoni", "Tiësto" vs "Tiësto,
///   Tears For Fears");
/// - Chinese is converted to Simplified first, so `周杰倫` and `周杰伦`
///   still match;
/// - When the scripts differ (Chinese name vs English name), no judgment is
///   made.
class ArtistMatcher {
  ArtistMatcher._();

  static final RegExp _separator = RegExp(
    r'\s*(?:,|&|/|;|\+|、|，|\bfeat\.?|\bft\.?|\bwith\b|\bx\b|\band\b|\bvs\.?)\s*',
    caseSensitive: false,
  );
  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

  static ArtistMatch compare(String queryArtist, String candidateArtist) {
    if (RustCore.ready) {
      final idx = rust.compareArtists(
        queryArtist: queryArtist,
        candidateArtist: candidateArtist,
      );
      return idx >= 0 && idx < ArtistMatch.values.length
          ? ArtistMatch.values[idx]
          : ArtistMatch.unknown;
    }
    final a = _normalize(queryArtist), b = _normalize(candidateArtist);
    if (a.isEmpty || b.isEmpty) return ArtistMatch.unknown;
    final langA = detectLang(a), langB = detectLang(b);
    if (langA == LyricLang.unknown || langA != langB) {
      return ArtistMatch.unknown;
    }

    final namesA = _names(a), namesB = _names(b);
    final wordsA = {for (final n in namesA) ...n},
        wordsB = {for (final n in namesB) ...n};
    bool covered(List<List<String>> names, Set<String> words) =>
        names.any((n) => n.every(words.contains));
    return covered(namesA, wordsB) || covered(namesB, wordsA)
        ? ArtistMatch.match
        : ArtistMatch.mismatch;
  }

  static String _normalize(String artist) {
    final text = artist.trim().toLowerCase();
    return ZhScript.countTraditional(text) > 0
        ? ZhScript.convert(text, toSimplified: true)
        : text;
  }

  /// List of artists, each a set of words; empty names are dropped.
  static List<List<String>> _names(String artist) => [
    for (final name in artist.split(_separator))
      if (_words(name) case final words when words.isNotEmpty) words,
  ];

  static List<String> _words(String name) =>
      name.split(_nonWord).where((w) => w.isNotEmpty).toList();
}
