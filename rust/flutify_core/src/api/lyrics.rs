use crate::artist_match;
use crate::lrc::{self, LyricLine as ParsedLine};
use crate::lyric_script::{self, LyricLang};
use crate::lyrics_title;
use crate::qrc;
use crate::rich_lyrics::{RichLyricAlignment, RichLyricLine, RichLyricWord, RichLyrics};
use crate::translation_markers;
use crate::translation_merge;
use crate::ttml;
use crate::yrc;
use crate::zh_script;

/// One line of synced lyrics (`start_time_ms` in milliseconds).
pub struct LrcLine {
    pub start_time_ms: i64,
    pub words: String,
}

/// A split bilingual lyrics line (original + translation).
pub struct BilingualLine {
    pub start_time_ms: i64,
    pub words: String,
    pub translation: String,
}

/// Duet voice alignment DTO (maps to Dart `LyricAlignment`).
pub enum RichLyricAlignmentDto {
    Start,
    End,
    Full,
}

/// DTO for a single word / syllable timing slice.
pub struct RichLyricWordDto {
    pub start_time_ms: i64,
    pub end_time_ms: i64,
    pub text: String,
    pub pronunciation: String,
    pub is_whitespace: bool,
}

/// DTO for one line of rich synced lyrics (with span end, per-word timing
/// slices, background vocals, translation, pronunciation and duet voice).
pub struct RichLyricLineDto {
    pub start_time_ms: i64,
    pub end_time_ms: Option<i64>,
    pub words: String,
    pub translation: String,
    pub pronunciation: String,
    pub word_timings: Vec<RichLyricWordDto>,
    pub background_words: Vec<RichLyricWordDto>,
    pub background_text: String,
    pub background_translation: String,
    pub background_pronunciation: String,
    pub agent_id: Option<String>,
    pub alignment: RichLyricAlignmentDto,
}

/// DTO for a whole parsed set of rich synced lyrics.
pub struct RichLyricsDto {
    pub sync_type: String,
    pub language: String,
    pub lines: Vec<RichLyricLineDto>,
    pub songwriters: Vec<String>,
}

fn map_word(w: RichLyricWord) -> RichLyricWordDto {
    RichLyricWordDto {
        start_time_ms: w.start_time_ms,
        end_time_ms: w.end_time_ms,
        text: w.text,
        pronunciation: w.pronunciation,
        is_whitespace: w.is_whitespace,
    }
}

fn map_alignment(a: RichLyricAlignment) -> RichLyricAlignmentDto {
    match a {
        RichLyricAlignment::Start => RichLyricAlignmentDto::Start,
        RichLyricAlignment::End => RichLyricAlignmentDto::End,
        RichLyricAlignment::Full => RichLyricAlignmentDto::Full,
    }
}

fn map_line(l: RichLyricLine) -> RichLyricLineDto {
    RichLyricLineDto {
        start_time_ms: l.start_time_ms,
        end_time_ms: l.end_time_ms,
        words: l.words,
        translation: l.translation,
        pronunciation: l.pronunciation,
        word_timings: l.word_timings.into_iter().map(map_word).collect(),
        background_words: l.background_words.into_iter().map(map_word).collect(),
        background_text: l.background_text,
        background_translation: l.background_translation,
        background_pronunciation: l.background_pronunciation,
        agent_id: l.agent_id,
        alignment: map_alignment(l.alignment),
    }
}

fn map_rich_lyrics(r: RichLyrics) -> RichLyricsDto {
    RichLyricsDto {
        sync_type: r.sync_type,
        language: r.language,
        lines: r.lines.into_iter().map(map_line).collect(),
        songwriters: r.songwriters,
    }
}

/// Parses Apple Music / `amll-ttml-db` TTML rich lyrics.
#[flutter_rust_bridge::frb(sync)]
pub fn parse_ttml_lyrics(xml: String) -> Result<RichLyricsDto, String> {
    ttml::parse_ttml(&xml).map(map_rich_lyrics)
}

/// Decrypts and parses QQ Music QRC rich lyrics (plus the optional `trans`
/// translation and `roma` per-word romanization).
#[flutter_rust_bridge::frb(sync)]
pub fn decrypt_and_parse_qrc(
    lyric_hex: String,
    trans_hex_or_text: Option<String>,
    roma_hex_or_text: Option<String>,
) -> Result<RichLyricsDto, String> {
    qrc::decrypt_and_parse_qrc(
        &lyric_hex,
        trans_hex_or_text.as_deref(),
        roma_hex_or_text.as_deref(),
    )
    .map(map_rich_lyrics)
}

/// Parses NetEase Cloud Music YRC word-synced lyrics, optionally aligning
/// `translation_lrc` (`ytlrc`/`tlyric`) and `roma_lrc`
/// (`yromalrc`/`romalrc`).
#[flutter_rust_bridge::frb(sync)]
pub fn parse_yrc_lyrics(
    yrc_text: String,
    translation_lrc: Option<String>,
    roma_lrc: Option<String>,
) -> RichLyricsDto {
    map_rich_lyrics(yrc::parse_yrc(
        &yrc_text,
        translation_lrc.as_deref(),
        roma_lrc.as_deref(),
    ))
}

/// Parses enhanced LRC (supports inline `<mm:ss.xx>` word tags; without word
/// tags it degrades to `LINE_SYNCED`).
#[flutter_rust_bridge::frb(sync)]
pub fn parse_enhanced_lrc(lrc_text: String) -> RichLyricsDto {
    map_rich_lyrics(lrc::parse_enhanced_lrc(&lrc_text))
}

/// Parses LRC text with the same semantics as the Dart `LrcParser.parse`.
#[flutter_rust_bridge::frb(sync)]
pub fn parse_lrc(lrc: String) -> Vec<LrcLine> {
    lrc::parse_lrc(&lrc)
        .into_iter()
        .map(|l| LrcLine {
            start_time_ms: l.start_time_ms,
            words: l.words,
        })
        .collect()
}

/// Script detection for short text (track title / artist); returns
/// `LyricLang.index`.
#[flutter_rust_bridge::frb(sync)]
pub fn detect_lyric_lang(text: String) -> i32 {
    lyric_script::detect_lang(&text).index()
}

/// Main language detection for lyrics body text; returns `LyricLang.index`.
#[flutter_rust_bridge::frb(sync)]
pub fn main_lyric_lang(text: String) -> i32 {
    lyric_script::lyric_lang(&text).index()
}

/// How well the lyrics text matches the target language (0 to 100).
#[flutter_rust_bridge::frb(sync)]
pub fn score_lyric_lang(target: i32, text: String) -> f64 {
    lyric_script::lang_score(LyricLang::from_index(target), &text)
}

/// The dominant script category of a lyrics line (0..=7, or -1 when it has no
/// letters).
#[flutter_rust_bridge::frb(sync)]
pub fn lyric_line_family(text: String) -> i32 {
    lyric_script::line_family(&text)
}

/// Counts Traditional-only characters (the number of characters changed by an
/// OpenCC `ZhHans` conversion).
#[flutter_rust_bridge::frb(sync)]
pub fn zh_count_traditional(text: String) -> i32 {
    zh_script::count_traditional(&text) as i32
}

/// Counts Simplified-only characters (the number of characters changed by an
/// OpenCC `ZhHant` conversion).
#[flutter_rust_bridge::frb(sync)]
pub fn zh_count_simplified(text: String) -> i32 {
    zh_script::count_simplified(&text) as i32
}

/// Converts between Simplified and Traditional characters with OpenCC
/// phrase-level disambiguation (`to_simplified = true` converts to
/// Simplified, otherwise to Traditional).
#[flutter_rust_bridge::frb(sync)]
pub fn zh_convert(text: String, to_simplified: bool) -> String {
    zh_script::convert(&text, to_simplified)
}

/// Whether the text contains translation / romanization marker words.
#[flutter_rust_bridge::frb(sync)]
pub fn has_translation_marker(text: String) -> bool {
    translation_markers::has_marker(&text)
}

/// Whether a single line is a translation / production credit line.
#[flutter_rust_bridge::frb(sync)]
pub fn is_translation_credit_line(text: String) -> bool {
    translation_markers::is_credit_line(&text)
}

/// Tries to split side-by-side bilingual LRC into original + translation;
/// returns `None` if it is not a side-by-side structure.
#[flutter_rust_bridge::frb(sync)]
pub fn try_merge_bilingual_lines(lines: Vec<LrcLine>) -> Option<Vec<BilingualLine>> {
    let parsed: Vec<ParsedLine> = lines
        .into_iter()
        .map(|l| ParsedLine {
            start_time_ms: l.start_time_ms,
            words: l.words,
        })
        .collect();
    let merged = translation_merge::try_merge(&parsed)?;
    Some(
        merged
            .into_iter()
            .map(|m| BilingualLine {
                start_time_ms: m.start_time_ms,
                words: m.words,
                translation: m.translation,
            })
            .collect(),
    )
}

/// Whether the whole lyrics are mixed bilingual (not line-by-line
/// side-by-side).
#[flutter_rust_bridge::frb(sync)]
pub fn is_mixed_script_lines(lines: Vec<String>) -> bool {
    translation_merge::is_mixed_lines(&lines)
}

/// Compares the query artist with a candidate artist: `0 = match`,
/// `1 = mismatch`, `2 = unknown`.
#[flutter_rust_bridge::frb(sync)]
pub fn compare_artists(query_artist: String, candidate_artist: String) -> i32 {
    artist_match::compare_artists(&query_artist, &candidate_artist)
}

/// Strips `feat.` / `ft.` / `featuring` credits from a track title.
#[flutter_rust_bridge::frb(sync)]
pub fn clean_lyrics_search_title(title: String) -> String {
    lyrics_title::clean_search_title(&title)
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}
