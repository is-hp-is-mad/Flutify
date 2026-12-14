//! Decryption, decompression and parsing of QQ Music QRC rich lyrics.
//!
//! Protocol notes:
//! 1. The `lyric` / `trans` / `roma` fields returned by
//!    `u.y.qq.com/cgi-bin/musicu.fcg` (`GetPlayLyricInfo`,
//!    `crypt: 1, qrc: 1, trans: 1, roma: 1`) are encrypted payloads encoded
//!    as uppercase hex;
//! 2. Underneath is QQ Music's custom 3DES-ECB (key
//!    `!@#)(*$%123ZXC!@!@#)(NHL`, with 32-bit little-endian word order, custom
//!    S-box offsets and D-half key compression offsets; not equivalent to
//!    standard FIPS 3DES);
//! 3. The decrypted byte stream is zlib-compressed (with a hard
//!    `<= 2 MiB` decompressed size limit against zip bombs);
//! 4. The decompressed UTF-8 text may be
//!    `<QrcInfos>...<Lyric_1 LyricType="1" LyricContent="..."/>` XML, plain
//!    QRC text, or fallback LRC (e.g. the `trans` translation track is
//!    usually plain LRC).

use std::io::Read;

use flate2::read::ZlibDecoder;

use crate::lrc;
use crate::rich_lyrics::{
    align_lrc_aux_lines, align_word_pronunciations, extract_songwriters_from_credit,
    infer_language, is_placeholder_aux_text, RichLyricAlignment, RichLyricLine, RichLyricWord,
    RichLyrics,
};

/// The 24-byte 3DES key specific to QQ Music QRC.
const QRC_3DES_KEY: &[u8; 24] = b"!@#)(*$%123ZXC!@!@#)(NHL";

/// Hard limit on decompressed output size (2 MiB), against malicious
/// oversized zlib archives (zip bombs).
pub const MAX_QRC_DECOMPRESSED_BYTES: usize = 2 * 1024 * 1024;

/// Hard limit on the input hex string (16 MiB hex = 8 MiB ciphertext).
const MAX_QRC_HEX_BYTES: usize = 16 * 1024 * 1024;

/// QQ Music's custom DES S-box (note that `SBOX[1][23] = 15` and
/// `SBOX[3][53] = 10` differ from standard FIPS DES).
const SBOX: [[u8; 64]; 8] = [
    [
        14, 4, 13, 1, 2, 15, 11, 8, 3, 10, 6, 12, 5, 9, 0, 7, 0, 15, 7, 4, 14, 2, 13, 1, 10, 6,
        12, 11, 9, 5, 3, 8, 4, 1, 14, 8, 13, 6, 2, 11, 15, 12, 9, 7, 3, 10, 5, 0, 15, 12, 8, 2, 4,
        9, 1, 7, 5, 11, 3, 14, 10, 0, 6, 13,
    ],
    [
        15, 1, 8, 14, 6, 11, 3, 4, 9, 7, 2, 13, 12, 0, 5, 10, 3, 13, 4, 7, 15, 2, 8, 15, 12, 0, 1,
        10, 6, 9, 11, 5, 0, 14, 7, 11, 10, 4, 13, 1, 5, 8, 12, 6, 9, 3, 2, 15, 13, 8, 10, 1, 3, 15,
        4, 2, 11, 6, 7, 12, 0, 5, 14, 9,
    ],
    [
        10, 0, 9, 14, 6, 3, 15, 5, 1, 13, 12, 7, 11, 4, 2, 8, 13, 7, 0, 9, 3, 4, 6, 10, 2, 8, 5,
        14, 12, 11, 15, 1, 13, 6, 4, 9, 8, 15, 3, 0, 11, 1, 2, 12, 5, 10, 14, 7, 1, 10, 13, 0, 6,
        9, 8, 7, 4, 15, 14, 3, 11, 5, 2, 12,
    ],
    [
        7, 13, 14, 3, 0, 6, 9, 10, 1, 2, 8, 5, 11, 12, 4, 15, 13, 8, 11, 5, 6, 15, 0, 3, 4, 7, 2,
        12, 1, 10, 14, 9, 10, 6, 9, 0, 12, 11, 7, 13, 15, 1, 3, 14, 5, 2, 8, 4, 3, 15, 0, 6, 10,
        10, 13, 8, 9, 4, 5, 11, 12, 7, 2, 14,
    ],
    [
        2, 12, 4, 1, 7, 10, 11, 6, 8, 5, 3, 15, 13, 0, 14, 9, 14, 11, 2, 12, 4, 7, 13, 1, 5, 0, 15,
        10, 3, 9, 8, 6, 4, 2, 1, 11, 10, 13, 7, 8, 15, 9, 12, 5, 6, 3, 0, 14, 11, 8, 12, 7, 1, 14,
        2, 13, 6, 15, 0, 9, 10, 4, 5, 3,
    ],
    [
        12, 1, 10, 15, 9, 2, 6, 8, 0, 13, 3, 4, 14, 7, 5, 11, 10, 15, 4, 2, 7, 12, 9, 5, 6, 1, 13,
        14, 0, 11, 3, 8, 9, 14, 15, 5, 2, 8, 12, 3, 7, 0, 4, 10, 1, 13, 11, 6, 4, 3, 2, 12, 9, 5,
        15, 10, 11, 14, 1, 7, 6, 0, 8, 13,
    ],
    [
        4, 11, 2, 14, 15, 0, 8, 13, 3, 12, 9, 7, 5, 10, 6, 1, 13, 0, 11, 7, 4, 9, 1, 10, 14, 3, 5,
        12, 2, 15, 8, 6, 1, 4, 11, 13, 12, 3, 7, 14, 10, 15, 6, 8, 0, 5, 9, 2, 6, 11, 13, 8, 1, 4,
        10, 7, 9, 5, 0, 15, 14, 2, 3, 12,
    ],
    [
        13, 2, 8, 4, 6, 15, 11, 1, 10, 9, 3, 14, 5, 0, 12, 7, 1, 15, 13, 8, 10, 3, 7, 4, 12, 5, 6,
        11, 0, 14, 9, 2, 7, 11, 4, 1, 9, 12, 14, 2, 0, 6, 10, 13, 15, 3, 5, 8, 2, 1, 14, 7, 4, 10,
        8, 13, 15, 12, 9, 0, 3, 5, 6, 11,
    ],
];

const KEY_RND_SHIFT: [u32; 16] = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1];
const KEY_PERM_C: [usize; 28] = [
    56, 48, 40, 32, 24, 16, 8, 0, 57, 49, 41, 33, 25, 17, 9, 1, 58, 50, 42, 34, 26, 18, 10, 2, 59,
    51, 43, 35,
];
const KEY_PERM_D: [usize; 28] = [
    62, 54, 46, 38, 30, 22, 14, 6, 61, 53, 45, 37, 29, 21, 13, 5, 60, 52, 44, 36, 28, 20, 12, 4,
    27, 19, 11, 3,
];
const KEY_COMPRESSION: [u32; 48] = [
    13, 16, 10, 23, 0, 4, 2, 27, 14, 5, 20, 9, 22, 18, 11, 3, 25, 7, 15, 6, 26, 19, 12, 1, 40, 51,
    30, 36, 46, 54, 29, 39, 50, 44, 32, 47, 43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31,
];
const IP_L: [usize; 32] = [
    57, 49, 41, 33, 25, 17, 9, 1, 59, 51, 43, 35, 27, 19, 11, 3, 61, 53, 45, 37, 29, 21, 13, 5, 63,
    55, 47, 39, 31, 23, 15, 7,
];
const IP_R: [usize; 32] = [
    56, 48, 40, 32, 24, 16, 8, 0, 58, 50, 42, 34, 26, 18, 10, 2, 60, 52, 44, 36, 28, 20, 12, 4, 62,
    54, 46, 38, 30, 22, 14, 6,
];
const P_PERM: [u32; 32] = [
    15, 6, 19, 20, 28, 11, 27, 16, 0, 14, 22, 25, 4, 17, 30, 9, 1, 7, 23, 13, 31, 26, 2, 8, 18, 12,
    29, 5, 21, 10, 3, 24,
];

#[inline]
fn bitnum(a: &[u8; 8], b: usize, c: u32) -> u32 {
    let idx = (b / 32) * 4 + 3 - (b % 32) / 8;
    let bit = (a[idx] >> (7 - (b % 8))) & 0x01;
    (bit as u32) << c
}

#[inline]
fn bitnum_intr(a: u32, b: u32, c: u32) -> u8 {
    (((a >> (31 - b)) & 0x01) as u8) << c
}

#[inline]
fn bitnum_intl(a: u32, b: u32, c: u32) -> u32 {
    ((a << b) & 0x8000_0000) >> c
}

#[inline]
fn sbox_idx(a: u8) -> usize {
    ((a & 0x20) | ((a & 0x1f) >> 1) | ((a & 0x01) << 4)) as usize
}

type DesSchedule = [[u8; 6]; 16];

fn des_key_schedule(key: &[u8; 8], decrypt: bool) -> DesSchedule {
    let mut c: u32 = 0;
    for (i, &perm) in KEY_PERM_C.iter().enumerate() {
        c |= bitnum(key, perm, (31 - i) as u32);
    }
    let mut d: u32 = 0;
    for (i, &perm) in KEY_PERM_D.iter().enumerate() {
        d |= bitnum(key, perm, (31 - i) as u32);
    }

    let mut schedule = [[0u8; 6]; 16];
    for (i, &shift) in KEY_RND_SHIFT.iter().enumerate() {
        c = ((c << shift) | (c >> (28 - shift))) & 0xffff_fff0;
        d = ((d << shift) | (d >> (28 - shift))) & 0xffff_fff0;
        let round = if decrypt { 15 - i } else { i };
        for (j, &kc) in KEY_COMPRESSION.iter().enumerate().take(24) {
            schedule[round][j / 8] |= bitnum_intr(c, kc, (7 - (j % 8)) as u32);
        }
        for (j, &kc) in KEY_COMPRESSION.iter().enumerate().skip(24) {
            // Historical offset in QQ's custom DES: uses `kc - 27` instead of
            // standard DES's `kc - 28`.
            schedule[round][j / 8] |= bitnum_intr(d, kc - 27, (7 - (j % 8)) as u32);
        }
    }
    schedule
}

fn des_f(state: u32, key: &[u8; 6]) -> u32 {
    let t1 = bitnum_intl(state, 31, 0)
        | ((state & 0xf000_0000) >> 1)
        | bitnum_intl(state, 4, 5)
        | bitnum_intl(state, 3, 6)
        | ((state & 0x0f00_0000) >> 3)
        | bitnum_intl(state, 8, 11)
        | bitnum_intl(state, 7, 12)
        | ((state & 0x00f0_0000) >> 5)
        | bitnum_intl(state, 12, 17)
        | bitnum_intl(state, 11, 18)
        | ((state & 0x000f_0000) >> 7)
        | bitnum_intl(state, 16, 23);

    let t2 = bitnum_intl(state, 15, 0)
        | ((state & 0x0000_f000) << 15)
        | bitnum_intl(state, 20, 5)
        | bitnum_intl(state, 19, 6)
        | ((state & 0x0000_0f00) << 13)
        | bitnum_intl(state, 24, 11)
        | bitnum_intl(state, 23, 12)
        | ((state & 0x0000_00f0) << 11)
        | bitnum_intl(state, 28, 17)
        | bitnum_intl(state, 27, 18)
        | ((state & 0x0000_000f) << 9)
        | bitnum_intl(state, 0, 23);

    let lrg = [
        ((t1 >> 24) as u8) ^ key[0],
        ((t1 >> 16) as u8) ^ key[1],
        ((t1 >> 8) as u8) ^ key[2],
        ((t2 >> 24) as u8) ^ key[3],
        ((t2 >> 16) as u8) ^ key[4],
        ((t2 >> 8) as u8) ^ key[5],
    ];

    let s = ((SBOX[0][sbox_idx(lrg[0] >> 2)] as u32) << 28)
        | ((SBOX[1][sbox_idx(((lrg[0] & 0x03) << 4) | (lrg[1] >> 4))] as u32) << 24)
        | ((SBOX[2][sbox_idx(((lrg[1] & 0x0f) << 2) | (lrg[2] >> 6))] as u32) << 20)
        | ((SBOX[3][sbox_idx(lrg[2] & 0x3f)] as u32) << 16)
        | ((SBOX[4][sbox_idx(lrg[3] >> 2)] as u32) << 12)
        | ((SBOX[5][sbox_idx(((lrg[3] & 0x03) << 4) | (lrg[4] >> 4))] as u32) << 8)
        | ((SBOX[6][sbox_idx(((lrg[4] & 0x0f) << 2) | (lrg[5] >> 6))] as u32) << 4)
        | (SBOX[7][sbox_idx(lrg[5] & 0x3f)] as u32);

    let mut out = 0u32;
    for (i, &p) in P_PERM.iter().enumerate() {
        out |= bitnum_intl(s, p, i as u32);
    }
    out
}

fn des_crypt_block(input: &[u8; 8], schedule: &DesSchedule) -> [u8; 8] {
    let mut s0 = 0u32;
    for (i, &p) in IP_L.iter().enumerate() {
        s0 |= bitnum(input, p, (31 - i) as u32);
    }
    let mut s1 = 0u32;
    for (i, &p) in IP_R.iter().enumerate() {
        s1 |= bitnum(input, p, (31 - i) as u32);
    }

    for round in schedule.iter().take(15) {
        let next = des_f(s1, round) ^ s0;
        s0 = s1;
        s1 = next;
    }
    s0 ^= des_f(s1, &schedule[15]);

    const INV_MAP: [(usize, u32); 8] = [
        (3, 7),
        (2, 6),
        (1, 5),
        (0, 4),
        (7, 3),
        (6, 2),
        (5, 1),
        (4, 0),
    ];
    let mut out = [0u8; 8];
    for (idx, b) in INV_MAP {
        out[idx] = bitnum_intr(s1, b, 7)
            | bitnum_intr(s0, b, 6)
            | bitnum_intr(s1, b + 8, 5)
            | bitnum_intr(s0, b + 8, 4)
            | bitnum_intr(s1, b + 16, 3)
            | bitnum_intr(s0, b + 16, 2)
            | bitnum_intr(s1, b + 24, 1)
            | bitnum_intr(s0, b + 24, 0);
    }
    out
}

fn triple_des_schedules(key: &[u8; 24], decrypt: bool) -> [DesSchedule; 3] {
    let mut k1 = [0u8; 8];
    let mut k2 = [0u8; 8];
    let mut k3 = [0u8; 8];
    k1.copy_from_slice(&key[0..8]);
    k2.copy_from_slice(&key[8..16]);
    k3.copy_from_slice(&key[16..24]);
    if decrypt {
        [
            des_key_schedule(&k3, true),
            des_key_schedule(&k2, false),
            des_key_schedule(&k1, true),
        ]
    } else {
        [
            des_key_schedule(&k1, false),
            des_key_schedule(&k2, true),
            des_key_schedule(&k3, false),
        ]
    }
}

fn triple_des_crypt_block(input: &[u8; 8], schedules: &[DesSchedule; 3]) -> [u8; 8] {
    let b1 = des_crypt_block(input, &schedules[0]);
    let b2 = des_crypt_block(&b1, &schedules[1]);
    des_crypt_block(&b2, &schedules[2])
}

fn hex_nibble(b: u8) -> Option<u8> {
    match b {
        b'0'..=b'9' => Some(b - b'0'),
        b'a'..=b'f' => Some(b - b'a' + 10),
        b'A'..=b'F' => Some(b - b'A' + 10),
        _ => None,
    }
}

fn decode_hex_strict(hex: &str) -> Result<Vec<u8>, String> {
    let trimmed = hex.trim();
    if trimmed.is_empty() {
        return Err("qrc: empty hex payload".to_string());
    }
    if trimmed.len() > MAX_QRC_HEX_BYTES {
        return Err("qrc: hex payload exceeds maximum allowed size".to_string());
    }
    let bytes = trimmed.as_bytes();
    if !bytes.len().is_multiple_of(2) {
        return Err("qrc: odd hex length".to_string());
    }
    let mut out = Vec::with_capacity(bytes.len() / 2);
    for pair in bytes.as_chunks::<2>().0 {
        let hi = hex_nibble(pair[0]).ok_or_else(|| "qrc: invalid hex character".to_string())?;
        let lo = hex_nibble(pair[1]).ok_or_else(|| "qrc: invalid hex character".to_string())?;
        out.push((hi << 4) | lo);
    }
    Ok(out)
}

/// Decrypts raw QRC ciphertext bytes and zlib-decompresses them with a hard
/// 2 MiB limit, returning UTF-8 text with the BOM removed.
pub fn decrypt_qrc_bytes(encrypted: &[u8]) -> Result<String, String> {
    if encrypted.is_empty() {
        return Err("qrc: empty encrypted bytes".to_string());
    }
    if !encrypted.len().is_multiple_of(8) {
        return Err("qrc: encrypted length is not a multiple of 8 bytes".to_string());
    }
    let schedules = triple_des_schedules(QRC_3DES_KEY, true);
    let mut decrypted = Vec::with_capacity(encrypted.len());
    for block in encrypted.as_chunks::<8>().0 {
        decrypted.extend_from_slice(&triple_des_crypt_block(block, &schedules));
    }

    let decoder = ZlibDecoder::new(decrypted.as_slice());
    let mut limited = decoder.take((MAX_QRC_DECOMPRESSED_BYTES + 1) as u64);
    let mut inflated = Vec::new();
    limited
        .read_to_end(&mut inflated)
        .map_err(|e| format!("qrc: zlib decompression failed: {e}"))?;
    if inflated.len() > MAX_QRC_DECOMPRESSED_BYTES {
        return Err(format!(
            "qrc: decompressed payload exceeds {} byte limit",
            MAX_QRC_DECOMPRESSED_BYTES
        ));
    }

    let text = String::from_utf8(inflated)
        .map_err(|e| format!("qrc: decompressed payload is not valid UTF-8: {e}"))?;
    Ok(text.strip_prefix('\u{FEFF}').unwrap_or(&text).to_string())
}

/// Decrypts a hex QRC payload string (3DES-ECB + zlib with a 2 MiB limit).
pub fn decrypt_qrc_hex(hex: &str) -> Result<String, String> {
    let raw = decode_hex_strict(hex)?;
    decrypt_qrc_bytes(&raw)
}

fn looks_like_qrc_hex(s: &str) -> bool {
    let t = s.trim();
    t.len() >= 16 && t.len().is_multiple_of(16) && t.bytes().all(|b| b.is_ascii_hexdigit())
}

/// Escapes bare `&` in XML text (without breaking existing entities
/// `&amp;` / `&#123;` / `&#x1A;`).
fn escape_bare_amps(xml: &str) -> String {
    let bytes = xml.as_bytes();
    let mut out = String::with_capacity(xml.len() + 16);
    let mut last = 0usize;
    let mut i = 0usize;
    while i < bytes.len() {
        if bytes[i] == b'&' {
            let mut valid = false;
            if let Some(semi_rel) = xml[i + 1..].find(';') {
                let entity = &xml[i + 1..i + 1 + semi_rel];
                if !entity.is_empty() && entity.len() <= 10 {
                    if let Some(num) = entity.strip_prefix('#') {
                        if let Some(hex) = num.strip_prefix(['x', 'X']) {
                            valid = !hex.is_empty() && hex.bytes().all(|c| c.is_ascii_hexdigit());
                        } else {
                            valid = !num.is_empty() && num.bytes().all(|c| c.is_ascii_digit());
                        }
                    } else {
                        valid = entity.bytes().all(|c| c.is_ascii_alphabetic());
                    }
                }
            }
            if !valid {
                out.push_str(&xml[last..i]);
                out.push_str("&amp;");
                last = i + 1;
            }
        }
        i += 1;
    }
    out.push_str(&xml[last..]);
    out
}

fn unescape_xml_entities(input: &str) -> String {
    if !input.contains('&') {
        return input.to_string();
    }
    let mut out = String::with_capacity(input.len());
    let mut rest = input;
    while let Some(amp) = rest.find('&') {
        out.push_str(&rest[..amp]);
        let after = &rest[amp + 1..];
        if let Some(semi) = after.find(';') {
            let ent = &after[..semi];
            let decoded = match ent {
                "amp" => Some("&".to_string()),
                "lt" => Some("<".to_string()),
                "gt" => Some(">".to_string()),
                "quot" => Some("\"".to_string()),
                "apos" => Some("'".to_string()),
                _ if ent.starts_with('#') => {
                    let code = if let Some(h) = ent[1..].strip_prefix(['x', 'X']) {
                        u32::from_str_radix(h, 16).ok()
                    } else {
                        ent[1..].parse::<u32>().ok()
                    };
                    code.and_then(char::from_u32).map(|c| c.to_string())
                }
                _ => None,
            };
            if let Some(s) = decoded {
                out.push_str(&s);
                rest = &after[semi + 1..];
                continue;
            }
        }
        out.push('&');
        rest = after;
    }
    out.push_str(rest);
    out
}

/// Turns bare `\r`/`\n` inside double-quoted XML attribute values into the
/// character entities `&#13;`/`&#10;`.
///
/// XML 1.0 §3.3.3 requires parsers to normalize literal line breaks in
/// attribute values to spaces; QQ Music puts multi-line QRC text directly in
/// the `LyricContent="..."` attribute without escaping line breaks, so
/// unless they become `&#10;` first, `roxmltree` squashes the whole song
/// into one line.
fn preserve_attr_newlines(xml: &str) -> String {
    let mut out = String::with_capacity(xml.len() + 256);
    let mut in_tag = false;
    let mut in_quote = false;
    for ch in xml.chars() {
        if !in_tag {
            if ch == '<' {
                in_tag = true;
            }
            out.push(ch);
        } else if !in_quote {
            if ch == '"' {
                in_quote = true;
            } else if ch == '>' {
                in_tag = false;
            }
            out.push(ch);
        } else {
            match ch {
                '"' => {
                    in_quote = false;
                    out.push('"');
                }
                '\n' => out.push_str("&#10;"),
                '\r' => out.push_str("&#13;"),
                other => out.push(other),
            }
        }
    }
    out
}

/// Extracts the `LyricContent` body of `<Lyric_1 ... LyricContent="..."/>`
/// from QRC XML.
///
/// Prefers strict parsing with `roxmltree` (converting bare line breaks in
/// attributes to `&#10;` beforehand to keep the multi-line structure); falls
/// back to a safe extraction when QQ Music occasionally emits an unescaped
/// `&` or a bare quote inside an attribute.
pub fn extract_qrc_xml_content(xml: &str) -> Option<String> {
    let trimmed = xml.trim();
    if !trimmed.contains("<Lyric") && !trimmed.contains("<QrcInfos") {
        return None;
    }

    let try_dom = |src: &str| -> Option<String> {
        let doc = roxmltree::Document::parse(src).ok()?;
        for node in doc.descendants() {
            if !node.is_element() {
                continue;
            }
            if node.tag_name().name() == "Lyric_1" || node.has_attribute("LyricContent") {
                if let Some(content) = node.attribute("LyricContent") {
                    return Some(content.to_string());
                }
            }
        }
        None
    };

    let preserved = preserve_attr_newlines(trimmed);
    if let Some(c) = try_dom(&preserved) {
        return Some(c);
    }
    let sanitized = escape_bare_amps(&preserved);
    if let Some(c) = try_dom(&sanitized) {
        return Some(c);
    }

    // Fallback: handles QQ's dirty XML where `LyricContent="..."` contains
    // unescaped double quotes;
    // first cut the search range before the next `<Lyric_` / `</LyricInfo` /
    // `</QrcInfos`, so it does not swallow `<Lyric_2>` across tags.
    let marker = "LyricContent=\"";
    let start = trimmed.find(marker)? + marker.len();
    let tail = &trimmed[start..];
    let bounded_end = [
        tail.find("<Lyric_"),
        tail.find("</LyricInfo"),
        tail.find("</QrcInfos"),
    ]
    .into_iter()
    .flatten()
    .min()
    .unwrap_or(tail.len());
    let bounded = &tail[..bounded_end];
    let end = bounded
        .rfind("\"/>")
        .or_else(|| bounded.rfind("\" />"))
        .or_else(|| bounded.rfind("\">"))?;
    Some(unescape_xml_entities(&bounded[..end]))
}

/// Parses a leading ASCII decimal non-negative integer, returning
/// `(end position, value)`.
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

/// Parses the line header `[startMs,durMs]`, returning
/// `(line body start index, start_ms, dur_ms)`.
fn parse_qrc_line_header(line: &str) -> Option<(usize, i64, i64)> {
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

/// Matches `(startMs,durMs)` at `b[pos..]` (also accepting an optional third
/// field, `(startMs,durMs,x)`).
fn match_qrc_word_tag(b: &[u8], pos: usize) -> Option<(usize, i64, i64)> {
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

/// Parses plain QRC lyrics text (supports an outer XML wrapper or raw QRC
/// lines; falls back to enhanced LRC automatically when there are no QRC
/// lines).
pub fn parse_qrc_content(content: &str) -> RichLyrics {
    let body_owned = extract_qrc_xml_content(content);
    let body = body_owned.as_deref().unwrap_or(content);

    let mut offset_ms: i64 = 0;
    let mut lines: Vec<RichLyricLine> = Vec::new();
    let mut songwriters: Vec<String> = Vec::new();

    for raw in body.split('\n') {
        let line = raw.trim_end_matches('\r');
        let trimmed = line.trim();
        if trimmed.is_empty() {
            continue;
        }
        // Parse [offset:123]: by LRC convention, a positive value shifts the
        // lyrics earlier (subtract offset from the timeline), a negative one
        // later
        if let Some(inner) = trimmed.strip_prefix("[offset:").and_then(|s| s.strip_suffix(']')) {
            if let Ok(v) = inner.trim().parse::<i64>() {
                offset_ms = v.clamp(-600_000, 600_000);
            }
            continue;
        }
        let Some((rest_start, raw_line_start, raw_line_dur)) = parse_qrc_line_header(trimmed)
        else {
            continue;
        };

        let line_start = raw_line_start.saturating_sub(offset_ms).max(0);
        let line_dur = raw_line_dur.max(0);
        let rest = &trimmed[rest_start..];
        let b = rest.as_bytes();

        let mut words_vec: Vec<RichLyricWord> = Vec::new();
        let mut cursor = 0usize;
        let mut last_end = 0usize;

        while cursor < b.len() {
            if b[cursor] == b'(' {
                if let Some((tag_end, w_start_raw, w_dur_raw)) = match_qrc_word_tag(b, cursor) {
                    let word_text = &rest[last_end..cursor];
                    if !word_text.is_empty() {
                        let w_start = w_start_raw.saturating_sub(offset_ms).max(0);
                        let w_end = w_start.saturating_add(w_dur_raw.max(0));
                        let is_ws = word_text.chars().all(|c| c.is_whitespace());
                        words_vec.push(RichLyricWord {
                            start_time_ms: w_start,
                            end_time_ms: w_end,
                            text: word_text.to_string(),
                            pronunciation: String::new(),
                            is_whitespace: is_ws,
                        });
                    }
                    cursor = tag_end;
                    last_end = tag_end;
                    continue;
                }
            }
            cursor += 1;
        }

        // Keep the untimed trailing text after the last `(start,dur)` tag
        // (e.g. a closing `)` at the end of the line)
        if !words_vec.is_empty() && last_end < rest.len() {
            let trailing = &rest[last_end..];
            if !trailing.trim().is_empty() {
                let prev_end = words_vec.last().map_or(line_start, |w| w.end_time_ms);
                let line_end = line_start.saturating_add(line_dur).max(prev_end);
                words_vec.push(RichLyricWord {
                    start_time_ms: prev_end,
                    end_time_ms: line_end,
                    text: trailing.to_string(),
                    pronunciation: String::new(),
                    is_whitespace: false,
                });
            }
        }

        let full_text = if !words_vec.is_empty() {
            let mut s = String::new();
            for w in &words_vec {
                s.push_str(&w.text);
            }
            s.trim().to_string()
        } else {
            rest.trim().to_string()
        };

        if line_start <= 30_000 {
            extract_songwriters_from_credit(&full_text, &mut songwriters);
        }

        let max_word_end = words_vec.iter().map(|w| w.end_time_ms).max();
        let computed_end = line_start.saturating_add(line_dur);
        let end_time_ms = match max_word_end {
            Some(we) => Some(computed_end.max(we)),
            None => Some(computed_end),
        };

        lines.push(RichLyricLine {
            start_time_ms: line_start,
            end_time_ms,
            words: full_text,
            translation: String::new(),
            pronunciation: String::new(),
            word_timings: words_vec,
            background_words: Vec::new(),
            background_text: String::new(),
            background_translation: String::new(),
            background_pronunciation: String::new(),
            agent_id: None,
            alignment: RichLyricAlignment::Full,
        });
    }

    if lines.is_empty() {
        // Some old songs return only standard LRC even when `qrc: 1` is
        // requested; fall back gracefully to enhanced LRC parsing.
        return lrc::parse_enhanced_lrc(body);
    }

    lines.sort_by_key(|l| l.start_time_ms);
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

fn decode_optional_aux_payload(input: Option<&str>) -> Result<Option<String>, String> {
    let Some(raw) = input else {
        return Ok(None);
    };
    let trimmed = raw.trim();
    if trimmed.is_empty() {
        return Ok(None);
    }
    if looks_like_qrc_hex(trimmed) {
        decrypt_qrc_hex(trimmed).map(Some)
    } else {
        Ok(Some(trimmed.to_string()))
    }
}

/// Aligns the decrypted `roma` QRC/LRC to the main QRC lyrics (both
/// line-level `pronunciation` and per-word `word.pronunciation`).
fn attach_roma(lines: &mut [RichLyricLine], roma_text: &str) {
    let roma_parsed = parse_qrc_content(roma_text);
    if roma_parsed.lines.is_empty() {
        return;
    }
    let mut claimed = vec![false; lines.len()];
    for rline in &roma_parsed.lines {
        if is_placeholder_aux_text(&rline.words) {
            continue;
        }
        let mut best_idx: Option<usize> = None;
        let mut best_diff = 501i64;
        for (i, line) in lines.iter().enumerate() {
            if claimed[i] {
                continue;
            }
            let diff = (line.start_time_ms - rline.start_time_ms).abs();
            if diff <= 500 && diff < best_diff {
                best_diff = diff;
                best_idx = Some(i);
                if diff == 0 {
                    break;
                }
            }
        }
        if let Some(idx) = best_idx {
            claimed[idx] = true;
            lines[idx].pronunciation = rline.words.trim().to_string();
            if !rline.word_timings.is_empty() && !lines[idx].word_timings.is_empty() {
                align_word_pronunciations(&mut lines[idx].word_timings, &rline.word_timings);
            }
        }
    }
}

/// Aligns the decrypted `trans` (LRC or QRC) to the main QRC lyrics,
/// skipping `"//"` placeholder lines.
fn attach_trans(lines: &mut [RichLyricLine], trans_text: &str) {
    // Try LRC first (QQ `trans` is LRC in the vast majority of cases)
    let body_owned = extract_qrc_xml_content(trans_text);
    let body = body_owned.as_deref().unwrap_or(trans_text);
    let lrc_lines = lrc::parse_lrc(body);
    if !lrc_lines.is_empty() {
        align_lrc_aux_lines(lines, &lrc_lines, 500, |line, t| {
            line.translation = t.to_string();
        });
        return;
    }
    // If `trans` itself is QRC, align by line start
    let qrc_trans = parse_qrc_content(body);
    let as_lrc: Vec<lrc::LyricLine> = qrc_trans
        .lines
        .into_iter()
        .map(|l| lrc::LyricLine {
            start_time_ms: l.start_time_ms,
            words: l.words,
        })
        .collect();
    align_lrc_aux_lines(lines, &as_lrc, 500, |line, t| {
        line.translation = t.to_string();
    });
}

/// End-to-end decryption and parsing of QQ Music QRC lyrics, plus the
/// optional `trans` (translation) and `roma` (per-word romanization).
///
/// - `lyric_hex` must be the hex encrypted payload returned by QQ
///   `GetPlayLyricInfo` (3DES decryption and the 2 MiB decompression limit
///   are enforced);
/// - `trans_hex_or_text` / `roma_hex_or_text` accept hex ciphertext or plain
///   LRC/QRC.
pub fn decrypt_and_parse_qrc(
    lyric_hex: &str,
    trans_hex_or_text: Option<&str>,
    roma_hex_or_text: Option<&str>,
) -> Result<RichLyrics, String> {
    let lyric_xml = decrypt_qrc_hex(lyric_hex)?;
    let mut parsed = parse_qrc_content(&lyric_xml);

    if let Some(trans_plain) = decode_optional_aux_payload(trans_hex_or_text)? {
        attach_trans(&mut parsed.lines, &trans_plain);
    }
    if let Some(roma_plain) = decode_optional_aux_payload(roma_hex_or_text)? {
        attach_roma(&mut parsed.lines, &roma_plain);
    }
    Ok(parsed)
}

#[cfg(test)]
mod tests {
    use super::*;
    use flate2::write::ZlibEncoder;
    use flate2::Compression;
    use std::io::Write;

    /// Test only: encodes plain text with the same zlib + 3DES-ECB +
    /// uppercase hex as QQ Music.
    fn encrypt_for_test(plaintext: &[u8]) -> String {
        let mut encoder = ZlibEncoder::new(Vec::new(), Compression::default());
        encoder.write_all(plaintext).unwrap();
        let mut compressed = encoder.finish().unwrap();
        let rem = compressed.len() % 8;
        if rem != 0 {
            compressed.resize(compressed.len() + (8 - rem), 0);
        }
        let schedules = triple_des_schedules(QRC_3DES_KEY, false);
        let mut out = String::with_capacity(compressed.len() * 2);
        for block in compressed.as_chunks::<8>().0 {
            let enc = triple_des_crypt_block(block, &schedules);
            for byte in enc {
                out.push_str(&format!("{byte:02X}"));
            }
        }
        out
    }

    #[test]
    fn decrypts_real_qq_music_lemon_qrc_trans_and_roma() {
        let fixture_json = include_str!("../tests/fixtures/qq_qrc_lemon.json");
        let v: serde_json::Value = serde_json::from_str(fixture_json).unwrap();
        let lyric_hex = v["lyric"].as_str().unwrap();
        let trans_hex = v["trans"].as_str().unwrap();
        let roma_hex = v["roma"].as_str().unwrap();

        let decrypted_xml = decrypt_qrc_hex(lyric_hex).expect("real QQ QRC hex must decrypt");
        assert!(decrypted_xml.contains("<Lyric_1"));
        assert!(decrypted_xml.contains("LyricContent="));

        let rich = decrypt_and_parse_qrc(lyric_hex, Some(trans_hex), Some(roma_hex))
            .expect("full QRC parse must succeed");
        assert_eq!(rich.sync_type, "SYLLABLE_SYNCED");
        assert_eq!(rich.language, "ja");
        assert!(rich.lines.len() > 20);
        assert!(rich.songwriters.iter().any(|s| s.contains("米津玄師")));

        // Check the per-character timing slices, Chinese translation and
        // per-character romanization alignment of the first lead vocal line
        // `夢ならば`
        let yume_line = rich
            .lines
            .iter()
            .find(|l| l.words == "夢ならば")
            .expect("expected 夢ならば line");
        assert_eq!(yume_line.start_time_ms, 1547);
        assert_eq!(yume_line.end_time_ms, Some(1547 + 1152));
        assert_eq!(yume_line.translation, "如果只是一场梦");
        assert_eq!(yume_line.pronunciation, "yu me na ra ba");
        assert_eq!(yume_line.word_timings.len(), 4);
        assert_eq!(yume_line.word_timings[0].text, "夢");
        assert_eq!(yume_line.word_timings[0].pronunciation, "yu me");
        assert_eq!(yume_line.word_timings[1].text, "な");
        assert_eq!(yume_line.word_timings[1].pronunciation, "na");

        // Check that `//` placeholder translations are not treated as real
        // translations
        assert!(rich.lines.iter().all(|l| l.translation != "//"));
    }

    #[test]
    fn offset_tag_follows_lrc_convention_positive_shifts_earlier() {
        // LRC `[offset:]`: a positive value shows lyrics earlier (subtract),
        // a negative one later (add), never below 0
        let earlier = parse_qrc_content("[offset:500]\n[2000,1000]a(2000,400)b(2400,600)");
        assert_eq!(earlier.lines[0].start_time_ms, 1500);
        assert_eq!(earlier.lines[0].end_time_ms, Some(2500));
        assert_eq!(earlier.lines[0].word_timings[0].start_time_ms, 1500);
        assert_eq!(earlier.lines[0].word_timings[1].start_time_ms, 1900);
        assert_eq!(earlier.lines[0].word_timings[1].end_time_ms, 2500);

        let later = parse_qrc_content("[offset:-300]\n[2000,1000]a(2000,1000)");
        assert_eq!(later.lines[0].start_time_ms, 2300);
        assert_eq!(later.lines[0].word_timings[0].start_time_ms, 2300);

        let clamped = parse_qrc_content("[offset:5000]\n[2000,1000]a(2000,1000)");
        assert_eq!(clamped.lines[0].start_time_ms, 0);
        assert_eq!(clamped.lines[0].word_timings[0].start_time_ms, 0);
    }

    #[test]
    fn rejects_zip_bomb_over_2_mib() {
        let bomb = vec![b'A'; MAX_QRC_DECOMPRESSED_BYTES + 4096];
        let hex = encrypt_for_test(&bomb);
        let err = decrypt_qrc_hex(&hex).unwrap_err();
        assert!(
            err.contains("limit"),
            "expected zip-bomb limit error, got: {err}"
        );
    }

    #[test]
    fn rejects_malformed_hex_odd_block_and_corrupt_zlib_without_panicking() {
        assert!(decrypt_qrc_hex("").is_err());
        assert!(decrypt_qrc_hex("ABC").is_err());
        assert!(decrypt_qrc_hex("ZZZZZZZZZZZZZZZZ").is_err());
        // Valid hex but not a multiple of 8 bytes (6 bytes = 12 hex
        // characters)
        assert!(decrypt_qrc_hex("001122334455").is_err());
        // Valid 8-byte ciphertext, but not valid zlib after decryption
        assert!(decrypt_qrc_hex("0011223344556677").is_err());
    }

    #[test]
    fn handles_parens_emoji_and_unescaped_xml_safely() {
        let dirty_xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\
            <QrcInfos><LyricInfo><Lyric_1 LyricType=\"1\" LyricContent=\"[0,2000]Hello & (world) 🎵(0,1000) \"yeah\"(1000,1000)\"/></LyricInfo></QrcInfos>";
        let hex = encrypt_for_test(dirty_xml.as_bytes());
        let parsed = decrypt_and_parse_qrc(&hex, None, None).unwrap();
        assert_eq!(parsed.lines.len(), 1);
        assert_eq!(parsed.lines[0].words, "Hello & (world) 🎵 \"yeah\"");
        assert_eq!(parsed.lines[0].word_timings.len(), 2);
        assert_eq!(parsed.lines[0].word_timings[0].text, "Hello & (world) 🎵");
        assert_eq!(parsed.lines[0].word_timings[1].text, " \"yeah\"");
    }

    #[test]
    fn falls_back_to_lrc_when_decrypted_payload_is_plain_lrc() {
        let plain_lrc = "[00:01.00]First line\n[00:04.50]Second line";
        let hex = encrypt_for_test(plain_lrc.as_bytes());
        let parsed = decrypt_and_parse_qrc(&hex, None, None).unwrap();
        assert_eq!(parsed.sync_type, "LINE_SYNCED");
        assert_eq!(parsed.lines.len(), 2);
        assert_eq!(parsed.lines[0].start_time_ms, 1000);
        assert_eq!(parsed.lines[0].words, "First line");
    }

    #[test]
    fn preserves_trailing_untimed_text_and_bounds_dirty_multi_lyric_xml() {
        let dirty_multi = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\
            <QrcInfos><LyricInfo>\
            <Lyric_1 LyricType=\"1\" LyricContent=\"[0,2000]((0,100)ooh \"yeah\"(100,1900))\"/>\
            <Lyric_2 LyricType=\"2\" LyricContent=\"[0,2000]second(0,2000)\"/>\
            </LyricInfo></QrcInfos>";
        let hex = encrypt_for_test(dirty_multi.as_bytes());
        let parsed = decrypt_and_parse_qrc(&hex, None, None).unwrap();
        assert_eq!(parsed.lines.len(), 1);
        assert_eq!(parsed.lines[0].words, "(ooh \"yeah\")");
        assert_eq!(parsed.lines[0].word_timings.len(), 3);
        assert_eq!(parsed.lines[0].word_timings[0].text, "(");
        assert_eq!(parsed.lines[0].word_timings[1].text, "ooh \"yeah\"");
        assert_eq!(parsed.lines[0].word_timings[2].text, ")");
        assert_eq!(parsed.lines[0].word_timings[2].start_time_ms, 2000);
        assert_eq!(parsed.lines[0].word_timings[2].end_time_ms, 2000);
    }
}
