//! Shared internal data structures and helpers for rich synced lyrics (TTML /
//! QRC / YRC / enhanced LRC).

use crate::lrc::LyricLine as ParsedLrcLine;
use crate::lyric_script::{lyric_lang, LyricLang};

/// Duet voice alignment (maps to Apple Music 7.0 `C4011x.s0`).
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RichLyricAlignment {
    /// Main voice (left-aligned / 85% width).
    Start,
    /// Second voice / `Other` (right-aligned / 85% width).
    End,
    /// Solo / `Group` chorus / no voice marked (100% full width).
    Full,
}

/// A single word / syllable timing slice.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RichLyricWord {
    pub start_time_ms: i64,
    pub end_time_ms: i64,
    pub text: String,
    pub pronunciation: String,
    pub is_whitespace: bool,
}

/// One line of rich synced lyrics (with start and end, per-word timing
/// slices, background vocals, translation, pronunciation and voice
/// alignment).
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RichLyricLine {
    pub start_time_ms: i64,
    pub end_time_ms: Option<i64>,
    /// Full concatenated plain text of the lead vocal (read directly by the
    /// taskbar, Bluetooth car units, accessibility and the line-by-line
    /// fallback mode).
    pub words: String,
    pub translation: String,
    pub pronunciation: String,
    pub word_timings: Vec<RichLyricWord>,
    pub background_words: Vec<RichLyricWord>,
    pub background_text: String,
    pub background_translation: String,
    pub background_pronunciation: String,
    pub agent_id: Option<String>,
    pub alignment: RichLyricAlignment,
}

/// Parse result for a whole song's rich synced lyrics.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RichLyrics {
    /// `'SYLLABLE_SYNCED'` / `'LINE_SYNCED'` / `'UNSYNCED'`
    pub sync_type: String,
    pub language: String,
    pub lines: Vec<RichLyricLine>,
    pub songwriters: Vec<String>,
}

impl RichLyrics {
    pub fn empty() -> Self {
        Self {
            sync_type: "UNSYNCED".to_string(),
            language: "und".to_string(),
            lines: Vec::new(),
            songwriters: Vec::new(),
        }
    }
}

/// Infers an ISO 639-1 language code from the lyrics body (`"und"` when
/// unrecognized).
pub fn infer_language(lines: &[RichLyricLine]) -> String {
    let mut combined = String::new();
    for line in lines {
        if !line.words.trim().is_empty() {
            if !combined.is_empty() {
                combined.push('\n');
            }
            combined.push_str(&line.words);
        }
    }
    match lyric_lang(&combined) {
        LyricLang::Zh => "zh".to_string(),
        LyricLang::Ja => "ja".to_string(),
        LyricLang::Ko => "ko".to_string(),
        _ => "und".to_string(),
    }
}

/// Splits a string of lyricist / composer credit lines on common separators
/// into a deduplicated list of names (keeping the order of appearance).
pub fn push_unique_songwriter(out: &mut Vec<String>, name: &str) {
    let cleaned = name.trim();
    if cleaned.is_empty() {
        return;
    }
    if !out.iter().any(|existing| existing == cleaned) {
        out.push(cleaned.to_string());
    }
}

/// Extracts lyricist / composer names from credit lines like
/// `"作词: 唐恬"` / `"Composer: A / B"`.
pub fn extract_songwriters_from_credit(credit_line: &str, out: &mut Vec<String>) -> bool {
    let trimmed = credit_line.trim();
    if trimmed.is_empty() {
        return false;
    }
    let sep_idx = trimmed.find([':', '：']);
    let Some(idx) = sep_idx else {
        return false;
    };
    let label = trimmed[..idx].trim();
    let label_lower = label.to_ascii_lowercase();
    let is_songwriter = matches!(
        label,
        "作词" | "作曲" | "词" | "曲" | "填词" | "谱曲" | "词曲" | "作詞" | "詞" | "詞曲"
    ) || matches!(
        label_lower.as_str(),
        "lyrics"
            | "lyric"
            | "lyricist"
            | "composer"
            | "written by"
            | "songwriter"
            | "songwriters"
            | "words"
            | "music"
            | "words by"
            | "music by"
    );
    if !is_songwriter {
        return false;
    }
    let sep_len = trimmed[idx..].chars().next().map_or(1, char::len_utf8);
    let rest = trimmed[idx + sep_len..].trim();
    if rest.is_empty() {
        return false;
    }
    let before = out.len();
    for part in rest.split(['/', '、', ',', '，', '&', ';', '；']) {
        push_unique_songwriter(out, part);
    }
    out.len() > before
}

/// Whether a translation / romanization line is a placeholder (e.g. the
/// `"//"` QQ Music often uses).
pub fn is_placeholder_aux_text(text: &str) -> bool {
    let t = text.trim();
    t.is_empty() || t == "//"
}

/// Aligns time-stamped auxiliary lines (LRC translation or romanization) to
/// the main lyrics lines.
///
/// Within `tolerance_ms`, picks the unclaimed main line with the smallest
/// time difference; lines with the same timestamp keep their original order.
pub fn align_lrc_aux_lines<F>(
    target_lines: &mut [RichLyricLine],
    aux_lines: &[ParsedLrcLine],
    tolerance_ms: i64,
    mut apply: F,
) where
    F: FnMut(&mut RichLyricLine, &str),
{
    if target_lines.is_empty() || aux_lines.is_empty() {
        return;
    }
    let mut claimed = vec![false; target_lines.len()];
    for aux in aux_lines {
        if is_placeholder_aux_text(&aux.words) {
            continue;
        }
        let mut best_idx: Option<usize> = None;
        let mut best_diff = tolerance_ms + 1;
        for (i, line) in target_lines.iter().enumerate() {
            if claimed[i] {
                continue;
            }
            let diff = (line.start_time_ms - aux.start_time_ms).abs();
            if diff <= tolerance_ms && diff < best_diff {
                best_diff = diff;
                best_idx = Some(i);
                if diff == 0 {
                    break;
                }
            }
        }
        if let Some(idx) = best_idx {
            claimed[idx] = true;
            apply(&mut target_lines[idx], aux.words.trim());
        }
    }
}

/// Aligns per-word pronunciation slices to the lead / background vocal word
/// lists (by span overlap and midpoint ownership).
///
/// Typical case: a single Japanese kanji `夢(1547,377)` maps to several kana /
/// romaji slices `yu(1547,223)` + `me(1771,152)`, which are joined by time
/// overlap into `"yu me"` and attached to `夢`.
pub fn align_word_pronunciations(target_words: &mut [RichLyricWord], pron_words: &[RichLyricWord]) {
    if target_words.is_empty() || pron_words.is_empty() {
        return;
    }
    let mut buckets: Vec<Vec<String>> = vec![Vec::new(); target_words.len()];

    for pw in pron_words {
        if pw.is_whitespace {
            continue;
        }
        let token = pw.text.trim();
        if token.is_empty() {
            continue;
        }
        let p_start = pw.start_time_ms;
        let p_end = pw.end_time_ms.max(p_start);
        let p_mid = p_start + (p_end - p_start) / 2;

        // 1. Prefer the match with the largest span overlap
        let mut best_idx: Option<usize> = None;
        let mut best_overlap: i64 = 0;
        for (i, tw) in target_words.iter().enumerate() {
            if tw.is_whitespace || tw.text.trim().is_empty() {
                continue;
            }
            let t_start = tw.start_time_ms;
            let t_end = tw.end_time_ms.max(t_start);
            let overlap = (p_end.min(t_end) - p_start.max(t_start)).max(0);
            if overlap > best_overlap {
                best_overlap = overlap;
                best_idx = Some(i);
            }
        }

        // 2. For zero duration or tiny boundary offsets, fall back to
        // midpoint containment / nearest start (<= 120ms)
        if best_idx.is_none() {
            let mut best_dist = 121i64;
            for (i, tw) in target_words.iter().enumerate() {
                if tw.is_whitespace || tw.text.trim().is_empty() {
                    continue;
                }
                let t_start = tw.start_time_ms;
                let t_end = tw.end_time_ms.max(t_start);
                if p_mid >= t_start && p_mid <= t_end {
                    best_idx = Some(i);
                    break;
                }
                let dist = (tw.start_time_ms - p_start).abs();
                if dist < best_dist {
                    best_dist = dist;
                    best_idx = Some(i);
                }
            }
        }

        if let Some(idx) = best_idx {
            buckets[idx].push(token.to_string());
        }
    }

    for (tw, parts) in target_words.iter_mut().zip(buckets) {
        if !parts.is_empty() {
            tw.pronunciation = parts.join(" ");
        }
    }
}
