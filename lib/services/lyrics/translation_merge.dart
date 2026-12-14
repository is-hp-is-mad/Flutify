import '../../core/rust_core.dart';
import '../../models/lyrics.dart';
import '../../src/rust/api/lyrics.dart' as rust;
import 'lyric_script.dart';
import 'translation_markers.dart';

/// Splits bilingual LRC into single lines of "original + translation".
///
/// Many lyrics libraries have a second, bilingual version of a song: original
/// and translation at the same timestamp (or a fraction of a second apart).
/// Instead of treating it as "translated version, unusable", splitting it gives
/// both: the original scrolls as usual and the translation goes into
/// [LyricLine.translation]. Returns null when no bilingual structure is
/// detected, and callers treat it as ordinary lyrics.
///
/// Pairing is by per-line script ([detectLang]): Latin vs Chinese, Japanese vs
/// Chinese, Chinese vs Korean... Japanese is told apart from Chinese by kana,
/// so an all-kanji Japanese line may share a script with the Chinese
/// translation and fail to pair; in that case both lines are kept as
/// originals, since an extra line is better than a lost one.
///
/// Which script is the original ([_pickOriginalTag]):
/// 1. The script that appears most often in paired groups;
/// 2. On a tie (standard bilingual LRC has one line of each per group, so it
///    always ties), prefer non-Chinese: this app's translation sources (LRCLIB
///    bilingual versions, NetEase tlyric) are almost always Chinese
///    translations, and "Chinese original + foreign translation" is rare.
///    Title / artist aren't used to decide: Spotify localizes artist names,
///    J-pop often uses English titles, and all-kanji Japanese titles would be
///    detected as Chinese;
/// 3. If still tied (e.g. Japanese + romaji + Chinese three-line groups), take
///    the script that more often comes first in its group.
///
/// Which scripts are translations ([_pickTranslationTags]): scripts that appear
/// as "non-original" in paired groups at least half as often as the most
/// frequent one. Other scripts that show up in only a few groups (e.g. an
/// English line sung within 0.5 s in a Japanese song) are real lyrics, kept as
/// their own lines and not absorbed into translations.
class TranslationMerge {
  TranslationMerge._();

  /// Tolerance for "same timestamp" (translations often share the original's
  /// timestamp or differ by a fraction of a second): adjacent lines within this
  /// of the previous line are grouped together.
  static const int _toleranceMs = 500;

  /// With many lines, one timestamp can stack an original plus several
  /// annotations (kana / romaji / translation); an original line gets at most
  /// two translation lines, joined together rather than each opening a new
  /// slot.
  static const int _maxTranslationLines = 2;

  /// Tries to split; returns null if it isn't bilingual. The returned line
  /// count equals the number of original lines (translation lines are
  /// absorbed).
  static List<LyricLine>? tryMerge(List<LyricLine> lines) {
    if (RustCore.ready) {
      final merged = rust.tryMergeBilingualLines(
        lines: [
          for (final l in lines)
            rust.LrcLine(startTimeMs: l.startTimeMs, words: l.words),
        ],
      );
      if (merged == null) return null;
      return [
        for (final m in merged)
          LyricLine(
            startTimeMs: m.startTimeMs,
            words: m.words,
            translation: m.translation,
          ),
      ];
    }
    // Group by time proximity (parsing already sorted stably, so lines at the
    // same timestamp keep their order): within the tolerance of the previous
    // line means same group. No fixed time buckets, since 01.24 and 01.26
    // would be split by a bucket boundary; within a group, pair by nearest time
    // (see [_mergeGroup]).
    // Blank lines mark instrumental breaks (shown as • • •), don't take part
    // in pairing and are kept as is;
    // translation credit lines (common at the start, `中文翻译：xxx`,
    // `歌词翻译 by xxx`) aren't lyrics and are removed
    final groups = <List<LyricLine>>[];
    final empties = <LyricLine>[];
    for (final l in lines) {
      if (l.words.trim().isEmpty) {
        empties.add(l);
        continue;
      }
      if (TranslationMarkers.isCreditLine(l.words)) continue;
      if (groups.isNotEmpty &&
          l.startTimeMs - groups.last.last.startTimeMs <= _toleranceMs) {
        groups.last.add(l);
      } else {
        groups.add([l]);
      }
    }

    // Bilingual detection: a group with at least two known scripts counts as
    // paired; the pair count is estimated as "lines in group − most lines of a
    // single script"
    var pairs = 0, nonEmpty = 0;
    for (final group in groups) {
      nonEmpty += group.length;
      final counts = _tagLineCounts(group);
      if (counts.length < 2) continue;
      final known = counts.values.fold(0, (a, b) => a + b);
      final top = counts.values.reduce((a, b) => a > b ? a : b);
      pairs += known - top;
    }
    if (pairs < 3 || pairs * 3 < nonEmpty) return null;

    final originalTag = _pickOriginalTag(groups);
    final translationTags = _pickTranslationTags(groups, originalTag);

    final merged = <LyricLine>[];
    for (final group in groups) {
      if (_tagLineCounts(group).length < 2) {
        // Several lines of the same script (two lines sung within 0.5 s in a
        // fast song) or undetectable script: keep line by line, they aren't
        // pairs
        merged.addAll(group);
        continue;
      }
      merged.addAll(_mergeGroup(group, originalTag, translationTags));
    }
    // Grouping may scramble the original order within 0.5 s; after merging,
    // put the break lines back and re-sort by time (stable sort)
    merged.addAll(empties);
    final indexed = merged.indexed.toList()
      ..sort((a, b) {
        final c = a.$2.startTimeMs.compareTo(b.$2.startTimeMs);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    final result = [for (final (_, line) in indexed) line];
    return result.isEmpty ? null : result;
  }

  /// All original text after splitting, joined (for language voting / scoring;
  /// originals only, no translations).
  static String originalText(List<LyricLine> lines) => lines
      .where((l) => l.words.trim().isNotEmpty)
      .map((l) => l.words)
      .join('\n');

  /// Line counts per known script in a group (lines without letters aren't
  /// counted).
  static Map<LyricLang, int> _tagLineCounts(List<LyricLine> group) {
    final counts = <LyricLang, int>{};
    for (final l in group) {
      final tag = detectLang(l.words);
      if (tag != LyricLang.unknown) counts[tag] = (counts[tag] ?? 0) + 1;
    }
    return counts;
  }

  /// Global script vote to decide the original script; rules in the class doc.
  static LyricLang _pickOriginalTag(List<List<LyricLine>> groups) {
    final presence = <LyricLang, int>{}; // How many paired groups it appears in
    final leading = <LyricLang, int>{}; // How many paired groups it leads
    for (final group in groups) {
      final tags = [
        for (final l in group) detectLang(l.words),
      ].where((t) => t != LyricLang.unknown).toList();
      if (tags.toSet().length < 2) continue;
      for (final tag in tags.toSet()) {
        presence[tag] = (presence[tag] ?? 0) + 1;
      }
      leading[tags.first] = (leading[tags.first] ?? 0) + 1;
    }
    var best = LyricLang.unknown;
    for (final tag in presence.keys) {
      if (best == LyricLang.unknown || _beats(tag, best, presence, leading)) {
        best = tag;
      }
    }
    return best;
  }

  /// The original script within a group: the global original script if there
  /// is one, otherwise (e.g. an English hook + Chinese translation inside a
  /// Japanese song) the script of the group's first line.
  static LyricLang _groupTag(List<LyricLang> tags, LyricLang originalTag) =>
      tags.contains(originalTag)
      ? originalTag
      : tags.firstWhere((t) => t != LyricLang.unknown);

  /// Global translation scripts; rules in the class doc.
  static Set<LyricLang> _pickTranslationTags(
    List<List<LyricLine>> groups,
    LyricLang originalTag,
  ) {
    final presence = <LyricLang, int>{};
    for (final group in groups) {
      final tags = [for (final l in group) detectLang(l.words)];
      final known = tags.where((t) => t != LyricLang.unknown).toSet();
      if (known.length < 2) continue;
      for (final tag in known.difference({_groupTag(tags, originalTag)})) {
        presence[tag] = (presence[tag] ?? 0) + 1;
      }
    }
    if (presence.isEmpty) return const {};
    final top = presence.values.reduce((a, b) => a > b ? a : b);
    return {
      for (final e in presence.entries)
        if (e.value * 2 >= top) e.key,
    };
  }

  static bool _beats(
    LyricLang a,
    LyricLang b,
    Map<LyricLang, int> presence,
    Map<LyricLang, int> leading,
  ) {
    final pa = presence[a] ?? 0, pb = presence[b] ?? 0;
    if (pa != pb) return pa > pb;
    // On a tie, Chinese is most likely the translation
    if ((a == LyricLang.zh) != (b == LyricLang.zh)) return b == LyricLang.zh;
    return (leading[a] ?? 0) > (leading[b] ?? 0);
  }

  /// Splits a paired group: lines in the original script each become their own
  /// original line, and lines in translation scripts attach by nearest time to
  /// an original line as its translation; lines in neither (the odd other
  /// language) are kept as standalone lyric lines.
  static List<LyricLine> _mergeGroup(
    List<LyricLine> group,
    LyricLang originalTag,
    Set<LyricLang> translationTags,
  ) {
    final tags = [for (final l in group) detectLang(l.words)];
    final groupTag = _groupTag(tags, originalTag);

    final originals = <int>[]; // indices into group
    final translations = <int, List<String>>{};
    final out = <LyricLine>[];
    for (var i = 0; i < group.length; i++) {
      if (tags[i] == groupTag) {
        originals.add(i);
        translations[i] = [];
      }
    }
    for (var i = 0; i < group.length; i++) {
      if (tags[i] == groupTag) continue;
      final l = group[i];
      // Lines without letters (only punctuation / music notes) aren't used as
      // translations, so decorative lines don't land in the translation slot;
      // lines in non-translation scripts are real lyrics
      if (tags[i] == LyricLang.unknown || !translationTags.contains(tags[i])) {
        out.add(LyricLine(startTimeMs: l.startTimeMs, words: l.words));
        continue;
      }
      // Pick the closest original line in time; on a tie, the one with fewer
      // translations, then the earlier one (two originals + two translations
      // at the same timestamp pair up in order)
      int? target;
      for (final o in originals) {
        if (translations[o]!.length >= _maxTranslationLines) continue;
        if (target == null) {
          target = o;
          continue;
        }
        final d = (group[o].startTimeMs - l.startTimeMs).abs();
        final bestD = (group[target].startTimeMs - l.startTimeMs).abs();
        if (d < bestD ||
            (d == bestD &&
                translations[o]!.length < translations[target]!.length)) {
          target = o;
        }
      }
      // Every original's translation slots are full: drop the extra annotation
      // lines (same as the old "take only the first two")
      if (target != null) translations[target]!.add(l.words);
    }
    for (final o in originals) {
      final l = group[o];
      out.add(
        LyricLine(
          startTimeMs: l.startTimeMs,
          words: l.words,
          translation: translations[o]!.join(' / '),
        ),
      );
    }
    return out;
  }
}
