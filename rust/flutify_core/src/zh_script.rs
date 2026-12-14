//! Phrase-level disambiguating Simplified/Traditional Chinese conversion and
//! detection, built on OpenCC (`zhconv`'s double-array Aho-Corasick prefix
//! automaton).
//!
//! Uses the `Variant::ZhHans` (`t2s`) and `Variant::ZhHant` (`s2t`) glyph
//! disambiguation modes:
//! - Correctly handles one-simplified-to-many-traditional ambiguous phrases
//!   (e.g. `白发 / 出发`, `背后 / 皇后`, `心里 / 千里`, `眼泪干了 / 骨干`);
//! - Does not substitute regional idioms (the lyricist's original wording is
//!   never swapped for another region's synonym).

use zhconv::{zhconv, Variant};

/// Number of Traditional-only characters (characters that change after
/// OpenCC `ZhHans` conversion).
pub fn count_traditional(text: &str) -> usize {
    if text.is_empty() {
        return 0;
    }
    let simp = zhconv(text, Variant::ZhHans);
    text.chars().zip(simp.chars()).filter(|(a, b)| a != b).count()
}

/// Number of Simplified-only characters (characters that change after
/// OpenCC `ZhHant` conversion).
pub fn count_simplified(text: &str) -> usize {
    if text.is_empty() {
        return 0;
    }
    let trad = zhconv(text, Variant::ZhHant);
    text.chars().zip(trad.chars()).filter(|(a, b)| a != b).count()
}

/// Phrase-level disambiguating conversion: `to_simplified = true` converts to
/// Simplified (`ZhHans`), `false` to Traditional (`ZhHant`).
pub fn convert(text: &str, to_simplified: bool) -> String {
    if text.is_empty() {
        return String::new();
    }
    let target = if to_simplified {
        Variant::ZhHans
    } else {
        Variant::ZhHant
    };
    zhconv(text, target)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn disambiguates_one_to_many_phrases() {
        assert_eq!(convert("白发苍苍，准备出发", false), "白髮蒼蒼，準備出發");
        assert_eq!(convert("皇后的背后", false), "皇后的背後");
        assert_eq!(convert("心里千里之外", false), "心裏千里之外");
        assert_eq!(convert("說話的時候", true), "说话的时候");
        assert_eq!(convert("陳奕迅", true), "陈奕迅");
    }

    #[test]
    fn counts_traditional_and_simplified() {
        assert!(count_traditional("說話的時候") >= 2);
        assert_eq!(count_simplified("說話的時候"), 0);
        assert!(count_simplified("说话的时候") >= 2);
        assert_eq!(count_traditional("说话的时候"), 0);
    }
}
