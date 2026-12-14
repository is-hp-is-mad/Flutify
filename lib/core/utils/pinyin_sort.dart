import 'package:pinyin/pinyin.dart';

/// Comparator that sorts Chinese by pinyin (used for "Alphabetical" in the
/// library and elsewhere).
///
/// Chinese characters are converted to toneless pinyin and compared
/// lexicographically together with digits / letters / symbols; when the
/// pinyin is the same (homophones) or the strings are identical, it falls
/// back to comparing the lowercased originals, keeping the sort stable.
int compareByPinyin(String a, String b) {
  final ka = _sortKey(a);
  final kb = _sortKey(b);
  final cmp = ka.compareTo(kb);
  return cmp != 0 ? cmp : a.toLowerCase().compareTo(b.toLowerCase());
}

/// Sort key: Chinese characters -> toneless pinyin; other characters are kept
/// as is (all lowercased at the end).
///
/// Converted character by character (no phrase table): sorting only needs to
/// be stable and predictable, so polyphonic characters use their common
/// reading.
///
/// Results are cached per original string: one sort makes O(n log n)
/// comparisons, and the library sorts inside build, so without a cache every
/// rebuild would convert every title to pinyin all over again.
String _sortKey(String s) {
  if (s.isEmpty) return s;
  final cached = _sortKeys[s];
  if (cached != null) return cached;
  if (_sortKeys.length >= _sortKeyLimit) _sortKeys.clear();
  return _sortKeys[s] = _buildSortKey(s);
}

final Map<String, String> _sortKeys = {};
const int _sortKeyLimit = 8192;

String _buildSortKey(String s) {
  final sb = StringBuffer();
  for (final rune in s.runes) {
    final char = String.fromCharCode(rune);
    if (ChineseHelper.isChinese(char)) {
      final pinyin = PinyinHelper.convertToPinyinArray(
        char,
        PinyinFormat.WITHOUT_TONE,
      );
      sb.write(pinyin.isEmpty ? char : pinyin.first);
    } else {
      sb.write(char);
    }
  }
  return sb.toString().toLowerCase();
}

/// Convenience method: returns a new list sorted by pinyin (the original list
/// is left unchanged).
List<T> sortByPinyin<T>(List<T> items, String Function(T) titleOf) {
  final sorted = List<T>.of(items)
    ..sort((a, b) => compareByPinyin(titleOf(a), titleOf(b)));
  return sorted;
}
