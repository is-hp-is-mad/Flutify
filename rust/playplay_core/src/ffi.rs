//! C-ABI export layer for Flutify (Dart FFI), HarmonyOS NEXT, Android, and iOS.
//! Zero external DLLs, zero Unicorn, 100% pure Rust.

use std::cell::RefCell;
use std::ffi::CStr;
use std::os::raw::c_char;
use std::path::Path;
use std::slice;
use std::time::{SystemTime, UNIX_EPOCH};

use p256::ecdsa::SigningKey;
use p256::pkcs8::{EncodePrivateKey, LineEnding};
use rand_core::OsRng;

use crate::crypto::{
    decrypt_aes128_ctr_in_place, decrypt_aes128_ctr_range, generate_pkce_json, make_dpop_jwt,
};
use crate::lifted::extract_audio_key_cached;
use crate::logger;
use crate::lyrics_fmt;
use crate::palette;
use crate::proto;
use crate::qr;
use crate::rhythm;
use crate::{PLAYPLAY_TOKEN, PLAYPLAY_VERSION};

thread_local! {
    static LAST_ERROR: RefCell<String> = const { RefCell::new(String::new()) };
}

fn set_last_error(message: impl Into<String>) {
    LAST_ERROR.with(|slot| {
        *slot.borrow_mut() = message.into();
    });
}

fn clear_last_error() {
    LAST_ERROR.with(|slot| {
        slot.borrow_mut().clear();
    });
}

unsafe fn write_bytes_out(src: &[u8], out_buf: *mut u8, out_cap: usize, nul: bool) -> i32 {
    let needed = src.len() + if nul { 1 } else { 0 };
    if out_buf.is_null() || needed > out_cap {
        return -4;
    }
    let out = slice::from_raw_parts_mut(out_buf, needed);
    out[..src.len()].copy_from_slice(src);
    if nul {
        out[src.len()] = 0;
    }
    src.len() as i32
}

/// C-ABI: 16B obfuscated_key -> 16B plaintext AES-128 audio key K0 (returns 0 on success).
#[no_mangle]
pub unsafe extern "C" fn playplay_extract_key(
    obf_key: *const u8,
    out_aes_key: *mut u8,
) -> i32 {
    if obf_key.is_null() || out_aes_key.is_null() {
        return -1;
    }
    let mut obf = [0u8; 16];
    obf.copy_from_slice(slice::from_raw_parts(obf_key, 16));
    match extract_audio_key_cached(&obf) {
        Ok(k0) => {
            slice::from_raw_parts_mut(out_aes_key, 16).copy_from_slice(&k0);
            0
        }
        Err(_) => -2,
    }
}

/// C-ABI: Standard AES-128-CTR arbitrary-offset decryption (returns 0 on success).
#[no_mangle]
pub unsafe extern "C" fn playplay_decrypt_range(
    aes_key: *const u8,
    file_offset: u64,
    in_buf: *const u8,
    out_buf: *mut u8,
    len: usize,
) -> i32 {
    if aes_key.is_null() || (len > 0 && (in_buf.is_null() || out_buf.is_null())) {
        return -1;
    }
    if len == 0 {
        return 0;
    }
    let mut key = [0u8; 16];
    key.copy_from_slice(slice::from_raw_parts(aes_key, 16));
    if std::ptr::eq(in_buf, out_buf) {
        let buf = slice::from_raw_parts_mut(out_buf, len);
        decrypt_aes128_ctr_in_place(&key, file_offset, buf);
        return 0;
    }
    let enc = slice::from_raw_parts(in_buf, len);
    let dec = decrypt_aes128_ctr_range(&key, file_offset, enc);
    slice::from_raw_parts_mut(out_buf, len).copy_from_slice(&dec);
    0
}

/// C-ABI: Zero-copy in-place AES-128-CTR arbitrary-offset decryption (returns 0 on success).
#[no_mangle]
pub unsafe extern "C" fn playplay_decrypt_in_place(
    aes_key: *const u8,
    file_offset: u64,
    buf: *mut u8,
    len: usize,
) -> i32 {
    if aes_key.is_null() || (len > 0 && buf.is_null()) {
        return -1;
    }
    if len == 0 {
        return 0;
    }
    let mut key = [0u8; 16];
    key.copy_from_slice(slice::from_raw_parts(aes_key, 16));
    let slice_mut = slice::from_raw_parts_mut(buf, len);
    decrypt_aes128_ctr_in_place(&key, file_offset, slice_mut);
    0
}

/// C-ABI: Generates a fresh ES256 (P-256) PKCS8 PEM private key for RFC 9449 DPoP binding.
/// Returns the number of bytes written (>0), or a negative error code.
#[no_mangle]
pub unsafe extern "C" fn playplay_generate_es256_pem(
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if out_buf.is_null() || out_cap < 64 {
        return -1;
    }
    let key = SigningKey::random(&mut OsRng);
    let pem = match key.to_pkcs8_pem(LineEnding::LF) {
        Ok(p) => p,
        Err(_) => return -2,
    };
    write_bytes_out(pem.as_bytes(), out_buf, out_cap, true)
}

/// C-ABI: Copies the last DPoP signing error for the calling thread (NUL-terminated).
/// Returns byte count written (0 if no error), or a negative error code.
#[no_mangle]
pub unsafe extern "C" fn playplay_last_error(out_buf: *mut u8, out_cap: usize) -> i32 {
    if out_buf.is_null() {
        return -1;
    }
    LAST_ERROR.with(|slot| {
        let msg = slot.borrow();
        if msg.is_empty() {
            if out_cap > 0 {
                *out_buf = 0;
            }
            return 0;
        }
        write_bytes_out(msg.as_bytes(), out_buf, out_cap, true)
    })
}

/// C-ABI: Signs an RFC 9449 DPoP ES256 JWT using a P-256 PEM private key (nonce may be NULL).
/// Only -3 means a malformed stored key. Other signing failures return -5.
#[no_mangle]
pub unsafe extern "C" fn playplay_make_dpop_jwt(
    pem_cstr: *const c_char,
    htm_cstr: *const c_char,
    htu_cstr: *const c_char,
    nonce_cstr: *const c_char,
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if pem_cstr.is_null() || htm_cstr.is_null() || htu_cstr.is_null() || out_buf.is_null() {
        set_last_error("null pointer argument");
        return -1;
    }
    let Ok(pem) = CStr::from_ptr(pem_cstr).to_str() else {
        set_last_error("invalid UTF-8 PEM argument");
        return -2;
    };
    let Ok(htm) = CStr::from_ptr(htm_cstr).to_str() else {
        set_last_error("invalid UTF-8 htm argument");
        return -2;
    };
    let Ok(htu) = CStr::from_ptr(htu_cstr).to_str() else {
        set_last_error("invalid UTF-8 htu argument");
        return -2;
    };
    let nonce = if nonce_cstr.is_null() {
        None
    } else {
        match CStr::from_ptr(nonce_cstr).to_str() {
            Ok(s) if !s.is_empty() => Some(s),
            _ => None,
        }
    };
    let jwt = match make_dpop_jwt(pem, htm, htu, nonce) {
        Ok(j) => j,
        Err(e) => {
            let msg = e.to_string();
            logger::write_log("LOG", &format!("[playplay-dpop] {msg}"));
            set_last_error(msg);
            return match e {
                crate::PlayPlayError::InvalidDpopKey(_) => -3,
                _ => -5,
            };
        }
    };
    let n = write_bytes_out(jwt.as_bytes(), out_buf, out_cap, true);
    if n < 0 {
        set_last_error("DPoP output buffer too small");
    } else {
        clear_last_error();
    }
    n
}

/// C-ABI: Encodes an `extended-metadata` protobuf request for `track_id`.
#[no_mangle]
pub unsafe extern "C" fn playplay_build_extended_metadata_req(
    track_id_cstr: *const c_char,
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if track_id_cstr.is_null() {
        return -1;
    }
    let Ok(track_id) = CStr::from_ptr(track_id_cstr).to_str() else { return -2 };
    let req = proto::encode_extended_metadata_request(track_id);
    write_bytes_out(&req, out_buf, out_cap, false)
}

/// C-ABI: Extracts the preferred Ogg Vorbis 40-char hex `file_id` from
/// `extended-metadata` protobuf bytes.
#[no_mangle]
pub unsafe extern "C" fn playplay_parse_ogg_file_id(
    pb_buf: *const u8,
    pb_len: usize,
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if pb_buf.is_null() || pb_len == 0 {
        return -1;
    }
    let pb = slice::from_raw_parts(pb_buf, pb_len);
    match proto::extract_ogg_file_id_from_metadata(pb) {
        Ok(fid) => write_bytes_out(fid.as_bytes(), out_buf, out_cap, true),
        Err(_) => -3,
    }
}

/// C-ABI: Encodes a PlayPlay v5 license key request protobuf.
#[no_mangle]
pub unsafe extern "C" fn playplay_build_key_req(
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let req = proto::encode_playplay_request(PLAYPLAY_VERSION, &PLAYPLAY_TOKEN, now);
    write_bytes_out(&req, out_buf, out_cap, false)
}

/// C-ABI: Extracts the 16B `obfuscated_key` from a PlayPlay v5 key response.
#[no_mangle]
pub unsafe extern "C" fn playplay_parse_key_resp(
    pb_buf: *const u8,
    pb_len: usize,
    out_key_16: *mut u8,
) -> i32 {
    if pb_buf.is_null() || pb_len == 0 || out_key_16.is_null() {
        return -1;
    }
    let pb = slice::from_raw_parts(pb_buf, pb_len);
    match proto::parse_playplay_response(pb) {
        Ok(k) => {
            slice::from_raw_parts_mut(out_key_16, 16).copy_from_slice(&k);
            0
        }
        Err(_) => -3,
    }
}

/// C-ABI: Extracts the first CDN URL from a `storage-resolve/v2` protobuf.
#[no_mangle]
pub unsafe extern "C" fn playplay_parse_storage_resolve(
    pb_buf: *const u8,
    pb_len: usize,
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if pb_buf.is_null() || pb_len == 0 {
        return -1;
    }
    let pb = slice::from_raw_parts(pb_buf, pb_len);
    match proto::parse_storage_resolve_url(pb) {
        Ok(url) => write_bytes_out(url.as_bytes(), out_buf, out_cap, true),
        Err(_) => -3,
    }
}

/// C-ABI: Encodes a Desktop `client-token` protobuf request.
#[no_mangle]
pub unsafe extern "C" fn playplay_build_client_token_req(
    version_cstr: *const c_char,
    client_id_cstr: *const c_char,
    device_id_cstr: *const c_char,
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if version_cstr.is_null() || client_id_cstr.is_null() || device_id_cstr.is_null() {
        return -1;
    }
    let Ok(version) = CStr::from_ptr(version_cstr).to_str() else { return -2 };
    let Ok(client_id) = CStr::from_ptr(client_id_cstr).to_str() else { return -2 };
    let Ok(device_id) = CStr::from_ptr(device_id_cstr).to_str() else { return -2 };
    let req = proto::encode_client_token_request(version, client_id, device_id);
    write_bytes_out(&req, out_buf, out_cap, false)
}

/// C-ABI: Parses Spotify Desktop `dbrts` protobuf into JSON
/// `{"refresh_token":"...","dpop_pem":"..."}`.
#[no_mangle]
pub unsafe extern "C" fn playplay_parse_dbrts(
    raw_buf: *const u8,
    raw_len: usize,
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if raw_buf.is_null() || raw_len == 0 {
        return -1;
    }
    let raw = slice::from_raw_parts(raw_buf, raw_len);
    match proto::parse_dbrts(raw) {
        Ok((refresh, pem)) => {
            let json = serde_json::json!({
                "refresh_token": refresh,
                "dpop_pem": pem,
            })
            .to_string();
            write_bytes_out(json.as_bytes(), out_buf, out_cap, true)
        }
        Err(_) => -3,
    }
}

/// C-ABI: Initializes the pure-Rust categorized file logger in `dir_cstr`.
#[no_mangle]
pub unsafe extern "C" fn flutify_log_init(dir_cstr: *const c_char) -> i32 {
    if dir_cstr.is_null() {
        return -1;
    }
    let Ok(dir) = CStr::from_ptr(dir_cstr).to_str() else { return -2 };
    if logger::init_log_dir(Path::new(dir)) { 0 } else { -3 }
}

/// C-ABI: Migrates the pure-Rust categorized file logger to `dir_cstr`.
#[no_mangle]
pub unsafe extern "C" fn flutify_log_set_dir(dir_cstr: *const c_char) -> i32 {
    if dir_cstr.is_null() {
        return -1;
    }
    let Ok(dir) = CStr::from_ptr(dir_cstr).to_str() else { return -2 };
    if logger::set_log_dir(Path::new(dir)) { 0 } else { -3 }
}

/// C-ABI: Classifies and writes one log line into `flutify.log` and its
/// category log file (`decrypt`/`network`/`render`/`playback`/`other`).
#[no_mangle]
pub unsafe extern "C" fn flutify_log_write(
    level_cstr: *const c_char,
    msg_cstr: *const c_char,
) {
    if level_cstr.is_null() || msg_cstr.is_null() {
        return;
    }
    let Ok(level) = CStr::from_ptr(level_cstr).to_str() else { return };
    let Ok(msg) = CStr::from_ptr(msg_cstr).to_str() else { return };
    logger::write_log(level, msg);
}

/// C-ABI: Flushes all buffered Rust log writers to disk.
#[no_mangle]
pub extern "C" fn flutify_log_flush() {
    logger::flush_logs();
}

/// C-ABI: Returns the [LogCat] numeric ID for `(level, message)`.
#[no_mangle]
pub unsafe extern "C" fn flutify_log_classify(
    level_cstr: *const c_char,
    msg_cstr: *const c_char,
) -> i32 {
    if level_cstr.is_null() || msg_cstr.is_null() {
        return logger::LogCat::Other as i32;
    }
    let Ok(level) = CStr::from_ptr(level_cstr).to_str() else {
        return logger::LogCat::Other as i32;
    };
    let Ok(msg) = CStr::from_ptr(msg_cstr).to_str() else {
        return logger::LogCat::Other as i32;
    };
    logger::classify(level, msg) as i32
}

/// C-ABI: Encodes UTF-8 `text_cstr` into a QR Code matrix (`0`/`1` bytes,
/// row-major). Returns the side length `N` (>0) on success, or negative error.
#[no_mangle]
pub unsafe extern "C" fn flutify_qr_encode(
    text_cstr: *const c_char,
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if text_cstr.is_null() || out_buf.is_null() {
        return -1;
    }
    let Ok(text) = CStr::from_ptr(text_cstr).to_str() else { return -2 };
    match qr::encode_qr(text) {
        Ok((size, modules)) => {
            if modules.len() > out_cap {
                return -4;
            }
            slice::from_raw_parts_mut(out_buf, modules.len()).copy_from_slice(&modules);
            size as i32
        }
        Err(_) => -3,
    }
}

/// C-ABI: Formats lyrics from JSON into LRC / enhanced LRC / TXT in pure Rust.
/// Returns written bytes (>0), or negative error code (`-4` = buffer too small).
#[no_mangle]
pub unsafe extern "C" fn flutify_format_lyrics_json(
    json_cstr: *const c_char,
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if json_cstr.is_null() {
        return -1;
    }
    let Ok(json_str) = CStr::from_ptr(json_cstr).to_str() else { return -2 };
    match lyrics_fmt::format_lyrics_json(json_str) {
        Ok(formatted) => write_bytes_out(formatted.as_bytes(), out_buf, out_cap, true),
        Err(_) => -3,
    }
}

/// C-ABI: Extracts RhythmPalette (3 ARGB colors + strength) from raw RGBA bytes.
#[no_mangle]
pub unsafe extern "C" fn flutify_rhythm_palette_from_rgba(
    rgba_buf: *const u8,
    rgba_len: usize,
    out_argb_3: *mut u32,
    out_strength: *mut f64,
) -> i32 {
    if out_argb_3.is_null() || out_strength.is_null() || (rgba_len > 0 && rgba_buf.is_null()) {
        return -1;
    }
    let rgba = if rgba_len == 0 {
        &[]
    } else {
        slice::from_raw_parts(rgba_buf, rgba_len)
    };
    let res = palette::extract_rhythm_palette(rgba);
    slice::from_raw_parts_mut(out_argb_3, 3).copy_from_slice(&res.argb);
    *out_strength = res.strength;
    0
}

/// C-ABI: Generates a random OAuth PKCE `(verifier, challenge)` JSON payload.
#[no_mangle]
pub unsafe extern "C" fn playplay_generate_pkce_json(
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    let json = generate_pkce_json();
    write_bytes_out(json.as_bytes(), out_buf, out_cap, true)
}

/// C-ABI: Extracts the dominant background ARGB color of an artist photo.
/// Returns `0` on hit (writing `*out_argb`), `1` if empty/transparent, `< 0` on error.
#[no_mangle]
pub unsafe extern "C" fn flutify_artist_photo_color(
    rgba_buf: *const u8,
    rgba_len: usize,
    width: u32,
    height: u32,
    out_argb: *mut u32,
) -> i32 {
    if out_argb.is_null() || (rgba_len > 0 && rgba_buf.is_null()) {
        return -1;
    }
    let rgba = if rgba_len == 0 {
        &[]
    } else {
        slice::from_raw_parts(rgba_buf, rgba_len)
    };
    match palette::extract_artist_photo_color(rgba, width, height) {
        Some(argb) => {
            *out_argb = argb;
            0
        }
        None => 1,
    }
}

/// C-ABI: Parses Spotify Audio Analysis JSON into compact little-endian binary
/// arrays for `TrackRhythm`. Returns written byte count (>0), `0` if no beats,
/// `-4` if `out_cap` is too small, or other negative error code.
#[no_mangle]
pub unsafe extern "C" fn flutify_parse_track_rhythm(
    json_buf: *const u8,
    json_len: usize,
    out_buf: *mut u8,
    out_cap: usize,
) -> i32 {
    if json_buf.is_null() || json_len == 0 {
        return -1;
    }
    let raw = slice::from_raw_parts(json_buf, json_len);
    match rhythm::parse_track_rhythm_binary(raw) {
        Ok(Some(bin)) => write_bytes_out(&bin, out_buf, out_cap, false),
        Ok(None) => 0,
        Err(_) => -3,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::ffi::CString;

    #[test]
    fn dpop_ffi_records_and_clears_last_error() {
        let mut pem_buf = vec![0u8; 1024];
        let mut jwt_buf = vec![0u8; 2048];
        let mut err_buf = vec![0u8; 512];
        let htm = CString::new("POST").unwrap();
        let htu = CString::new("https://accounts.spotify.com/api/token").unwrap();
        let secret_marker = "SECRET_PEM_MATERIAL";
        let bad_pem = CString::new(secret_marker).unwrap();

        unsafe {
            let rc = playplay_make_dpop_jwt(
                bad_pem.as_ptr(),
                htm.as_ptr(),
                htu.as_ptr(),
                std::ptr::null(),
                jwt_buf.as_mut_ptr(),
                jwt_buf.len(),
            );
            assert_eq!(rc, -3);
            let err_len = playplay_last_error(err_buf.as_mut_ptr(), err_buf.len());
            assert!(err_len > 0);
            let err = std::str::from_utf8(&err_buf[..err_len as usize]).unwrap();
            assert!(err.contains("invalid P-256 PEM"), "unexpected error: {err}");
            assert!(!err.contains(secret_marker));

            let pem_len = playplay_generate_es256_pem(pem_buf.as_mut_ptr(), pem_buf.len());
            assert!(pem_len > 0);
            let pem_str = std::str::from_utf8(&pem_buf[..pem_len as usize]).unwrap();
            let padded_pem = CString::new(format!("  {pem_str}  ")).unwrap();
            let short = playplay_make_dpop_jwt(
                padded_pem.as_ptr(),
                htm.as_ptr(),
                htu.as_ptr(),
                std::ptr::null(),
                jwt_buf.as_mut_ptr(),
                1,
            );
            assert_eq!(short, -4);
            let n = playplay_last_error(err_buf.as_mut_ptr(), err_buf.len());
            assert!(n > 0);
            assert_eq!(&err_buf[..n as usize], b"DPoP output buffer too small");
            let jwt_len = playplay_make_dpop_jwt(
                padded_pem.as_ptr(),
                htm.as_ptr(),
                htu.as_ptr(),
                std::ptr::null(),
                jwt_buf.as_mut_ptr(),
                jwt_buf.len(),
            );
            assert!(jwt_len > 0, "expected JWT length > 0, got {jwt_len}");
            assert_eq!(playplay_last_error(err_buf.as_mut_ptr(), err_buf.len()), 0);
        }
    }
}
