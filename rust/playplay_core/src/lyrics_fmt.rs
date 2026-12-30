//! Fast pure-Rust lyrics exporter (standard LRC, enhanced word-synced LRC,
//! and plain TXT).

use serde::Deserialize;
use std::fmt::Write as _;

#[derive(Debug, Deserialize)]
pub struct ExportWord {
    pub start_ms: i64,
    pub text: String,
    #[serde(default)]
    pub is_whitespace: bool,
}

#[derive(Debug, Deserialize)]
pub struct ExportLine {
    pub start_ms: i64,
    pub words: String,
    #[serde(default)]
    pub translation: String,
    #[serde(default)]
    pub pronunciation: String,
    #[serde(default)]
    pub word_timings: Vec<ExportWord>,
}

#[derive(Debug, Deserialize)]
pub struct ExportRequest {
    #[serde(default)]
    pub title: String,
    #[serde(default)]
    pub artist: String,
    #[serde(default)]
    pub album: String,
    #[serde(default)]
    pub source_label: String,
    /// `"lrc"`, `"enhancedLrc"`, or `"txt"`.
    pub format: String,
    #[serde(default = "default_true")]
    pub is_synced: bool,
    #[serde(default = "default_true")]
    pub include_translation: bool,
    #[serde(default)]
    pub include_pronunciation: bool,
    #[serde(default)]
    pub lines: Vec<ExportLine>,
}

fn default_true() -> bool {
    true
}

#[inline]
fn push_timestamp(out: &mut String, ms: i64) {
    let safe = if ms < 0 { 0u64 } else { ms as u64 };
    let minutes = safe / 60_000;
    let seconds = (safe % 60_000) / 1_000;
    let centis = (safe % 1_000) / 10;
    let _ = write!(out, "{minutes:02}:{seconds:02}.{centis:02}");
}

/// Formats lyrics from a JSON [ExportRequest] into LRC / enhanced LRC / TXT.
pub fn format_lyrics_json(json_str: &str) -> Result<String, String> {
    let req: ExportRequest =
        serde_json::from_str(json_str).map_err(|e| format!("invalid export json: {e}"))?;
    let is_txt = req.format == "txt" || !req.is_synced;
    let is_enhanced = req.format == "enhancedLrc";

    let mut out = String::with_capacity(req.lines.len() * 64 + 128);
    if !is_txt {
        let title = req.title.trim();
        if !title.is_empty() {
            let _ = writeln!(out, "[ti:{title}]");
        }
        let artist = req.artist.trim();
        if !artist.is_empty() {
            let _ = writeln!(out, "[ar:{artist}]");
        }
        let album = req.album.trim();
        if !album.is_empty() {
            let _ = writeln!(out, "[al:{album}]");
        }
        let src = req.source_label.trim();
        if src.is_empty() {
            out.push_str("[by:Flutify]\n\n");
        } else {
            let _ = writeln!(out, "[by:Flutify ({src})]\n");
        }
    }

    let mut ts = String::with_capacity(12);
    for line in &req.lines {
        let words = line.words.trim();
        let trans = if req.include_translation {
            line.translation.trim()
        } else {
            ""
        };
        let pron = if req.include_pronunciation {
            line.pronunciation.trim()
        } else {
            ""
        };
        if words.is_empty() && trans.is_empty() && pron.is_empty() {
            continue;
        }
        if is_txt {
            if !words.is_empty() {
                out.push_str(words);
                out.push('\n');
            }
            if !pron.is_empty() {
                out.push_str(pron);
                out.push('\n');
            }
            if !trans.is_empty() {
                out.push_str(trans);
                out.push('\n');
            }
            continue;
        }

        ts.clear();
        ts.push('[');
        push_timestamp(&mut ts, line.start_ms);
        ts.push(']');

        if is_enhanced && !line.word_timings.is_empty() {
            out.push_str(&ts);
            for w in &line.word_timings {
                if w.is_whitespace {
                    out.push_str(&w.text);
                } else {
                    out.push('<');
                    push_timestamp(&mut out, w.start_ms);
                    out.push('>');
                    out.push_str(&w.text);
                }
            }
            out.push('\n');
        } else {
            out.push_str(&ts);
            out.push_str(words);
            out.push('\n');
        }
        if !pron.is_empty() {
            out.push_str(&ts);
            out.push_str(pron);
            out.push('\n');
        }
        if !trans.is_empty() {
            out.push_str(&ts);
            out.push_str(trans);
            out.push('\n');
        }
    }

    while out.ends_with('\n') || out.ends_with('\r') {
        out.pop();
    }
    Ok(out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn formats_enhanced_and_standard_lrc() {
        let input = r#"{
            "title": "Song",
            "artist": "Artist",
            "album": "Album",
            "source_label": "AMLL",
            "format": "enhancedLrc",
            "is_synced": true,
            "include_translation": true,
            "include_pronunciation": false,
            "lines": [{
                "start_ms": 18500,
                "words": "Hello world",
                "translation": "Hola",
                "word_timings": [
                    {"start_ms": 18500, "text": "Hello", "is_whitespace": false},
                    {"start_ms": 19000, "text": " ", "is_whitespace": true},
                    {"start_ms": 19000, "text": "world", "is_whitespace": false}
                ]
            }]
        }"#;
        let out = format_lyrics_json(input).unwrap();
        assert!(out.contains("[by:Flutify (AMLL)]"));
        assert!(out.contains("[00:18.50]<00:18.50>Hello <00:19.00>world"));
        assert!(out.contains("[00:18.50]Hola"));
    }
}
