//! NetEase Cloud Music YRC word-synced lyrics parser.
//!
//! Protocol notes (`/api/song/lyric/v1`):
//! - Leading/trailing JSON metadata lines:
//!   `{"t":0,"c":[{"tx":"作词: "},{"tx":"唐恬",...}]}` -> songwriter credits
//!   are extracted;
//! - Word-synced lyric lines:
//!   `[lineStartMs,lineDurMs](wordStartMs,wordDurMs,0)词1(wordStartMs2,wordDurMs2,0)词2...`;
//! - The accompanying translation (`ytlrc` / `tlyric`) and romanization
//!   (`yromalrc` / `romalrc`) are standard LRC, aligned by line start time.

use crate::lrc;
use crate::rich_lyrics::{
    align_lrc_aux_lines, extract_songwriters_from_credit, infer_language, RichLyricAlignment,
    RichLyricLine, RichLyricWord, RichLyrics,
};

fn scan_u64(b: &[u8], start: usize) -> Option<(usize, i64)> {
    let mut p = start;
    while p < b.len() && b[p].is_ascii_digit() {
        p += 1;
    }
    if p == start {
        return None;
    }
    let val = std::str::from_utf8(&b[start..p]).ok()?.parse::<i64>().ok()?;
    Some((p, val))
}

/// Parses the `[lineStartMs,lineDurMs]` line header and returns
/// `(body start, start_ms, dur_ms)`.
fn parse_yrc_line_header(line: &str) -> Option<(usize, i64, i64)> {
    let b = line.as_bytes();
    if b.first() != Some(&b'[') {
        return None;
    }
    let (p1, start_ms) = scan_u64(b, 1)?;
    if b.get(p1) != Some(&b',') {
        return None;
    }
    let (p2, dur_ms) = scan_u64(b, p1 + 1)?;
    if b.get(p2) != Some(&b']') {
        return None;
    }
    Some((p2 + 1, start_ms, dur_ms))
}

/// Matches a YRC word tag `(startMs,durMs,0)` at `b[pos..]` (the two-part
/// `(startMs,durMs)` is also accepted).
fn match_yrc_word_tag(b: &[u8], pos: usize) -> Option<(usize, i64, i64)> {
    if b.get(pos) != Some(&b'(') {
        return None;
    }
    let (p1, start_ms) = scan_u64(b, pos + 1)?;
    if b.get(p1) != Some(&b',') {
        return None;
    }
    let (mut p2, dur_ms) = scan_u64(b, p1 + 1)?;
    if b.get(p2) == Some(&b',') {
        let (p3, _) = scan_u64(b, p2 + 1)?;
        p2 = p3;
    }
    if b.get(p2) != Some(&b')') {
        return None;
    }
    Some((p2 + 1, start_ms, dur_ms))
}

/// Parses a `{"t":0,"c":[{"tx":"作词: "},{"tx":"唐恬"}]}` metadata line.
fn try_parse_json_credit_line(trimmed: &str, songwriters: &mut Vec<String>) -> bool {
    if !(trimmed.starts_with('{') && trimmed.ends_with('}')) {
        return false;
    }
    let Ok(val) = serde_json::from_str::<serde_json::Value>(trimmed) else {
        return false;
    };
    let Some(arr) = val.get("c").and_then(|c| c.as_array()) else {
        return true; // Confirmed as a JSON metadata line; skip it rather than adding it to the
        // body
    };
    let mut text = String::new();
    for item in arr {
        if let Some(tx) = item.get("tx").and_then(|t| t.as_str()) {
            text.push_str(tx);
        }
    }
    extract_songwriters_from_credit(&text, songwriters);
    true
}

/// Parses NetEase YRC word-synced lyrics, optionally aligning
/// `translation_lrc` (`ytlrc`/`tlyric`) and `roma_lrc`
/// (`yromalrc`/`romalrc`).
pub fn parse_yrc(
    yrc: &str,
    translation_lrc: Option<&str>,
    roma_lrc: Option<&str>,
) -> RichLyrics {
    let mut lines: Vec<RichLyricLine> = Vec::new();
    let mut songwriters: Vec<String> = Vec::new();

    for raw in yrc.split('\n') {
        let line = raw.trim_end_matches('\r');
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        if try_parse_json_credit_line(trimmed, &mut songwriters) {
            continue;
        }
        let Some((rest_start, line_start, line_dur)) = parse_yrc_line_header(trimmed) else {
            continue;
        };
        let rest = &trimmed[rest_start..];
        let b = rest.as_bytes();

        // Scan the positions of every `(start,dur,0)` tag in this line
        let mut tags: Vec<(usize, usize, i64, i64)> = Vec::new();
        let mut cursor = 0usize;
        while cursor < b.len() {
            if b[cursor] == b'(' {
                if let Some((end_pos, w_start, w_dur)) = match_yrc_word_tag(b, cursor) {
                    tags.push((cursor, end_pos, w_start, w_dur));
                    cursor = end_pos;
                    continue;
                }
            }
            cursor += 1;
        }

        let mut word_timings: Vec<RichLyricWord> = Vec::new();
        // Keep the untimed prefix text before the first `(start,dur,0)` tag (such
        // as a singer label `女: `)
        if let Some(&(first_tag_start, _, first_w_start, _)) = tags.first() {
            if first_tag_start > 0 {
                let leading = rest[..first_tag_start].trim_start();
                if !leading.trim().is_empty() {
                    let prefix_start = line_start.max(0);
                    let prefix_end = first_w_start.max(prefix_start);
                    word_timings.push(RichLyricWord {
                        start_time_ms: prefix_start,
                        end_time_ms: prefix_end,
                        text: leading.to_string(),
                        pronunciation: String::new(),
                        is_whitespace: false,
                    });
                }
            }
        }
        for (idx, &(_, tag_end, w_start, w_dur)) in tags.iter().enumerate() {
            let next_start = tags.get(idx + 1).map_or(rest.len(), |t| t.0);
            let word_text = &rest[tag_end..next_start];
            if word_text.is_empty() {
                continue;
            }
            let start_ms = w_start.max(0);
            let end_ms = start_ms.saturating_add(w_dur.max(0));
            let is_ws = word_text.chars().all(|c| c.is_whitespace());
            word_timings.push(RichLyricWord {
                start_time_ms: start_ms,
                end_time_ms: end_ms,
                text: word_text.to_string(),
                pronunciation: String::new(),
                is_whitespace: is_ws,
            });
        }

        let full_text = if !word_timings.is_empty() {
            let mut s = String::new();
            for w in &word_timings {
                s.push_str(&w.text);
            }
            s.trim().to_string()
        } else {
            rest.trim().to_string()
        };

        let start_ms = line_start.max(0);
        let computed_end = start_ms.saturating_add(line_dur.max(0));
        let max_word_end = word_timings.iter().map(|w| w.end_time_ms).max();
        let end_time_ms = match max_word_end {
            Some(we) => Some(computed_end.max(we)),
            None => Some(computed_end),
        };

        lines.push(RichLyricLine {
            start_time_ms: start_ms,
            end_time_ms,
            words: full_text,
            translation: String::new(),
            pronunciation: String::new(),
            word_timings,
            background_words: Vec::new(),
            background_text: String::new(),
            background_translation: String::new(),
            background_pronunciation: String::new(),
            agent_id: None,
            alignment: RichLyricAlignment::Full,
        });
    }

    if lines.is_empty() {
        // If the input is actually standard LRC with a JSON header (some NetEase
        // songs' `lrc` also has a `{"t":0,"c":[...]}` header)
        let mut fallback = lrc::parse_enhanced_lrc(yrc);
        fallback.songwriters = songwriters;
        if let Some(t) = translation_lrc {
            let tlines = lrc::parse_lrc(t);
            align_lrc_aux_lines(&mut fallback.lines, &tlines, 500, |line, txt| {
                line.translation = txt.to_string();
            });
        }
        if let Some(r) = roma_lrc {
            let rlines = lrc::parse_lrc(r);
            align_lrc_aux_lines(&mut fallback.lines, &rlines, 500, |line, txt| {
                line.pronunciation = txt.to_string();
            });
        }
        return fallback;
    }

    lines.sort_by_key(|l| l.start_time_ms);

    if let Some(t) = translation_lrc {
        let tlines = lrc::parse_lrc(t);
        align_lrc_aux_lines(&mut lines, &tlines, 500, |line, txt| {
            line.translation = txt.to_string();
        });
    }
    if let Some(r) = roma_lrc {
        let rlines = lrc::parse_lrc(r);
        align_lrc_aux_lines(&mut lines, &rlines, 500, |line, txt| {
            line.pronunciation = txt.to_string();
        });
    }

    let has_words = lines.iter().any(|l| !l.word_timings.is_empty());
    let language = infer_language(&lines);
    RichLyrics {
        sync_type: if has_words {
            "SYLLABLE_SYNCED".to_string()
        } else {
            "LINE_SYNCED".to_string()
        },
        language,
        lines,
        songwriters,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_yrc_credits_words_translation_and_roma() {
        let yrc = r#"{"t":0,"c":[{"tx":"作词: "},{"tx":"唐恬","li":"http://example.com"}]}
{"t":1000,"c":[{"tx":"作曲: "},{"tx":"钱雷"}]}
{"t":2000,"c":[{"tx":"编曲: "},{"tx":"钱雷"}]}
[12300,3200](12300,400,0)愛(12700,350,0)し(13050,450,0)て(13500,600,0)る
[16000,2500](16000,500,0)Hello(16500,100,0) (16600,700,0)world (yeah) 🎶"#;

        let ytlrc = "[00:12.300]我爱你\n[00:16.050]你好世界";
        let yromalrc = "[00:12.300]a i shi te ru\n[00:16.000]he lo wo rld";

        let parsed = parse_yrc(yrc, Some(ytlrc), Some(yromalrc));
        assert_eq!(parsed.sync_type, "SYLLABLE_SYNCED");
        assert_eq!(parsed.songwriters, vec!["唐恬", "钱雷"]);
        assert_eq!(parsed.lines.len(), 2);

        let l0 = &parsed.lines[0];
        assert_eq!(l0.start_time_ms, 12300);
        assert_eq!(l0.end_time_ms, Some(15500));
        assert_eq!(l0.words, "愛してる");
        assert_eq!(l0.translation, "我爱你");
        assert_eq!(l0.pronunciation, "a i shi te ru");
        assert_eq!(l0.word_timings.len(), 4);
        assert_eq!(l0.word_timings[0].text, "愛");
        assert_eq!(l0.word_timings[0].start_time_ms, 12300);
        assert_eq!(l0.word_timings[0].end_time_ms, 12700);

        let l1 = &parsed.lines[1];
        assert_eq!(l1.words, "Hello world (yeah) 🎶");
        assert_eq!(l1.translation, "你好世界");
        assert_eq!(l1.word_timings.len(), 3);
        assert!(l1.word_timings[1].is_whitespace);
        assert_eq!(l1.word_timings[1].text, " ");
        assert_eq!(l1.word_timings[2].text, "world (yeah) 🎶");
    }

    #[test]
    fn handles_malformed_and_empty_yrc_without_panicking() {
        assert!(parse_yrc("", None, None).lines.is_empty());
        assert!(parse_yrc("{not json}\n[bad,line](x,y,z)abc", None, None)
            .lines
            .is_empty());
        // Unclosed brackets and an emoji boundary
        let weird = "[1000,500](1000,500,0)🌟(unclosed";
        let res = parse_yrc(weird, None, None);
        assert_eq!(res.lines.len(), 1);
        assert_eq!(res.lines[0].words, "🌟(unclosed");
    }

    #[test]
    fn preserves_untimed_leading_prefix_before_first_word_tag() {
        let yrc = "[1000,2000]女: (1200,500,0)Hello (1700,800,0)world";
        let res = parse_yrc(yrc, None, None);
        assert_eq!(res.sync_type, "SYLLABLE_SYNCED");
        assert_eq!(res.lines.len(), 1);
        let l = &res.lines[0];
        assert_eq!(l.words, "女: Hello world");
        assert_eq!(l.word_timings.len(), 3);
        assert_eq!(l.word_timings[0].text, "女: ");
        assert_eq!(l.word_timings[0].start_time_ms, 1000);
        assert_eq!(l.word_timings[0].end_time_ms, 1200);
        assert_eq!(l.word_timings[1].text, "Hello ");
        assert_eq!(l.word_timings[2].text, "world");
    }
}
