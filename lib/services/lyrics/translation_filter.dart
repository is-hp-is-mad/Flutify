import '../../core/rust_core.dart';
import '../../models/lyrics.dart';
import '../../src/rust/api/lyrics.dart' as rust;
import 'lrclib_candidate.dart';
import 'lyric_script.dart';
import 'translation_markers.dart';

/// Detects "translated / romanized" lyrics on LRCLIB: none of these are the
/// original lyrics, so they're never used. "Bilingual" versions (original +
/// translation at the same timestamp) are no longer excluded, since they can
/// be split into original + translation (see `translation_merge.dart`); this
/// only looks at mixed text and markers that can't be split into pairs.
///
/// Criteria (any one excludes):
/// 1. Title / artist / album carries a translation marker (ignored when the
///    title exactly matches the current track, so "Lost in Translation" isn't
///    wrongly rejected);
/// 2. The first 600 characters of the lyrics carry a translation marker
///    (common in credit lines like `中文翻译：xxx`);
/// 3. Two script groups each make up over 40% of the whole song and it can't
///    be split into line-by-line pairs (fully mixed, translation and original
///    timelines don't line up).
class TranslationFilter {
  TranslationFilter._();

  static bool hasMarker(String text) => TranslationMarkers.hasMarker(text);

  /// Returns true when these lyrics should be rejected. [title] is the current
  /// track name.
  static bool isRejected(LrclibCandidate c, String title) {
    final nameMatch =
        c.trackName.trim().toLowerCase() == title.trim().toLowerCase();
    if (!nameMatch &&
        hasMarker('${c.trackName} ${c.artistName} ${c.albumName}')) {
      return true;
    }
    // Splittable bilingual lyrics: the original shows as usual with the
    // translation alongside; not a "translated version"
    if (c.mergedLines != null) return false;
    final head = c.synced.length > 600 ? c.synced.substring(0, 600) : c.synced;
    if (hasMarker(head)) return true;
    return isMixed(c.lines);
  }

  /// Criterion 3: bilingual text mixed throughout the song (only reached when
  /// it's not line-by-line pairs and no translation could be split out).
  static bool isMixed(List<LyricLine> lines) {
    if (RustCore.ready) {
      return rust.isMixedScriptLines(lines: [for (final l in lines) l.words]);
    }
    var n = 0, cjk = 0, lat = 0, cyr = 0;
    for (final l in lines) {
      if (l.words.trim().isEmpty) continue;
      n++;
      final fam = lineFamily(l.words);
      if (fam == 0) {
        cjk++;
      } else if (fam == 1) {
        lat++;
      } else if (fam == 2) {
        cyr++;
      }
    }
    if (n < 4) return false;
    final big = [cjk, lat, cyr].where((k) => k * 5 >= n * 2).length;
    return big >= 2;
  }
}
