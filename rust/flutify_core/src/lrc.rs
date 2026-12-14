//! LRC line-synced lyrics parsing: `[mm:ss.xx]歌词`, where a line may carry
//! several time tags (reused choruses).
//!
//! Lines without a time tag (metadata such as `[ar:…]`, plain text) are
//! ignored; results are sorted by time ascending.
//! Empty lyric lines are kept, marking an interlude / pause.

use crate::rich_lyrics::{
    infer_language, RichLyricAlignment, RichLyricLine, RichLyricWord, RichLyrics,
};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LyricLine {
    pub start_time_ms: i64,
    pub words: String,
}

/// Tries to match `open (\d+):(\d+(?:\.\d+)?) close` at `b[i..]`, returning
/// (end position, milliseconds).
fn match_bracket_tag(b: &[u8], i: usize, open: u8, close: u8) -> Option<(usize, i64)> {
    if b.get(i) != Some(&open) {
        return None;
    }
    let digits = |mut p: usize| {
        let s = p;
        while p < b.len() && b[p].is_ascii_digit() {
            p += 1;
        }
        (s, p)
    };
    let (ms, me) = digits(i + 1);
    if me == ms || b.get(me) != Some(&b':') {
        return None;
    }
    let (ss, mut se) = digits(me + 1);
    if se == ss {
        return None;
    }
    if b.get(se) == Some(&b'.') {
        let (fs, fe) = digits(se + 1);
        if fe > fs {
            se = fe;
        }
    }
    if b.get(se) != Some(&close) {
        return None;
    }
    let minutes: i64 = std::str::from_utf8(&b[ms..me]).ok()?.parse().ok()?;
    let seconds: f64 = std::str::from_utf8(&b[ss..se]).ok()?.parse().ok()?;
    Some((
        se + 1,
        minutes
            .checked_mul(60_000)?
            .checked_add((seconds * 1000.0).round() as i64)?,
    ))
}

/// Tries to match `\[(\d+):(\d+(?:\.\d+)?)\]` at `b[i..]`, returning
/// (end position, milliseconds).
fn match_tag(b: &[u8], i: usize) -> Option<(usize, i64)> {
    match_bracket_tag(b, i, b'[', b']')
}

/// Tries to match an enhanced LRC inline word tag `<mm:ss.xx>` at `b[i..]`,
/// returning (end position, milliseconds).
fn match_inline_word_tag(b: &[u8], i: usize) -> Option<(usize, i64)> {
    match_bracket_tag(b, i, b'<', b'>')
}

pub fn parse_lrc(lrc: &str) -> Vec<LyricLine> {
    let mut lines: Vec<LyricLine> = Vec::new();
    for raw in lrc.split('\n') {
        let line = raw.replace('\r', "");
        let b = line.as_bytes();
        let mut tags = Vec::new();
        let mut text = String::new();
        let (mut i, mut last) = (0usize, 0usize);
        while i < b.len() {
            if let Some((end, ms)) = match_tag(b, i) {
                text.push_str(&line[last..i]);
                tags.push(ms);
                i = end;
                last = end;
            } else {
                i += 1;
            }
        }
        if tags.is_empty() {
            continue;
        }
        text.push_str(&line[last..]);
        let text = text.trim().to_string();
        for ms in tags {
            lines.push(LyricLine { start_time_ms: ms, words: text.clone() });
        }
    }
    // Stable sort: lines at the same time keep their original order
    // (translation lines come after the original)
    lines.sort_by_key(|l| l.start_time_ms);
    lines
}

/// Parses enhanced LRC (supports inline `<mm:ss.xx>` word tags), degrading
/// gracefully to `LINE_SYNCED` when there are no inline tags.
pub fn parse_enhanced_lrc(lrc: &str) -> RichLyrics {
    struct RawEnhancedLine {
        start_time_ms: i64,
        explicit_end_ms: Option<i64>,
        words: String,
        word_timings: Vec<RichLyricWord>,
        has_trailing_open_word: bool,
    }

    let mut raw_lines: Vec<RawEnhancedLine> = Vec::new();

    for raw in lrc.split('\n') {
        let line = raw.replace('\r', "");
        let b = line.as_bytes();
        let mut line_tags: Vec<i64> = Vec::new();
        let mut body = String::new();
        let (mut i, mut last) = (0usize, 0usize);
        while i < b.len() {
            if let Some((end, ms)) = match_tag(b, i) {
                body.push_str(&line[last..i]);
                line_tags.push(ms);
                i = end;
                last = end;
            } else {
                i += 1;
            }
        }
        if line_tags.is_empty() {
            continue;
        }
        body.push_str(&line[last..]);

        // Scan inline `<mm:ss.xx>` word tags
        let bb = body.as_bytes();
        let mut inline_tags: Vec<(usize, usize, i64)> = Vec::new();
        let mut p = 0usize;
        while p < bb.len() {
            if let Some((end, ms)) = match_inline_word_tag(bb, p) {
                inline_tags.push((p, end, ms));
                p = end;
            } else {
                p += 1;
            }
        }

        if inline_tags.is_empty() {
            let text = body.trim().to_string();
            for ms in line_tags {
                raw_lines.push(RawEnhancedLine {
                    start_time_ms: ms,
                    explicit_end_ms: None,
                    words: text.clone(),
                    word_timings: Vec::new(),
                    has_trailing_open_word: false,
                });
            }
            continue;
        }

        let base_line_ms = line_tags[0];
        let mut base_words: Vec<RichLyricWord> = Vec::new();

        // Text before the first tag belongs to the line start -> first tag
        // time
        let leading = &body[..inline_tags[0].0];
        if !leading.trim().is_empty() {
            let trimmed_lead = leading.trim_start();
            let end_ms = inline_tags[0].2.max(base_line_ms);
            base_words.push(RichLyricWord {
                start_time_ms: base_line_ms,
                end_time_ms: end_ms,
                text: trimmed_lead.to_string(),
                pronunciation: String::new(),
                is_whitespace: trimmed_lead.chars().all(|c| c.is_whitespace()),
            });
        }

        let mut explicit_end_ms: Option<i64> = None;
        let mut has_trailing_open_word = false;

        for (idx, &(_, tag_end, w_start)) in inline_tags.iter().enumerate() {
            let next_start = inline_tags.get(idx + 1).map_or(body.len(), |t| t.0);
            let seg = &body[tag_end..next_start];
            let is_last_tag = idx + 1 == inline_tags.len();

            if is_last_tag && seg.trim().is_empty() {
                // A trailing empty tag (e.g. `world<00:13.20>`) gives an
                // explicit end time for the previous word and the line
                explicit_end_ms = Some(w_start);
                if let Some(prev) = base_words.last_mut() {
                    prev.end_time_ms = w_start.max(prev.start_time_ms);
                }
                continue;
            }
            if seg.is_empty() {
                continue;
            }
            let w_end = if let Some(&(_, _, next_ms)) = inline_tags.get(idx + 1) {
                next_ms.max(w_start)
            } else {
                has_trailing_open_word = true;
                w_start
            };
            let is_ws = seg.chars().all(|c| c.is_whitespace());
            base_words.push(RichLyricWord {
                start_time_ms: w_start,
                end_time_ms: w_end,
                text: seg.to_string(),
                pronunciation: String::new(),
                is_whitespace: is_ws,
            });
        }

        let mut plain = String::new();
        for w in &base_words {
            plain.push_str(&w.text);
        }
        let plain = plain.trim().to_string();

        for &tag_ms in &line_tags {
            let delta = tag_ms - base_line_ms;
            let shifted_words: Vec<RichLyricWord> = base_words
                .iter()
                .map(|w| RichLyricWord {
                    start_time_ms: w.start_time_ms.saturating_add(delta).max(0),
                    end_time_ms: w.end_time_ms.saturating_add(delta).max(0),
                    text: w.text.clone(),
                    pronunciation: String::new(),
                    is_whitespace: w.is_whitespace,
                })
                .collect();
            let shifted_end = explicit_end_ms.map(|e| e.saturating_add(delta).max(tag_ms));
            raw_lines.push(RawEnhancedLine {
                start_time_ms: tag_ms,
                explicit_end_ms: shifted_end,
                words: plain.clone(),
                word_timings: shifted_words,
                has_trailing_open_word,
            });
        }
    }

    raw_lines.sort_by_key(|l| l.start_time_ms);

    // For enhanced lines with no trailing closing tag, use the next line's
    // start (capped at +3000ms) as the last word's end time so the sweep can
    // finish
    let len = raw_lines.len();
    for i in 0..len {
        if raw_lines[i].has_trailing_open_word {
            let next_start = raw_lines.get(i + 1).map(|n| n.start_time_ms);
            if let Some(last_word) = raw_lines[i].word_timings.last_mut() {
                let fallback_end = match next_start {
                    Some(ns) if ns > last_word.start_time_ms => {
                        ns.min(last_word.start_time_ms.saturating_add(3000))
                    }
                    _ => last_word.start_time_ms.saturating_add(500),
                };
                last_word.end_time_ms = fallback_end;
            }
        }
    }

    let lines: Vec<RichLyricLine> = raw_lines
        .into_iter()
        .map(|r| RichLyricLine {
            start_time_ms: r.start_time_ms,
            end_time_ms: r.explicit_end_ms,
            words: r.words,
            translation: String::new(),
            pronunciation: String::new(),
            word_timings: r.word_timings,
            background_words: Vec::new(),
            background_text: String::new(),
            background_translation: String::new(),
            background_pronunciation: String::new(),
            agent_id: None,
            alignment: RichLyricAlignment::Full,
        })
        .collect();

    let has_words = lines.iter().any(|l| !l.word_timings.is_empty());
    let language = infer_language(&lines);
    RichLyrics {
        sync_type: if has_words {
            "SYLLABLE_SYNCED".to_string()
        } else if !lines.is_empty() {
            "LINE_SYNCED".to_string()
        } else {
            "UNSYNCED".to_string()
        },
        language,
        lines,
        songwriters: Vec::new(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pairs(v: &[LyricLine]) -> Vec<(i64, &str)> {
        v.iter().map(|l| (l.start_time_ms, l.words.as_str())).collect()
    }

    #[test]
    fn parses_tags_ignores_meta_and_sorts() {
        let l = parse_lrc("[ar:Someone]\n[00:02.50]second\r\n[00:01.00]first\nplain text\n[01:00]minute");
        assert_eq!(pairs(&l), vec![(1000, "first"), (2500, "second"), (60000, "minute")]);
    }

    #[test]
    fn multi_tag_expands_and_empty_line_kept() {
        let l = parse_lrc("[00:01.00][00:05.00]chorus\n[00:03.00]");
        assert_eq!(pairs(&l), vec![(1000, "chorus"), (3000, ""), (5000, "chorus")]);
    }

    #[test]
    fn same_timestamp_keeps_order() {
        let l = parse_lrc("[00:01.00]a\n[00:01.00]b");
        assert_eq!(pairs(&l), vec![(1000, "a"), (1000, "b")]);
    }

    #[test]
    fn empty_input() {
        assert!(parse_lrc("").is_empty());
    }

    #[test]
    fn tag_in_middle_and_cjk_text() {
        let l = parse_lrc("[00:10.5] 你好 [00:12.25]世界 ");
        assert_eq!(pairs(&l), vec![(10500, "你好 世界"), (12250, "你好 世界")]);
    }

    #[test]
    fn malformed_tags_are_text_not_tags() {
        assert!(parse_lrc("[00:xx]a\n[:12]b\n[00:12.]c").is_empty());
    }

    #[test]
    fn enhanced_lrc_parses_inline_word_tags_and_trailing_end() {
        let input = "[00:10.00]<00:10.00>Hello <00:10.50>world<00:11.20>\n\
                     [00:12.00]Lead <00:12.40>in\n\
                     [00:15.00]Plain line";
        let res = parse_enhanced_lrc(input);
        assert_eq!(res.sync_type, "SYLLABLE_SYNCED");
        assert_eq!(res.lines.len(), 3);

        let l0 = &res.lines[0];
        assert_eq!(l0.start_time_ms, 10_000);
        assert_eq!(l0.end_time_ms, Some(11_200));
        assert_eq!(l0.words, "Hello world");
        assert_eq!(l0.word_timings.len(), 2);
        assert_eq!(l0.word_timings[0].text, "Hello ");
        assert_eq!(l0.word_timings[0].start_time_ms, 10_000);
        assert_eq!(l0.word_timings[0].end_time_ms, 10_500);
        assert_eq!(l0.word_timings[1].text, "world");
        assert_eq!(l0.word_timings[1].start_time_ms, 10_500);
        assert_eq!(l0.word_timings[1].end_time_ms, 11_200);

        let l1 = &res.lines[1];
        assert_eq!(l1.words, "Lead in");
        assert_eq!(l1.end_time_ms, None);
        assert_eq!(l1.word_timings.len(), 2);
        assert_eq!(l1.word_timings[0].text, "Lead ");
        assert_eq!(l1.word_timings[0].end_time_ms, 12_400);
        assert_eq!(l1.word_timings[1].text, "in");
        assert_eq!(l1.word_timings[1].end_time_ms, 15_000);

        let l2 = &res.lines[2];
        assert_eq!(l2.words, "Plain line");
        assert!(l2.word_timings.is_empty());
    }

    #[test]
    fn enhanced_lrc_falls_back_to_line_synced_for_standard_lrc() {
        let res = parse_enhanced_lrc("[00:01.00]One\n[00:03.00]Two");
        assert_eq!(res.sync_type, "LINE_SYNCED");
        assert_eq!(res.lines.len(), 2);
        assert!(res.lines.iter().all(|l| l.word_timings.is_empty()));
    }
}
