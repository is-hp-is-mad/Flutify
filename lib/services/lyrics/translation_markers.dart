import '../../core/rust_core.dart';
import '../../src/rust/api/lyrics.dart' as rust;

/// Marker words for translated / romanized / bilingual lyrics: telltale strings
/// in the title / artist / album or in lyric credit lines. Shared by translated
/// version rejection (translation_filter.dart) and bilingual splitting
/// (translation_merge.dart).
class TranslationMarkers {
  TranslationMarkers._();

  static const List<String> words = [
    'translation',
    'translated',
    'romanization',
    'romanized',
    'romanised',
    'romaji', //
    'pronunciation', 'phonetic', 'pinyin',
    '翻譯',
    '翻译',
    '中譯',
    '中译',
    '羅馬音',
    '罗马音',
    '音譯',
    '音译',
    '空耳',
    '拼音',
    '注音',
    '對照',
    '对照',
  ];

  static bool hasMarker(String text) {
    if (text.isEmpty) return false;
    if (RustCore.ready) {
      return rust.hasTranslationMarker(text: text);
    }
    final low = text.toLowerCase();
    return words.any(low.contains);
  }

  /// Translation / production credit lines in the lyric body: a marker word
  /// followed directly by a colon or "by" (`中文翻译：xxx`, `歌词翻译 by xxx`,
  /// `译：xxx`, "Translated by xxx", "Translation: xxx", "by: xxx").
  ///
  /// Only the credit format counts, not whether a marker word appears: the
  /// lyrics themselves may sing "lost in translation", `对照` or `拼音`; those
  /// are lyric text and must not be stripped as credits.
  static bool isCreditLine(String text) {
    if (RustCore.ready) {
      return rust.isTranslationCreditLine(text: text);
    }
    final t = text.trim();
    if (t.isEmpty) return false;
    return _zhCredit.hasMatch(t) ||
        _enCredit.hasMatch(t) ||
        _byCredit.hasMatch(t);
  }

  /// `（中文）翻译：`, `歌词翻譯 by`, `译：`, `罗马音：`, ...; may have a leading
  /// bracket.
  static final RegExp _zhCredit = RegExp(
    r'^[\(（\[【]?\s*(?:中文|中|英文|日文|韩文|韓文|歌词|歌詞)?\s*'
    r'(?:翻譯|翻译|譯文|译文|中譯|中译|音譯|音译|羅馬音|罗马音|拼音|注音|對照|对照|空耳|譯|译)\s*'
    r'(?:[:：]|by\b)',
    caseSensitive: false,
  );

  /// "Translation: xxx", "Translated by xxx", "Lyrics translation by xxx",
  /// "Romaji: xxx".
  static final RegExp _enCredit = RegExp(
    r'^[\(\[]?\s*(?:lyrics?\s+)?(?:english\s+|chinese\s+)?'
    r'(?:translation|translated|romanization|romanized|romanised|romaji|pinyin)\s*(?:[:：]|by\b)',
    caseSensitive: false,
  );

  /// "by: xxx", `by：xxx` (the usual credit line on NetEase / in LRC files).
  static final RegExp _byCredit = RegExp(
    r'^[\(\[]?\s*by\s*[:：]',
    caseSensitive: false,
  );
}
