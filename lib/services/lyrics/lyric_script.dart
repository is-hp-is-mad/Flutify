/// Script detection: decides which language a piece of lyrics is in by the
/// writing system its characters belong to (Han / kana / Hangul / Latin ...).
///
/// It looks only at the glyphs, not the vocabulary, which is enough to tell
/// apart "Chinese / Japanese / Korean / Latin-alphabet languages / Cyrillic
/// ..." at that granularity; used to pick the original-language lyrics out
/// of LRCLIB's candidates (see `lrclib_selector.dart`).
library;

import '../../core/rust_core.dart';
import '../../src/rust/api/lyrics.dart' as rust;

/// Writing system (classified by UTF-16 code unit; everything except CJK
/// Extension B is in the BMP).
enum Script {
  han,
  kana,
  hangul,
  cyrillic,
  greek,
  thai,
  arabic,
  hebrew,
  latin,
  other,
}

/// Lyrics language (at script granularity): Latin-alphabet languages
/// (English / French / Spanish ...) all count as [latin].
enum LyricLang {
  zh,
  ja,
  ko,
  latin,
  cyrillic,
  greek,
  thai,
  arabic,
  hebrew,
  unknown,
}

/// The writing system a character belongs to; null for punctuation, digits
/// and whitespace.
Script? scriptOf(int c) {
  if ((c >= 0x41 && c <= 0x5A) || (c >= 0x61 && c <= 0x7A)) return Script.latin;
  if ((c >= 0x4E00 && c <= 0x9FFF) ||
      (c >= 0x3400 && c <= 0x4DBF) ||
      (c >= 0xF900 && c <= 0xFAFF)) {
    return Script.han;
  }
  if ((c >= 0x3040 && c <= 0x30FF) ||
      (c >= 0x31F0 && c <= 0x31FF) ||
      (c >= 0xFF66 && c <= 0xFF9F)) {
    return Script.kana;
  }
  if ((c >= 0xAC00 && c <= 0xD7AF) ||
      (c >= 0x1100 && c <= 0x11FF) ||
      (c >= 0x3130 && c <= 0x318F)) {
    return Script.hangul;
  }
  if (c >= 0x0400 && c <= 0x052F) return Script.cyrillic;
  if ((c >= 0x0370 && c <= 0x03FF) || (c >= 0x1F00 && c <= 0x1FFF)) {
    return Script.greek;
  }
  if (c >= 0x0E00 && c <= 0x0E7F) return Script.thai;
  if ((c >= 0x0600 && c <= 0x06FF) ||
      (c >= 0x0750 && c <= 0x077F) ||
      (c >= 0xFB50 && c <= 0xFDFF) ||
      (c >= 0xFE70 && c <= 0xFEFF)) {
    return Script.arabic;
  }
  if (c >= 0x0590 && c <= 0x05FF) return Script.hebrew;
  if ((c >= 0x00C0 && c <= 0x024F) || (c >= 0x1E00 && c <= 0x1EFF)) {
    return Script.latin;
  }
  if (_isOtherLetter(c)) return Script.other;
  return null;
}

/// Letter-like characters not covered above (Devanagari, Georgian, etc.).
/// Roughly judged by block, only used for the total count.
bool _isOtherLetter(int c) =>
    (c >= 0x0530 && c <= 0x058F) || // Armenian
    (c >= 0x0900 && c <= 0x0DFF) || // Indic scripts
    (c >= 0x0E80 && c <= 0x0FFF) || // Lao / Tibetan
    (c >= 0x10A0 && c <= 0x10FF) || // Georgian
    (c >= 0x1780 && c <= 0x17FF); // Khmer

/// Character counts per writing system in a piece of text.
class ScriptCounts {
  final List<int> _counts = List.filled(Script.values.length, 0);

  ScriptCounts.of(String text) {
    for (final c in text.codeUnits) {
      final s = scriptOf(c);
      if (s != null) _counts[s.index]++;
    }
  }

  int operator [](Script s) => _counts[s.index];

  int get total => _counts.fold(0, (a, b) => a + b);
}

/// Decides the language by "which scripts appear", for short text such as a
/// title / artist: any kana means Japanese, any Hangul means Korean, any Han
/// characters mean Chinese.
LyricLang detectLang(String text) {
  if (RustCore.ready) {
    try {
      final idx = rust.detectLyricLang(text: text);
      if (idx >= 0 && idx < LyricLang.values.length) {
        return LyricLang.values[idx];
      }
    } catch (_) {}
  }
  final c = ScriptCounts.of(text);
  if (c[Script.kana] > 0) return LyricLang.ja;
  if (c[Script.hangul] > 0) return LyricLang.ko;
  if (c[Script.han] > 0) return LyricLang.zh;
  if (c[Script.cyrillic] > 0) return LyricLang.cyrillic;
  if (c[Script.greek] > 0) return LyricLang.greek;
  if (c[Script.thai] > 0) return LyricLang.thai;
  if (c[Script.arabic] > 0) return LyricLang.arabic;
  if (c[Script.hebrew] > 0) return LyricLang.hebrew;
  if (c[Script.latin] > 0) return LyricLang.latin;
  return LyricLang.unknown;
}

/// The main language of the lyrics body: Japanese always mixes in kana, and
/// Korean / Chinese songs often mix in English, so it's decided by ratio
/// thresholds rather than simply taking the largest count.
LyricLang lyricLang(String text) {
  if (RustCore.ready) {
    try {
      final idx = rust.mainLyricLang(text: text);
      if (idx >= 0 && idx < LyricLang.values.length) {
        return LyricLang.values[idx];
      }
    } catch (_) {}
  }
  final c = ScriptCounts.of(text);
  final total = c.total;
  if (total < 1) return LyricLang.unknown;
  if (c[Script.kana] / total >= 0.05) return LyricLang.ja;
  if (c[Script.hangul] / total >= 0.15) return LyricLang.ko;
  if (c[Script.han] / total >= 0.15) return LyricLang.zh;
  const order = [
    (Script.latin, LyricLang.latin),
    (Script.cyrillic, LyricLang.cyrillic),
    (Script.greek, LyricLang.greek),
    (Script.thai, LyricLang.thai),
    (Script.arabic, LyricLang.arabic),
    (Script.hebrew, LyricLang.hebrew),
  ];
  var best = LyricLang.unknown;
  var bestN = 0;
  for (final (script, lang) in order) {
    if (c[script] > bestN) {
      bestN = c[script];
      best = lang;
    }
  }
  return best;
}

/// 0 ~ 100: how well the lyrics' script matches the target language. Scripts
/// that are both CJK get partial credit, to avoid arbitrary picks on ties.
/// Always 50 when the target language is unknown.
double langScore(LyricLang target, String text) {
  if (RustCore.ready) {
    try {
      return rust.scoreLyricLang(target: target.index, text: text);
    } catch (_) {}
  }
  final c = ScriptCounts.of(text);
  final total = c.total.toDouble();
  if (total < 1) return 0;
  double r(Script s) => c[s] / total;
  final han = r(Script.han),
      kana = r(Script.kana),
      hangul = r(Script.hangul),
      latin = r(Script.latin);
  final (double exact, double near) = switch (target) {
    LyricLang.zh => (han, kana + hangul),
    LyricLang.ja => (kana + han * 0.6, han * 0.4),
    LyricLang.ko => (hangul, han * 0.25),
    LyricLang.latin => (latin, r(Script.greek) * 0.2),
    LyricLang.cyrillic => (r(Script.cyrillic), 0),
    LyricLang.greek => (r(Script.greek), latin * 0.2),
    LyricLang.thai => (r(Script.thai), 0),
    LyricLang.arabic => (r(Script.arabic), 0),
    LyricLang.hebrew => (r(Script.hebrew), 0),
    LyricLang.unknown => (-1, 0),
  };
  if (exact < 0) return 50;
  final far = (1 - exact - near).clamp(0.0, 1.0);
  final m = exact + near * 0.5 - far * 0.5;
  return (m * 100).clamp(0.0, 100.0);
}

/// The dominant script class of a lyric line: 0 = CJK (Han / kana / Hangul),
/// 1 = Latin, 2 = Cyrillic, 3 = Greek, 4 = Thai, 5 = Arabic, 6 = Hebrew,
/// 7 = other; -1 when there are no letters. Used to detect translated
/// versions that pair a foreign language with Chinese.
int lineFamily(String text) {
  if (RustCore.ready) {
    try {
      return rust.lyricLineFamily(text: text);
    } catch (_) {}
  }
  final fam = List.filled(8, 0);
  var best = -1, bestN = 0;
  for (final c in text.codeUnits) {
    final s = scriptOf(c);
    if (s == null) continue;
    final f = switch (s) {
      Script.han || Script.kana || Script.hangul => 0,
      Script.latin => 1,
      Script.cyrillic => 2,
      Script.greek => 3,
      Script.thai => 4,
      Script.arabic => 5,
      Script.hebrew => 6,
      Script.other => 7,
    };
    fam[f]++;
    if (fam[f] > bestN) {
      bestN = fam[f];
      best = f;
    }
  }
  return best;
}
