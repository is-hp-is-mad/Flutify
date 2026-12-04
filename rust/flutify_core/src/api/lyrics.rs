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

/// 一行同步歌词（`start_time_ms` 为毫秒）。
pub struct LrcLine {
    pub start_time_ms: i64,
    pub words: String,
}

/// 拆分后的双语歌词行（原文 + 译文）。
pub struct BilingualLine {
    pub start_time_ms: i64,
    pub words: String,
    pub translation: String,
}

/// 对唱声部对齐方式 DTO（对应 Dart `LyricAlignment`）。
pub enum RichLyricAlignmentDto {
    Start,
    End,
    Full,
}

/// 单个逐字/逐音节时间片 DTO。
pub struct RichLyricWordDto {
    pub start_time_ms: i64,
    pub end_time_ms: i64,
    pub text: String,
    pub pronunciation: String,
    pub is_whitespace: bool,
}

/// 单行富同步歌词 DTO（含区间终点、逐词时间片、伴唱、译文、发音与对唱声部）。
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

/// 整首富同步歌词解析 DTO。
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

/// 解析 Apple Music / `amll-ttml-db` TTML 富歌词。
#[flutter_rust_bridge::frb(sync)]
pub fn parse_ttml_lyrics(xml: String) -> Result<RichLyricsDto, String> {
    ttml::parse_ttml(&xml).map(map_rich_lyrics)
}

/// 解密并解析 QQ 音乐 QRC 富歌词（以及可选的 `trans` 译文与 `roma` 逐词罗马音）。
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

/// 解析网易云 YRC 逐字歌词，并可选对齐 `translation_lrc`（`ytlrc`/`tlyric`）与 `roma_lrc`（`yromalrc`/`romalrc`）。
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

/// 解析增强型 LRC（支持行内 `<mm:ss.xx>` 逐词标签，无词标签时退化为 `LINE_SYNCED`）。
#[flutter_rust_bridge::frb(sync)]
pub fn parse_enhanced_lrc(lrc_text: String) -> RichLyricsDto {
    map_rich_lyrics(lrc::parse_enhanced_lrc(&lrc_text))
}

/// 解析 LRC 文本，语义与 Dart 版 `LrcParser.parse` 一致。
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

/// 短文本（曲名 / 歌手）文种识别，返回 `LyricLang.index`。
#[flutter_rust_bridge::frb(sync)]
pub fn detect_lyric_lang(text: String) -> i32 {
    lyric_script::detect_lang(&text).index()
}

/// 歌词正文主语言识别，返回 `LyricLang.index`。
#[flutter_rust_bridge::frb(sync)]
pub fn main_lyric_lang(text: String) -> i32 {
    lyric_script::lyric_lang(&text).index()
}

/// 歌词文字与目标语言的吻合度（0 ~ 100）。
#[flutter_rust_bridge::frb(sync)]
pub fn score_lyric_lang(target: i32, text: String) -> f64 {
    lyric_script::lang_score(LyricLang::from_index(target), &text)
}

/// 一行歌词的主导文字大类（0..=7，无字母时为 -1）。
#[flutter_rust_bridge::frb(sync)]
pub fn lyric_line_family(text: String) -> i32 {
    lyric_script::line_family(&text)
}

/// 统计繁体专用字数（基于 OpenCC `ZhHans` 转换变化字数）。
#[flutter_rust_bridge::frb(sync)]
pub fn zh_count_traditional(text: String) -> i32 {
    zh_script::count_traditional(&text) as i32
}

/// 统计简体专用字数（基于 OpenCC `ZhHant` 转换变化字数）。
#[flutter_rust_bridge::frb(sync)]
pub fn zh_count_simplified(text: String) -> i32 {
    zh_script::count_simplified(&text) as i32
}

/// 基于 OpenCC 词组级消歧转换简繁字形（`to_simplified = true` 转简体，否则转繁体）。
#[flutter_rust_bridge::frb(sync)]
pub fn zh_convert(text: String, to_simplified: bool) -> String {
    zh_script::convert(&text, to_simplified)
}

/// 判断文本是否含翻译 / 罗马音标记词。
#[flutter_rust_bridge::frb(sync)]
pub fn has_translation_marker(text: String) -> bool {
    translation_markers::has_marker(&text)
}

/// 判断单行是否为翻译 / 制作署名行。
#[flutter_rust_bridge::frb(sync)]
pub fn is_translation_credit_line(text: String) -> bool {
    translation_markers::is_credit_line(&text)
}

/// 尝试将双语对照 LRC 拆分为「原文 + 译文」；非对照结构返回 `None`。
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

/// 判断整首歌词是否为双语混排（非逐句对照）。
#[flutter_rust_bridge::frb(sync)]
pub fn is_mixed_script_lines(lines: Vec<String>) -> bool {
    translation_merge::is_mixed_lines(&lines)
}

/// 比对查询歌手与候选歌手：`0 = match`，`1 = mismatch`，`2 = unknown`。
#[flutter_rust_bridge::frb(sync)]
pub fn compare_artists(query_artist: String, candidate_artist: String) -> i32 {
    artist_match::compare_artists(&query_artist, &candidate_artist)
}

/// 清理曲名中的 `feat.` / `ft.` / `featuring` 署名。
#[flutter_rust_bridge::frb(sync)]
pub fn clean_lyrics_search_title(title: String) -> String {
    lyrics_title::clean_search_title(&title)
}

#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}
