//! Apple Music 7.0 & `amll-ttml-db` TTML 富歌词解析器（基于 `roxmltree`）。
//!
//! 完整支持：
//! - `<tt itunes:timing="Word|Line|None" xml:lang="...">`；
//! - `<ttm:agent type="person|group|other" xml:id="..."/>` 对唱声部解析（与 Apple Music 7.0 `C4011x.s0` 完全对齐）；
//! - `<itunes:songwriters>` 及 `<iTunesMetadata><songwriters>` 词曲作者署名；
//! - Apple Music 7.0 `<iTunesMetadata>` `<translations>` 与 `<transliterations>`（支持主唱与 `x-bg` 伴唱的逐词发音对齐）；
//! - `<p begin end ttm:agent itunes:key>` 主唱逐词 `<span>`（保留词间空白符 `is_whitespace`）；
//! - `<span ttm:role="x-bg">` 背景伴唱（自动剥离外层平衡括号，含伴唱逐词、伴唱译文与伴唱发音）；
//! - 内联 `<span ttm:role="x-translation">` 与 `<span ttm:role="x-roman">`；
//! - 全量 TTML 时间格式：`hh:mm:ss.xxx`、`mm:ss.xxx`、`12.34s`、`1234ms`、`2.5m`、`1h` 及裸秒数。

use std::collections::HashMap;

use roxmltree::{Document, Node};

use crate::rich_lyrics::{
    align_word_pronunciations, infer_language, push_unique_songwriter, RichLyricAlignment,
    RichLyricLine, RichLyricWord, RichLyrics,
};

/// 输入 TTML 文本硬上限（4 MiB），防范超大恶意 XML 耗尽内存。
const MAX_TTML_BYTES: usize = 4 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
enum AgentType {
    Person,
    Group,
    Other,
}

#[derive(Debug, Default)]
struct MetadataTranslation {
    main: String,
    background: String,
}

#[derive(Debug, Default)]
struct MetadataTransliteration {
    main_text: String,
    main_words: Vec<RichLyricWord>,
    bg_text: String,
    bg_words: Vec<RichLyricWord>,
}

enum RawToken {
    Word(RichLyricWord),
    Text(String),
}

/// 按本地名读取元素属性（忽略命名空间前缀差异，兼容 `xml:id` / `ttm:agent` / `itunes:key` 等）。
fn attr_local<'a>(node: Node<'a, 'a>, local_name: &str) -> Option<&'a str> {
    node.attributes()
        .find(|a| a.name() == local_name)
        .map(|a| a.value())
}

/// 解析全部 TTML 时间表达式，返回毫秒值（非负）。
///
/// 支持：`hh:mm:ss.xxx`、`mm:ss.xxx`、`hh:mm:ss`、`mm:ss`、`12.34s`、`1234ms`、`2.5m`、`1h`、裸秒数 `12.34`。
pub fn parse_ttml_time_ms(raw: &str) -> Option<i64> {
    let s = raw.trim();
    if s.is_empty() || s.starts_with('-') {
        return None;
    }

    // 1. 偏移量单位后缀：`ms` / `s` / `m` / `h`
    if let Some(num) = s.strip_suffix("ms") {
        let v: f64 = num.trim().parse().ok()?;
        if !v.is_finite() || !(0.0..=86_400_000.0 * 7.0).contains(&v) {
            return None;
        }
        return Some(v.round() as i64);
    }
    if let Some(num) = s.strip_suffix('s') {
        let v: f64 = num.trim().parse().ok()?;
        if !v.is_finite() || !(0.0..=86_400.0 * 7.0).contains(&v) {
            return None;
        }
        return Some((v * 1000.0).round() as i64);
    }
    if let Some(num) = s.strip_suffix('m') {
        let v: f64 = num.trim().parse().ok()?;
        if !v.is_finite() || !(0.0..=1440.0 * 7.0).contains(&v) {
            return None;
        }
        return Some((v * 60_000.0).round() as i64);
    }
    if let Some(num) = s.strip_suffix('h') {
        let v: f64 = num.trim().parse().ok()?;
        if !v.is_finite() || !(0.0..=24.0 * 7.0).contains(&v) {
            return None;
        }
        return Some((v * 3_600_000.0).round() as i64);
    }

    // 2. 时钟格式：`hh:mm:ss.xxx` 或 `mm:ss.xxx`
    if s.contains(':') {
        let parts: Vec<&str> = s.split(':').collect();
        match parts.as_slice() {
            [m_str, s_str] => {
                let mins: i64 = m_str.parse().ok()?;
                let secs: f64 = s_str.parse().ok()?;
                if mins < 0 || !secs.is_finite() || secs < 0.0 {
                    return None;
                }
                let m_ms = mins.checked_mul(60_000)?;
                let s_ms = (secs * 1000.0).round() as i64;
                m_ms.checked_add(s_ms)
            }
            [h_str, m_str, s_str] => {
                let hrs: i64 = h_str.parse().ok()?;
                let mins: i64 = m_str.parse().ok()?;
                let secs: f64 = s_str.parse().ok()?;
                if hrs < 0 || mins < 0 || !secs.is_finite() || secs < 0.0 {
                    return None;
                }
                let h_ms = hrs.checked_mul(3_600_000)?;
                let m_ms = mins.checked_mul(60_000)?;
                let s_ms = (secs * 1000.0).round() as i64;
                h_ms.checked_add(m_ms)?.checked_add(s_ms)
            }
            _ => None,
        }
    } else {
        // 3. 裸秒数（如 Apple Music TTML 中偶见的 `begin="12.345"`）
        let secs: f64 = s.parse().ok()?;
        if !secs.is_finite() || !(0.0..=86_400.0 * 7.0).contains(&secs) {
            return None;
        }
        Some((secs * 1000.0).round() as i64)
    }
}

/// 收集节点内部全部纯文本（跳过指定 role 的子 `<span>`）。
fn collect_text_excluding_roles(node: Node<'_, '_>, skip_roles: &[&str], out: &mut String) {
    for child in node.children() {
        if child.is_text() {
            if let Some(t) = child.text() {
                out.push_str(t);
            }
        } else if child.is_element() {
            if let Some(role) = attr_local(child, "role") {
                if skip_roles.contains(&role) {
                    continue;
                }
            }
            collect_text_excluding_roles(child, skip_roles, out);
        }
    }
}

/// 折叠 XML 格式化缩进换行（保留正常词间单空格），不丢失有效文本。
fn normalize_xml_text(raw: &str) -> String {
    let mut out = String::with_capacity(raw.len());
    let mut prev_ws = false;
    for ch in raw.chars() {
        if ch.is_whitespace() {
            if !prev_ws {
                out.push(' ');
                prev_ws = true;
            }
        } else {
            out.push(ch);
            prev_ws = false;
        }
    }
    out.trim().to_string()
}

/// 将一段可能含 `\n  ` 的词间空白归一化为单个 `" "`（若含非空白字符则仅压缩内部换行空白）。
fn normalize_inter_token_text(raw: &str) -> String {
    if raw.chars().all(|c| c.is_whitespace()) {
        return " ".to_string();
    }
    let mut out = String::with_capacity(raw.len());
    let mut prev_ws = false;
    for ch in raw.chars() {
        if ch.is_whitespace() {
            if !prev_ws {
                out.push(' ');
                prev_ws = true;
            }
        } else {
            out.push(ch);
            prev_ws = false;
        }
    }
    out
}

/// 将 `RawToken` 列表固化为 `(full_text, word_timings)`，精确保留词间空白并丢弃 XML 首尾缩进。
fn finalize_tokens(tokens: Vec<RawToken>) -> (String, Vec<RichLyricWord>) {
    let first_word_idx = tokens.iter().position(|t| matches!(t, RawToken::Word(_)));
    let Some(first_idx) = first_word_idx else {
        // 无逐词时间片：纯逐行模式
        let mut combined = String::new();
        for tok in tokens {
            if let RawToken::Text(t) = tok {
                combined.push_str(&t);
            }
        }
        return (normalize_xml_text(&combined), Vec::new());
    };
    let last_idx = tokens
        .iter()
        .rposition(|t| matches!(t, RawToken::Word(_)))
        .unwrap_or(first_idx);

    let mut words: Vec<RichLyricWord> = Vec::new();
    for (idx, tok) in tokens.iter().enumerate() {
        match tok {
            RawToken::Word(w) => words.push(w.clone()),
            RawToken::Text(raw_txt) => {
                let all_ws = raw_txt.chars().all(|c| c.is_whitespace());
                // 跳过首词之前和尾词之后的 XML 缩进空白
                if all_ws && (idx < first_idx || idx > last_idx) {
                    continue;
                }
                let text = normalize_inter_token_text(raw_txt);
                if text.is_empty() {
                    continue;
                }
                let prev_end = words.last().map(|w| w.end_time_ms);
                let next_start = tokens[idx + 1..].iter().find_map(|t| match t {
                    RawToken::Word(w) => Some(w.start_time_ms),
                    RawToken::Text(_) => None,
                });
                let (start_ms, end_ms) = match (prev_end, next_start) {
                    (Some(pe), Some(ns)) => (pe, ns.max(pe)),
                    (Some(pe), None) => (pe, pe),
                    (None, Some(ns)) => (ns, ns),
                    (None, None) => (0, 0),
                };
                // 避免连续两个纯空白 token
                if all_ws && words.last().is_some_and(|w| w.is_whitespace) {
                    continue;
                }
                words.push(RichLyricWord {
                    start_time_ms: start_ms,
                    end_time_ms: end_ms,
                    text,
                    pronunciation: String::new(),
                    is_whitespace: all_ws,
                });
            }
        }
    }

    let mut full = String::new();
    for w in &words {
        full.push_str(&w.text);
    }
    (full.trim().to_string(), words)
}

/// 判断非空文本是否被一对完整的最外层平衡括号 `open ... close` 包裹。
///
/// 要求从首字符之后到末字符之前的任意位置括号深度始终 `> 0`，从而避免将
/// `"(ooh) (yeah)"` 误剥为破坏平衡的 `"ooh) (yeah"`。
fn has_wrapping_parens(t: &str, open: char, close: char) -> bool {
    let mut iter = t.chars().peekable();
    if iter.next() != Some(open) {
        return false;
    }
    let mut depth: i32 = 1;
    let mut saw_any = false;
    while let Some(ch) = iter.next() {
        saw_any = true;
        let is_last = iter.peek().is_none();
        if ch == open {
            depth += 1;
        } else if ch == close {
            depth -= 1;
        }
        if is_last {
            return ch == close && depth == 0;
        }
        if depth <= 0 {
            return false;
        }
    }
    saw_any && depth == 0
}

/// 剥离伴唱文本首尾成对平衡括号 `(...)` 或 `（...）`。
fn strip_outer_parens(s: &str) -> String {
    let t = s.trim();
    for (open, close) in [('(', ')'), ('（', '）')] {
        if has_wrapping_parens(t, open, close) {
            if let Some(inner) = t.strip_prefix(open).and_then(|x| x.strip_suffix(close)) {
                return inner.trim().to_string();
            }
        }
    }
    t.to_string()
}

/// 剥离伴唱 `word_timings` 首尾成对平衡括号（支持独立括号 token 或附着在首尾词上的括号）。
fn strip_outer_parens_from_words(words: &mut Vec<RichLyricWord>) {
    // 先清理首尾纯空白 token
    while words.first().is_some_and(|w| w.is_whitespace) {
        words.remove(0);
    }
    while words.last().is_some_and(|w| w.is_whitespace) {
        words.pop();
    }
    if words.is_empty() {
        return;
    }

    let mut combined = String::new();
    for w in words.iter() {
        combined.push_str(&w.text);
    }
    let trimmed_all = combined.trim();
    let pair = [('(', ')'), ('（', '）')]
        .into_iter()
        .find(|&(open, close)| has_wrapping_parens(trimmed_all, open, close));
    let Some((open, close)) = pair else {
        return;
    };

    // 剥离左侧开括号
    if let Some(first) = words.first_mut() {
        let trimmed = first.text.trim_start();
        if let Some(rest) = trimmed.strip_prefix(open) {
            first.text = rest.to_string();
            first.is_whitespace = !first.text.is_empty() && first.text.chars().all(|c| c.is_whitespace());
        }
    }
    if words.first().is_some_and(|w| w.text.is_empty() || w.is_whitespace) {
        words.remove(0);
    }

    // 剥离右侧闭括号
    if let Some(last) = words.last_mut() {
        let trimmed = last.text.trim_end();
        if let Some(rest) = trimmed.strip_suffix(close) {
            last.text = rest.to_string();
            last.is_whitespace = !last.text.is_empty() && last.text.chars().all(|c| c.is_whitespace());
        }
    }
    if words.last().is_some_and(|w| w.text.is_empty() || w.is_whitespace) {
        words.pop();
    }

    // 再次清理剥离括号后暴露出的首尾空白
    while words.first().is_some_and(|w| w.is_whitespace) {
        words.remove(0);
    }
    while words.last().is_some_and(|w| w.is_whitespace) {
        words.pop();
    }
}

/// 递归采集 `<span>` 容器内的主词或伴唱词 token（自动跳过指定 role 的子元素）。
fn collect_span_tokens(node: Node<'_, '_>, skip_roles: &[&str], tokens: &mut Vec<RawToken>) {
    for child in node.children() {
        if child.is_text() {
            if let Some(t) = child.text() {
                if !t.is_empty() {
                    tokens.push(RawToken::Text(t.to_string()));
                }
            }
        } else if child.is_element() {
            let tag = child.tag_name().name();
            if tag == "br" {
                tokens.push(RawToken::Text(" ".to_string()));
                continue;
            }
            if let Some(role) = attr_local(child, "role") {
                if skip_roles.contains(&role) {
                    continue;
                }
            }
            if tag == "span" {
                let begin = attr_local(child, "begin").and_then(parse_ttml_time_ms);
                let end = attr_local(child, "end").and_then(parse_ttml_time_ms);
                if let (Some(b), Some(e)) = (begin, end) {
                    // 若该 span 内部还有带 begin/end 的子 span，则继续下钻；否则作为词叶子
                    let has_timed_child = child.children().any(|gc| {
                        gc.is_element()
                            && gc.tag_name().name() == "span"
                            && attr_local(gc, "begin").is_some()
                    });
                    if has_timed_child {
                        collect_span_tokens(child, skip_roles, tokens);
                    } else {
                        let mut text = String::new();
                        collect_text_excluding_roles(child, skip_roles, &mut text);
                        if !text.is_empty() {
                            let is_ws = text.chars().all(|c| c.is_whitespace());
                            tokens.push(RawToken::Word(RichLyricWord {
                                start_time_ms: b,
                                end_time_ms: e.max(b),
                                text,
                                pronunciation: String::new(),
                                is_whitespace: is_ws,
                            }));
                        }
                    }
                    continue;
                }
            }
            collect_span_tokens(child, skip_roles, tokens);
        }
    }
}

/// 解析 `<span ttm:role="x-bg">` 背景伴唱节点（含伴唱词、伴唱译文与伴唱发音）。
fn parse_bg_span(bg_node: Node<'_, '_>) -> (String, Vec<RichLyricWord>, String, String) {
    let mut bg_translation = String::new();
    let mut bg_pronunciation = String::new();
    let mut bg_pron_words: Vec<RichLyricWord> = Vec::new();

    for child in bg_node.children() {
        if !child.is_element() {
            continue;
        }
        match attr_local(child, "role") {
            Some("x-translation") => {
                if bg_translation.is_empty() {
                    let mut raw = String::new();
                    collect_text_excluding_roles(child, &[], &mut raw);
                    bg_translation = strip_outer_parens(&normalize_xml_text(&raw));
                }
            }
            Some("x-roman") => {
                if bg_pronunciation.is_empty() {
                    let mut toks = Vec::new();
                    collect_span_tokens(child, &[], &mut toks);
                    let (txt, mut words) = finalize_tokens(toks);
                    strip_outer_parens_from_words(&mut words);
                    bg_pronunciation = strip_outer_parens(&txt);
                    bg_pron_words = words;
                }
            }
            _ => {}
        }
    }

    let mut toks = Vec::new();
    collect_span_tokens(bg_node, &["x-translation", "x-roman"], &mut toks);
    let (raw_text, mut words) = finalize_tokens(toks);

    // 若 `<span ttm:role="x-bg" begin="..." end="...">` 本身带时间但内部无子 span
    if words.is_empty() {
        if let (Some(b), Some(e)) = (
            attr_local(bg_node, "begin").and_then(parse_ttml_time_ms),
            attr_local(bg_node, "end").and_then(parse_ttml_time_ms),
        ) {
            let clean = strip_outer_parens(&raw_text);
            if !clean.is_empty() {
                words.push(RichLyricWord {
                    start_time_ms: b,
                    end_time_ms: e.max(b),
                    text: clean.clone(),
                    pronunciation: String::new(),
                    is_whitespace: false,
                });
            }
        }
    } else {
        strip_outer_parens_from_words(&mut words);
    }

    let clean_text = if !words.is_empty() {
        let mut s = String::new();
        for w in &words {
            s.push_str(&w.text);
        }
        s.trim().to_string()
    } else {
        strip_outer_parens(&raw_text)
    };

    if !bg_pron_words.is_empty() && !words.is_empty() {
        align_word_pronunciations(&mut words, &bg_pron_words);
    }

    (clean_text, words, bg_translation, bg_pronunciation)
}

fn lang_preference_score(lang: Option<&str>) -> u8 {
    let Some(l) = lang else {
        return 1;
    };
    let lower = l.to_ascii_lowercase().replace('_', "-");
    if lower == "zh-hans" || lower == "zh-cn" || lower == "zh" {
        3
    } else if lower.starts_with("zh") {
        2
    } else {
        1
    }
}

/// 解析 `<iTunesMetadata>` 中的 `<translations>` 与 `<transliterations>`。
fn parse_itunes_metadata(
    head: Node<'_, '_>,
    songwriters: &mut Vec<String>,
) -> (
    HashMap<String, MetadataTranslation>,
    HashMap<String, MetadataTransliteration>,
) {
    let mut translations: HashMap<String, MetadataTranslation> = HashMap::new();
    let mut transliterations: HashMap<String, MetadataTransliteration> = HashMap::new();

    for node in head.descendants() {
        if !node.is_element() {
            continue;
        }
        match node.tag_name().name() {
            "songwriter" => {
                if let Some(text) = node.text() {
                    push_unique_songwriter(songwriters, text);
                }
            }
            "translations" => {
                // 选择最优先的 `<translation>` 轨道（优先简体中文，否则取首条非空轨道）
                let mut best_node: Option<Node<'_, '_>> = None;
                let mut best_score = 0u8;
                for tr in node.children().filter(|c| c.is_element() && c.tag_name().name() == "translation") {
                    let score = lang_preference_score(attr_local(tr, "lang"));
                    if best_node.is_none() || score > best_score {
                        best_score = score;
                        best_node = Some(tr);
                    }
                }
                if let Some(tr) = best_node {
                    for text_node in tr.children().filter(|c| c.is_element() && c.tag_name().name() == "text") {
                        let Some(key) = attr_local(text_node, "for") else {
                            continue;
                        };
                        let mut main_raw = String::new();
                        collect_text_excluding_roles(text_node, &["x-bg"], &mut main_raw);
                        let mut bg_raw = String::new();
                        for child in text_node.children() {
                            if child.is_element() && attr_local(child, "role") == Some("x-bg") {
                                collect_text_excluding_roles(child, &[], &mut bg_raw);
                            }
                        }
                        translations.insert(
                            key.to_string(),
                            MetadataTranslation {
                                main: normalize_xml_text(&main_raw),
                                background: strip_outer_parens(&normalize_xml_text(&bg_raw)),
                            },
                        );
                    }
                }
            }
            "transliterations" => {
                if let Some(tl) = node
                    .children()
                    .find(|c| c.is_element() && c.tag_name().name() == "transliteration")
                {
                    for text_node in tl.children().filter(|c| c.is_element() && c.tag_name().name() == "text") {
                        let Some(key) = attr_local(text_node, "for") else {
                            continue;
                        };
                        let mut main_toks = Vec::new();
                        collect_span_tokens(text_node, &["x-bg", "x-translation"], &mut main_toks);
                        let (main_text, main_words) = finalize_tokens(main_toks);

                        let mut bg_text = String::new();
                        let mut bg_words = Vec::new();
                        for child in text_node.children() {
                            if child.is_element() && attr_local(child, "role") == Some("x-bg") {
                                let (bt, bw, _, _) = parse_bg_span(child);
                                if !bt.is_empty() {
                                    bg_text = bt;
                                    bg_words = bw;
                                }
                            }
                        }

                        transliterations.insert(
                            key.to_string(),
                            MetadataTransliteration {
                                main_text,
                                main_words,
                                bg_text,
                                bg_words,
                            },
                        );
                    }
                }
            }
            _ => {}
        }
    }

    (translations, transliterations)
}

/// 解析 `<ttm:agent>` 声部表，并按 Apple Music 7.0 `C4011x.s0` 规则计算每行的对唱对齐方式。
fn resolve_duet_alignments(
    agents: &HashMap<String, AgentType>,
    lines: &mut [RichLyricLine],
) {
    let mut person_count = 0usize;
    let mut other_count = 0usize;
    for &ty in agents.values() {
        match ty {
            AgentType::Person => person_count += 1,
            AgentType::Other => other_count += 1,
            AgentType::Group => {}
        }
    }

    // 兼容未在 `<head>` 声明 `<ttm:agent>` 但 `<p ttm:agent="v1/v2">` 出现多声部的情况
    let mut fallback_agents = agents.clone();
    if person_count + other_count <= 1 {
        for line in lines.iter() {
            if let Some(id) = line.agent_id.as_deref().filter(|s| !s.is_empty()) {
                if !fallback_agents.contains_key(id) {
                    fallback_agents.insert(id.to_string(), AgentType::Person);
                    person_count += 1;
                }
            }
        }
    }

    if person_count + other_count <= 1 {
        for line in lines.iter_mut() {
            line.alignment = RichLyricAlignment::Full;
        }
        return;
    }

    let mut resolved: Vec<(Option<String>, RichLyricAlignment)> = Vec::with_capacity(lines.len());
    let mut has_end_alignment = false;

    for line in lines.iter() {
        let Some(agent_id) = line.agent_id.as_deref().filter(|s| !s.is_empty()) else {
            resolved.push((None, RichLyricAlignment::Full));
            continue;
        };
        let agent_type = fallback_agents.get(agent_id).copied();
        if agent_type == Some(AgentType::Group) {
            resolved.push((Some(agent_id.to_string()), RichLyricAlignment::Full));
            continue;
        }

        // 回溯最近一条非 Full 行（等价于 `C4011x.s0` 遇到 `alignment == 1` 时的递归）
        let prev_non_full = resolved
            .iter()
            .rev()
            .find(|(_, align)| *align != RichLyricAlignment::Full);

        let alignment = match prev_non_full {
            None => match agent_type {
                Some(AgentType::Person) => RichLyricAlignment::Start,
                Some(AgentType::Other) => RichLyricAlignment::End,
                _ => RichLyricAlignment::Full,
            },
            Some((prev_agent, prev_align)) => {
                if prev_agent.as_deref() == Some(agent_id) {
                    *prev_align
                } else if *prev_align == RichLyricAlignment::Start {
                    RichLyricAlignment::End
                } else {
                    RichLyricAlignment::Start
                }
            }
        };

        if alignment == RichLyricAlignment::End {
            has_end_alignment = true;
        }
        resolved.push((Some(agent_id.to_string()), alignment));
    }

    // 与 Apple Music 7.0 `C4011x` 一致：若整首歌从未出现右声部（例如只唱了 `v1`），恢复全部全宽。
    if !has_end_alignment {
        for line in lines.iter_mut() {
            line.alignment = RichLyricAlignment::Full;
        }
    } else {
        for (line, (_, align)) in lines.iter_mut().zip(resolved.into_iter()) {
            line.alignment = align;
        }
    }
}

/// 解析 Apple Music / `amll-ttml-db` TTML XML 字符串。
pub fn parse_ttml(xml: &str) -> Result<RichLyrics, String> {
    if xml.len() > MAX_TTML_BYTES {
        return Err(format!("ttml: input exceeds {} byte limit", MAX_TTML_BYTES));
    }
    let clean = xml.strip_prefix('\u{FEFF}').unwrap_or(xml).trim();
    if clean.is_empty() {
        return Err("ttml: empty input".to_string());
    }

    let doc = Document::parse(clean).map_err(|e| format!("ttml: XML parse error: {e}"))?;
    let root = doc.root_element();

    let timing_attr = attr_local(root, "timing").map(|s| s.to_ascii_lowercase());
    let raw_lang = attr_local(root, "lang").unwrap_or("").trim().to_string();

    let mut agents: HashMap<String, AgentType> = HashMap::new();
    let mut songwriters: Vec<String> = Vec::new();
    let mut meta_translations: HashMap<String, MetadataTranslation> = HashMap::new();
    let mut meta_transliterations: HashMap<String, MetadataTransliteration> = HashMap::new();

    if let Some(head) = root.children().find(|n| n.is_element() && n.tag_name().name() == "head") {
        for node in head.descendants() {
            if !node.is_element() {
                continue;
            }
            if node.tag_name().name() == "agent" {
                if let Some(id) = attr_local(node, "id").filter(|s| !s.is_empty()) {
                    let ty = match attr_local(node, "type").map(|s| s.to_ascii_lowercase()).as_deref() {
                        Some("person") => AgentType::Person,
                        Some("group") => AgentType::Group,
                        Some("other") => AgentType::Other,
                        _ => AgentType::Person,
                    };
                    agents.insert(id.to_string(), ty);
                }
            }
        }
        let (tr, tl) = parse_itunes_metadata(head, &mut songwriters);
        meta_translations = tr;
        meta_transliterations = tl;
    }

    let body = root
        .children()
        .find(|n| n.is_element() && n.tag_name().name() == "body")
        .unwrap_or(root);

    let mut lines: Vec<RichLyricLine> = Vec::new();
    let mut has_any_line_timing = false;

    for p in body.descendants().filter(|n| n.is_element() && n.tag_name().name() == "p") {
        let p_begin = attr_local(p, "begin").and_then(parse_ttml_time_ms);
        let p_end = attr_local(p, "end").and_then(parse_ttml_time_ms);
        if p_begin.is_some() || p_end.is_some() {
            has_any_line_timing = true;
        }
        let agent_id = attr_local(p, "agent")
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .map(str::to_string);
        let line_key = attr_local(p, "key").map(str::trim).filter(|s| !s.is_empty());

        // 1. 提取主唱词时间片（跳过 x-bg / x-translation / x-roman）
        let mut main_toks = Vec::new();
        collect_span_tokens(p, &["x-bg", "x-translation", "x-roman"], &mut main_toks);
        let (main_text, mut word_timings) = finalize_tokens(main_toks);

        // 2. 提取内联 x-bg / x-translation / x-roman
        let mut bg_text = String::new();
        let mut bg_words: Vec<RichLyricWord> = Vec::new();
        let mut bg_translation = String::new();
        let mut bg_pronunciation = String::new();
        let mut translation = String::new();
        let mut best_trans_score = 0u8;
        let mut pronunciation = String::new();
        let mut inline_pron_words: Vec<RichLyricWord> = Vec::new();

        for child in p.children().filter(|c| c.is_element()) {
            match attr_local(child, "role") {
                Some("x-bg") => {
                    let (bt, bw, btr, bpr) = parse_bg_span(child);
                    if !bt.is_empty() {
                        if !bg_text.is_empty() {
                            bg_text.push(' ');
                        }
                        bg_text.push_str(&bt);
                    }
                    if !bw.is_empty() {
                        if !bg_words.is_empty() {
                            let pe = bg_words.last().map_or(0, |w| w.end_time_ms);
                            let ns = bw.first().map_or(pe, |w| w.start_time_ms);
                            bg_words.push(RichLyricWord {
                                start_time_ms: pe,
                                end_time_ms: ns.max(pe),
                                text: " ".to_string(),
                                pronunciation: String::new(),
                                is_whitespace: true,
                            });
                        }
                        bg_words.extend(bw);
                    }
                    if !btr.is_empty() && bg_translation.is_empty() {
                        bg_translation = btr;
                    }
                    if !bpr.is_empty() && bg_pronunciation.is_empty() {
                        bg_pronunciation = bpr;
                    }
                }
                Some("x-translation") => {
                    let score = lang_preference_score(attr_local(child, "lang"));
                    if translation.is_empty() || score > best_trans_score {
                        let mut raw = String::new();
                        collect_text_excluding_roles(child, &[], &mut raw);
                        let norm = normalize_xml_text(&raw);
                        if !norm.is_empty() {
                            translation = norm;
                            best_trans_score = score;
                        }
                    }
                }
                Some("x-roman") => {
                    if pronunciation.is_empty() {
                        let mut toks = Vec::new();
                        collect_span_tokens(child, &[], &mut toks);
                        let (txt, words) = finalize_tokens(toks);
                        pronunciation = txt;
                        inline_pron_words = words;
                    }
                }
                _ => {}
            }
        }

        if !inline_pron_words.is_empty() && !word_timings.is_empty() {
            align_word_pronunciations(&mut word_timings, &inline_pron_words);
        }

        // 3. 挂载 Apple Music 7.0 `<iTunesMetadata>` 中的译文与发音轨（按 `itunes:key` 匹配）
        if let Some(key) = line_key {
            if let Some(tr) = meta_translations.get(key) {
                if translation.is_empty() && !tr.main.is_empty() {
                    translation = tr.main.clone();
                }
                if bg_translation.is_empty() && !tr.background.is_empty() {
                    bg_translation = tr.background.clone();
                }
            }
            if let Some(tl) = meta_transliterations.get(key) {
                if pronunciation.is_empty() && !tl.main_text.is_empty() {
                    pronunciation = tl.main_text.clone();
                }
                if !tl.main_words.is_empty() && !word_timings.is_empty() {
                    align_word_pronunciations(&mut word_timings, &tl.main_words);
                }
                if bg_pronunciation.is_empty() && !tl.bg_text.is_empty() {
                    bg_pronunciation = tl.bg_text.clone();
                }
                if !tl.bg_words.is_empty() && !bg_words.is_empty() {
                    align_word_pronunciations(&mut bg_words, &tl.bg_words);
                }
            }
        }

        if main_text.is_empty() && bg_text.is_empty() {
            continue;
        }

        let start_time_ms = p_begin
            .or_else(|| word_timings.first().map(|w| w.start_time_ms))
            .or_else(|| bg_words.first().map(|w| w.start_time_ms))
            .unwrap_or(0);
        let end_time_ms = p_end
            .or_else(|| word_timings.last().map(|w| w.end_time_ms))
            .or_else(|| bg_words.last().map(|w| w.end_time_ms))
            .map(|e| e.max(start_time_ms));

        lines.push(RichLyricLine {
            start_time_ms,
            end_time_ms,
            words: main_text,
            translation,
            pronunciation,
            word_timings,
            background_words: bg_words,
            background_text: bg_text,
            background_translation: bg_translation,
            background_pronunciation: bg_pronunciation,
            agent_id,
            alignment: RichLyricAlignment::Full,
        });
    }

    resolve_duet_alignments(&agents, &mut lines);

    let has_word_timings = lines
        .iter()
        .any(|l| !l.word_timings.is_empty() || !l.background_words.is_empty());

    let sync_type = match timing_attr.as_deref() {
        Some("none") => "UNSYNCED".to_string(),
        Some("word") if has_word_timings => "SYLLABLE_SYNCED".to_string(),
        Some("line") if !lines.is_empty() => "LINE_SYNCED".to_string(),
        _ if has_word_timings => "SYLLABLE_SYNCED".to_string(),
        _ if has_any_line_timing && !lines.is_empty() => "LINE_SYNCED".to_string(),
        _ => "UNSYNCED".to_string(),
    };

    let language = if raw_lang.is_empty() {
        infer_language(&lines)
    } else {
        raw_lang
    };

    Ok(RichLyrics {
        sync_type,
        language,
        lines,
        songwriters,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_all_ttml_time_formats() {
        assert_eq!(parse_ttml_time_ms("01:02:03.456"), Some(3_723_456));
        assert_eq!(parse_ttml_time_ms("00:22.820"), Some(22_820));
        assert_eq!(parse_ttml_time_ms("1:05.5"), Some(65_500));
        assert_eq!(parse_ttml_time_ms("12.34s"), Some(12_340));
        assert_eq!(parse_ttml_time_ms("1234ms"), Some(1_234));
        assert_eq!(parse_ttml_time_ms("2.5m"), Some(150_000));
        assert_eq!(parse_ttml_time_ms("1h"), Some(3_600_000));
        assert_eq!(parse_ttml_time_ms("9.5"), Some(9_500));
        assert_eq!(parse_ttml_time_ms("-1s"), None);
        assert_eq!(parse_ttml_time_ms("abc"), None);
    }

    #[test]
    fn parses_apple_music_7_ttml_with_duet_bg_metadata_and_whitespace() {
        let xml = r#"<?xml version="1.0" encoding="UTF-8"?>
<tt xmlns="http://www.w3.org/ns/ttml"
    xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
    xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
    itunes:timing="Word"
    xml:lang="ja">
  <head>
    <metadata>
      <ttm:agent type="person" xml:id="v1"/>
      <ttm:agent type="person" xml:id="v2"/>
      <ttm:agent type="group" xml:id="v1000"/>
      <iTunesMetadata xmlns="http://music.apple.com/lyric-ttml-internal">
        <songwriters>
          <songwriter>Kenshi Yonezu</songwriter>
          <songwriter>Guest Writer</songwriter>
        </songwriters>
        <translations>
          <translation type="subtitle" xml:lang="zh-Hans">
            <text for="L1">你好世界<span ttm:role="x-bg">(哦耶)</span></text>
            <text for="L2">一起歌唱</text>
          </translation>
        </translations>
        <transliterations>
          <transliteration xml:lang="ja-Latn">
            <text for="L1">
              <span begin="1.000s" end="1.500s">Hello</span>
              <span begin="1.600s" end="2.100s">world</span>
              <span ttm:role="x-bg">(<span begin="2.200s" end="2.700s">ooh</span>)</span>
            </text>
          </transliteration>
        </transliterations>
      </iTunesMetadata>
    </metadata>
  </head>
  <body>
    <div begin="00:01.000" end="00:10.000">
      <p begin="1.000s" end="3000ms" ttm:agent="v1" itunes:key="L1">
        <span begin="1.000s" end="1.500s">Hello</span> <span begin="1.600s" end="2.100s">world</span>
        <span ttm:role="x-bg">(<span begin="2.200s" end="2.700s">ooh</span> <span begin="2.700s" end="3.000s">yeah</span>)</span>
      </p>
      <p begin="00:04.000" end="00:06.000" ttm:agent="v2" itunes:key="L2">
        <span begin="00:04.000" end="00:05.000">Sing</span> <span begin="00:05.000" end="00:06.000">along</span>
      </p>
      <p begin="00:06.500" end="00:09.000" ttm:agent="v1000" itunes:key="L3">
        <span begin="00:06.500" end="00:09.000">Together 🎵</span>
      </p>
    </div>
  </body>
</tt>"#;

        let parsed = parse_ttml(xml).unwrap();
        assert_eq!(parsed.sync_type, "SYLLABLE_SYNCED");
        assert_eq!(parsed.language, "ja");
        assert_eq!(parsed.songwriters, vec!["Kenshi Yonezu", "Guest Writer"]);
        assert_eq!(parsed.lines.len(), 3);

        // Line 1: v1 -> Start, 保留词间空白, 伴唱去括号 + metadata 译文/逐词发音对齐
        let l1 = &parsed.lines[0];
        assert_eq!(l1.alignment, RichLyricAlignment::Start);
        assert_eq!(l1.agent_id.as_deref(), Some("v1"));
        assert_eq!(l1.words, "Hello world");
        assert_eq!(l1.word_timings.len(), 3);
        assert_eq!(l1.word_timings[0].text, "Hello");
        assert_eq!(l1.word_timings[0].pronunciation, "Hello");
        assert!(l1.word_timings[1].is_whitespace);
        assert_eq!(l1.word_timings[1].text, " ");
        assert_eq!(l1.word_timings[2].text, "world");
        assert_eq!(l1.word_timings[2].pronunciation, "world");
        assert_eq!(l1.translation, "你好世界");
        assert_eq!(l1.pronunciation, "Hello world");
        assert_eq!(l1.background_text, "ooh yeah");
        assert_eq!(l1.background_translation, "哦耶");
        assert_eq!(l1.background_pronunciation, "ooh");
        assert_eq!(l1.background_words.len(), 3);
        assert_eq!(l1.background_words[0].text, "ooh");
        assert_eq!(l1.background_words[0].pronunciation, "ooh");
        assert!(l1.background_words[1].is_whitespace);
        assert_eq!(l1.background_words[2].text, "yeah");

        // Line 2: v2 -> End
        assert_eq!(parsed.lines[1].alignment, RichLyricAlignment::End);
        assert_eq!(parsed.lines[1].translation, "一起歌唱");

        // Line 3: Group -> Full
        assert_eq!(parsed.lines[2].alignment, RichLyricAlignment::Full);
        assert_eq!(parsed.lines[2].words, "Together 🎵");
    }

    #[test]
    fn parses_amll_inline_translation_roman_and_single_agent_full() {
        let xml = r#"<tt xmlns="http://www.w3.org/ns/ttml"
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
            xmlns:itunes="http://music.apple.com/lyric-ttml-internal">
          <head>
            <metadata>
              <ttm:agent type="person" xml:id="v1"/>
              <itunes:songwriters><itunes:songwriter>Solo Artist</itunes:songwriter></itunes:songwriters>
            </metadata>
          </head>
          <body>
            <div>
              <p begin="00:01.000" end="00:03.000" ttm:agent="v1">
                <span begin="00:01.000" end="00:02.000">上</span><span begin="00:02.000" end="00:03.000">天</span>
                <span ttm:role="x-translation" xml:lang="en-US">Heaven</span>
                <span ttm:role="x-roman">shang tian</span>
                <span ttm:role="x-bg">
                  <span begin="00:02.500" end="00:03.000">(啊)</span>
                  <span ttm:role="x-translation">(Ah)</span>
                  <span ttm:role="x-roman">(a)</span>
                </span>
              </p>
            </div>
          </body>
        </tt>"#;

        let parsed = parse_ttml(xml).unwrap();
        assert_eq!(parsed.sync_type, "SYLLABLE_SYNCED");
        assert_eq!(parsed.songwriters, vec!["Solo Artist"]);
        assert_eq!(parsed.lines.len(), 1);
        let l = &parsed.lines[0];
        // 单人声部保持 Full
        assert_eq!(l.alignment, RichLyricAlignment::Full);
        assert_eq!(l.words, "上天");
        assert_eq!(l.translation, "Heaven");
        assert_eq!(l.pronunciation, "shang tian");
        assert_eq!(l.background_text, "啊");
        assert_eq!(l.background_translation, "Ah");
        assert_eq!(l.background_pronunciation, "a");
        assert_eq!(l.background_words.len(), 1);
        assert_eq!(l.background_words[0].text, "啊");
    }

    #[test]
    fn rejects_dtd_and_malformed_xml() {
        let xxe = r#"<!DOCTYPE foo [<!ENTITY xxe "boom">]><tt><body><p>&xxe;</p></body></tt>"#;
        assert!(parse_ttml(xxe).is_err());
        assert!(parse_ttml("").is_err());
        assert!(parse_ttml("<tt><unclosed>").is_err());
    }

    #[test]
    fn duet_alignment_follows_apple_music_s0_across_group_and_other() {
        let xml = r#"<tt xmlns="http://www.w3.org/ns/ttml"
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
            xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
            itunes:timing="Line">
          <head><metadata>
            <ttm:agent type="person" xml:id="v1"/>
            <ttm:agent type="other" xml:id="v2"/>
            <ttm:agent type="group" xml:id="v1000"/>
          </metadata></head>
          <body><div>
            <p begin="00:01.000" end="00:02.000" ttm:agent="v1">First singer</p>
            <p begin="00:02.000" end="00:03.000" ttm:agent="v1000">Chorus all</p>
            <p begin="00:03.000" end="00:04.000" ttm:agent="v1">Back to first</p>
            <p begin="00:04.000" end="00:05.000" ttm:agent="v2">Other singer</p>
            <p begin="00:05.000" end="00:06.000">No agent line</p>
          </div></body>
        </tt>"#;

        let parsed = parse_ttml(xml).unwrap();
        assert_eq!(parsed.sync_type, "LINE_SYNCED");
        assert_eq!(parsed.lines.len(), 5);
        assert_eq!(parsed.lines[0].alignment, RichLyricAlignment::Start);
        assert_eq!(parsed.lines[1].alignment, RichLyricAlignment::Full);
        // 跨越 Group 后与前一个非 Full 行同为 v1 -> 保持 Start
        assert_eq!(parsed.lines[2].alignment, RichLyricAlignment::Start);
        // 切换为 v2 -> End
        assert_eq!(parsed.lines[3].alignment, RichLyricAlignment::End);
        // 空 agent -> Full
        assert_eq!(parsed.lines[4].alignment, RichLyricAlignment::Full);
    }

    #[test]
    fn handles_other_agent_first_and_unsynced_timing() {
        let xml = r#"<tt xmlns="http://www.w3.org/ns/ttml"
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
            xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
            itunes:timing="None">
          <head><metadata>
            <ttm:agent type="person" xml:id="v1"/>
            <ttm:agent type="other" xml:id="v2"/>
          </metadata></head>
          <body><div>
            <p ttm:agent="v2">Spoken intro</p>
            <p ttm:agent="v1">Main verse</p>
          </div></body>
        </tt>"#;

        let parsed = parse_ttml(xml).unwrap();
        assert_eq!(parsed.sync_type, "UNSYNCED");
        assert_eq!(parsed.lines[0].alignment, RichLyricAlignment::End);
        assert_eq!(parsed.lines[1].alignment, RichLyricAlignment::Start);
    }

    #[test]
    fn preserves_multi_group_bg_parens_and_strips_nested_outer_parens() {
        let xml = r#"<tt xmlns="http://www.w3.org/ns/ttml"
            xmlns:ttm="http://www.w3.org/ns/ttml#metadata"
            xmlns:itunes="http://music.apple.com/lyric-ttml-internal"
            itunes:timing="Word">
          <body><div>
            <p begin="00:01.000" end="00:04.000">
              <span begin="00:01.000" end="00:02.000">Main</span>
              <span ttm:role="x-bg"><span begin="00:02.000" end="00:03.000">(ooh)</span> <span begin="00:03.000" end="00:04.000">(yeah)</span></span>
            </p>
            <p begin="00:05.000" end="00:07.000">
              <span begin="00:05.000" end="00:06.000">Untimed</span>
              <span ttm:role="x-bg">(ooh) (yeah)</span>
            </p>
            <p begin="00:08.000" end="00:10.000">
              <span begin="00:08.000" end="00:09.000">Nested</span>
              <span ttm:role="x-bg">(<span begin="00:09.000" end="00:09.500">ooh</span> <span begin="00:09.500" end="00:10.000">(yeah)</span>)</span>
            </p>
          </div></body>
        </tt>"#;

        let parsed = parse_ttml(xml).unwrap();
        assert_eq!(parsed.lines.len(), 3);

        // 多组括号 `(ooh) (yeah)` 不能被误剥成 `ooh) (yeah`
        assert_eq!(parsed.lines[0].background_text, "(ooh) (yeah)");
        assert_eq!(parsed.lines[0].background_words.len(), 3);
        assert_eq!(parsed.lines[0].background_words[0].text, "(ooh)");
        assert!(parsed.lines[0].background_words[1].is_whitespace);
        assert_eq!(parsed.lines[0].background_words[2].text, "(yeah)");

        assert_eq!(parsed.lines[1].background_text, "(ooh) (yeah)");

        // 真正包裹整段的外层括号（即使内部含嵌套括号）仍正常剥离
        assert_eq!(parsed.lines[2].background_text, "ooh (yeah)");
        assert_eq!(parsed.lines[2].background_words.len(), 3);
        assert_eq!(parsed.lines[2].background_words[0].text, "ooh");
        assert_eq!(parsed.lines[2].background_words[2].text, "(yeah)");
    }
}
