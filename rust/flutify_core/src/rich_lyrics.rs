//! 富同步歌词（TTML / QRC / YRC / 增强 LRC）内部统一数据结构与公共辅助函数。

use crate::lrc::LyricLine as ParsedLrcLine;
use crate::lyric_script::{lyric_lang, LyricLang};

/// 对唱声部对齐方式（对应 Apple Music 7.0 `C4011x.s0`）。
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum RichLyricAlignment {
    /// 主声部（左对齐 / 85% 宽）。
    Start,
    /// 第二声部 / `Other`（右对齐 / 85% 宽）。
    End,
    /// 单人演唱 / `Group` 合唱 / 未标注声部（100% 全宽）。
    Full,
}

/// 单个逐字/逐音节时间片。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RichLyricWord {
    pub start_time_ms: i64,
    pub end_time_ms: i64,
    pub text: String,
    pub pronunciation: String,
    pub is_whitespace: bool,
}

/// 一行富同步歌词（含双端区间、逐字时间片、背景伴唱、译文、发音与声部对齐）。
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct RichLyricLine {
    pub start_time_ms: i64,
    pub end_time_ms: Option<i64>,
    /// 主唱完整拼接纯文本（供任务栏、蓝牙车机、无障碍与回退逐行模式直接读取）。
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

/// 整首富同步歌词解析结果。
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

/// 根据歌词正文推断 ISO 639-1 语言代码（未识别时返回 `"und"`）。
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

/// 将一串词曲署名行按常见分隔符拆成去重后的作者名列表（保留出现顺序）。
pub fn push_unique_songwriter(out: &mut Vec<String>, name: &str) {
    let cleaned = name.trim();
    if cleaned.is_empty() {
        return;
    }
    if !out.iter().any(|existing| existing == cleaned) {
        out.push(cleaned.to_string());
    }
}

/// 从形如 `"作词: 唐恬"` / `"Composer: A / B"` 的署名行中提取词曲作者名。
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

/// 判断译文/罗马音行是否为占位符（如 QQ 音乐常用的 `"//"`）。
pub fn is_placeholder_aux_text(text: &str) -> bool {
    let t = text.trim();
    t.is_empty() || t == "//"
}

/// 将按时间戳排列的辅助行（LRC 译文或罗马音）对齐到主歌词行。
///
/// 在 `tolerance_ms` 内选择时间差最小且尚未被占用的主行；同时间戳保持原顺序。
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

/// 将逐词发音时间片对齐到主唱/伴唱逐词列表（基于区间重叠与中点归属）。
///
/// 典型场景：日语单个汉字 `夢(1547,377)` 对应多个假名/罗马音 `yu(1547,223)` + `me(1771,152)`，
/// 按时间重叠将其拼接为 `"yu me"` 挂到 `夢` 上。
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

        // 1. 优先按最大区间重叠匹配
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

        // 2. 零时长或边界微小偏差时，退回中点包含 / 最近起点（<= 120ms）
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

    for (tw, parts) in target_words.iter_mut().zip(buckets.into_iter()) {
        if !parts.is_empty() {
            tw.pronunciation = parts.join(" ");
        }
    }
}
