use std::collections::HashMap;
use crate::{PlayPlayError, Result};

pub fn encode_varint(mut v: u64, out: &mut Vec<u8>) {
    loop {
        let b = (v & 0x7F) as u8;
        v >>= 7;
        if v != 0 {
            out.push(b | 0x80);
        } else {
            out.push(b);
            break;
        }
    }
}

pub fn decode_varint(buf: &[u8], pos: &mut usize) -> Result<u64> {
    let mut res = 0u64;
    let mut shift = 0u32;
    while *pos < buf.len() {
        let b = buf[*pos];
        *pos += 1;
        res |= ((b & 0x7F) as u64) << shift;
        if (b & 0x80) == 0 {
            return Ok(res);
        }
        shift += 7;
        if shift >= 64 {
            return Err(PlayPlayError::Protocol("varint overflow".into()));
        }
    }
    Err(PlayPlayError::Protocol("truncated varint".into()))
}

pub fn encode_varint_field(field_num: u32, val: u64, out: &mut Vec<u8>) {
    if val == 0 {
        return;
    }
    encode_varint(((field_num as u64) << 3) | 0, out);
    encode_varint(val, out);
}

pub fn encode_bytes_field(field_num: u32, data: &[u8], out: &mut Vec<u8>) {
    if data.is_empty() {
        return;
    }
    encode_varint(((field_num as u64) << 3) | 2, out);
    encode_varint(data.len() as u64, out);
    out.extend_from_slice(data);
}

#[derive(Debug)]
pub enum PbVal<'a> {
    Varint(u64),
    Bytes(&'a [u8]),
}

pub fn parse_fields(buf: &[u8]) -> Result<Vec<(u32, PbVal<'_>)>> {
    let mut pos = 0usize;
    let mut out = Vec::new();
    while pos < buf.len() {
        let tag = decode_varint(buf, &mut pos)?;
        let fn_num = (tag >> 3) as u32;
        let wt = (tag & 7) as u8;
        match wt {
            0 => {
                let v = decode_varint(buf, &mut pos)?;
                out.push((fn_num, PbVal::Varint(v)));
            }
            2 => {
                let len = decode_varint(buf, &mut pos)? as usize;
                if pos + len > buf.len() {
                    return Err(PlayPlayError::Protocol("truncated bytes field".into()));
                }
                out.push((fn_num, PbVal::Bytes(&buf[pos..pos + len])));
                pos += len;
            }
            1 => {
                if pos + 8 > buf.len() {
                    break;
                }
                pos += 8;
            }
            5 => {
                if pos + 4 > buf.len() {
                    break;
                }
                pos += 4;
            }
            _ => break,
        }
    }
    Ok(out)
}

pub fn encode_playplay_request(version: u64, token: &[u8; 16], timestamp: u64) -> Vec<u8> {
    let mut out = Vec::with_capacity(40);
    encode_varint_field(1, version, &mut out);
    encode_bytes_field(2, token, &mut out);
    encode_varint_field(4, 1, &mut out); // INTERACTIVE
    encode_varint_field(5, 1, &mut out); // AUDIO_TRACK
    encode_varint_field(6, timestamp, &mut out);
    out
}

pub fn parse_playplay_response(data: &[u8]) -> Result<[u8; 16]> {
    for (fn_num, val) in parse_fields(data)? {
        if fn_num == 1 {
            if let PbVal::Bytes(b) = val {
                if b.len() == 16 {
                    let mut key = [0u8; 16];
                    key.copy_from_slice(b);
                    return Ok(key);
                }
            }
        }
    }
    Err(PlayPlayError::Protocol("playplay-invalid-key: missing 16B obfuscated_key".into()))
}

pub fn encode_client_token_request(client_version: &str, client_id: &str, device_id: &str) -> Vec<u8> {
    let mut win_data = Vec::new();
    encode_varint_field(1, 10, &mut win_data);
    encode_varint_field(3, 22631, &mut win_data);
    encode_varint_field(5, 9, &mut win_data);

    let mut plat_data = Vec::new();
    encode_bytes_field(4, &win_data, &mut plat_data);

    let mut sdk_data = Vec::new();
    encode_bytes_field(1, &plat_data, &mut sdk_data);
    encode_bytes_field(2, device_id.as_bytes(), &mut sdk_data);

    let mut client_data = Vec::new();
    encode_bytes_field(1, client_version.as_bytes(), &mut client_data);
    encode_bytes_field(2, client_id.as_bytes(), &mut client_data);
    encode_bytes_field(3, &sdk_data, &mut client_data);

    let mut req = Vec::new();
    encode_varint_field(1, 1, &mut req);
    encode_bytes_field(2, &client_data, &mut req);
    req
}

pub fn encode_extended_metadata_request(track_id: &str) -> Vec<u8> {
    let uri = format!("spotify:track:{track_id}");
    let mut q1 = Vec::new();
    encode_varint_field(1, 10, &mut q1); // TRACK_V4
    let mut q2 = Vec::new();
    encode_varint_field(1, 52, &mut q2); // AUDIO_FILES

    let mut ent = Vec::new();
    encode_bytes_field(1, uri.as_bytes(), &mut ent);
    encode_bytes_field(2, &q1, &mut ent);
    encode_bytes_field(2, &q2, &mut ent);

    let mut body = Vec::new();
    encode_bytes_field(2, &ent, &mut body);
    body
}

pub fn extract_ogg_file_id_from_metadata(meta_pb: &[u8]) -> Result<String> {
    let mut files: HashMap<u64, String> = HashMap::new();
    fn scan(buf: &[u8], depth: usize, files: &mut HashMap<u64, String>) {
        if depth > 6 {
            return;
        }
        let Ok(flds) = parse_fields(buf) else { return };
        let mut f1: Option<&[u8]> = None;
        let mut f2: Option<u64> = None;
        for (fn_num, v) in &flds {
            match (fn_num, v) {
                (1, PbVal::Bytes(b)) if b.len() == 20 => f1 = Some(b),
                (2, PbVal::Varint(n)) => f2 = Some(*n),
                _ => {}
            }
        }
        if let (Some(fid), Some(fmt)) = (f1, f2) {
            if flds.len() <= 3 && !fid.starts_with(&[0xAB, 0x67, 0x61, 0x6D]) {
                files.insert(fmt, hex::encode(fid));
                return;
            }
        }
        for (_, v) in flds {
            if let PbVal::Bytes(b) = v {
                if b.len() >= 22 {
                    scan(b, depth + 1, files);
                }
            }
        }
    }
    scan(meta_pb, 0, &mut files);
    for preferred in [1u64, 2, 0] {
        if let Some(fid) = files.remove(&preferred) {
            return Ok(fid);
        }
    }
    Err(PlayPlayError::Protocol("No OGG Vorbis AudioFile found in extended-metadata".into()))
}

/// Extracts the first CDN URL from a `storage-resolve/v2` protobuf payload.
pub fn parse_storage_resolve_url(pb: &[u8]) -> Result<String> {
    for (fn_num, val) in parse_fields(pb)? {
        if fn_num == 2 {
            if let PbVal::Bytes(b) = val {
                if let Ok(url) = std::str::from_utf8(b) {
                    if url.starts_with("http") {
                        return Ok(url.to_string());
                    }
                }
            }
        }
    }
    Err(PlayPlayError::Protocol("storage-resolve returned no CDN URL".into()))
}

/// Parses Spotify Desktop's `dbrts` (DpopBoundRefreshTokenStorage) protobuf
/// into `(refresh_token, dpop_private_key_pem)`.
pub fn parse_dbrts(raw: &[u8]) -> Result<(String, String)> {
    let top = parse_fields(raw)?;
    let item_bytes = top
        .into_iter()
        .find_map(|(fn_num, v)| match (fn_num, v) {
            (1, PbVal::Bytes(b)) => Some(b),
            _ => None,
        })
        .ok_or_else(|| PlayPlayError::Protocol("dbrts missing item".into()))?;
    let item = parse_fields(item_bytes)?;
    let mut rt_bytes: Option<&[u8]> = None;
    let mut dpop_bytes: Option<&[u8]> = None;
    for (fn_num, v) in item {
        match (fn_num, v) {
            (1, PbVal::Bytes(b)) => rt_bytes = Some(b),
            (2, PbVal::Bytes(b)) => dpop_bytes = Some(b),
            _ => {}
        }
    }
    let rt_raw = rt_bytes
        .and_then(|b| parse_fields(b).ok())
        .and_then(|fs| {
            fs.into_iter().find_map(|(n, v)| match (n, v) {
                (1, PbVal::Bytes(s)) => Some(s),
                _ => None,
            })
        })
        .ok_or_else(|| PlayPlayError::Protocol("dbrts missing refresh token".into()))?;
    let dpop_inner = dpop_bytes
        .and_then(|b| parse_fields(b).ok())
        .and_then(|fs| {
            fs.into_iter().find_map(|(n, v)| match (n, v) {
                (1, PbVal::Bytes(s)) => Some(s),
                _ => None,
            })
        })
        .and_then(|b| parse_fields(b).ok())
        .and_then(|fs| {
            fs.into_iter().find_map(|(n, v)| match (n, v) {
                (1, PbVal::Bytes(s)) => Some(s),
                _ => None,
            })
        })
        .ok_or_else(|| PlayPlayError::Protocol("dbrts missing DPoP key".into()))?;
    let refresh = std::str::from_utf8(rt_raw)
        .map_err(|e| PlayPlayError::Protocol(format!("invalid refresh utf8: {e}")))?
        .to_string();
    let pem = std::str::from_utf8(dpop_inner)
        .map_err(|e| PlayPlayError::Protocol(format!("invalid pem utf8: {e}")))?
        .to_string();
    if refresh.is_empty() || !pem.contains("PRIVATE KEY") {
        return Err(PlayPlayError::Protocol("dbrts incomplete credentials".into()));
    }
    Ok((refresh, pem))
}
