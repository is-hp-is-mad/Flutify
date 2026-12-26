//! C-ABI 导出层：供 Flutify (Dart FFI) / HarmonyOS NEXT / Android / iOS 直接调用
//! 零 DLL、零 Unicorn、100% 纯 Rust。

use std::ffi::CStr;
use std::os::raw::c_char;
use std::slice;

use p256::ecdsa::SigningKey;
use p256::pkcs8::{EncodePrivateKey, LineEnding};
use rand_core::OsRng;

use crate::crypto::{decrypt_aes128_ctr_range, make_dpop_jwt};
use crate::lifted::extract_audio_key_cached;

/// C-ABI: 16B obfuscated_key -> 16B 明文 AES-128 音频密钥 K0（返回 0 成功）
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

/// C-ABI: 标准 AES-128-CTR 任意偏移解密（返回 0 成功）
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
    let enc = slice::from_raw_parts(in_buf, len);
    let dec = decrypt_aes128_ctr_range(&key, file_offset, enc);
    slice::from_raw_parts_mut(out_buf, len).copy_from_slice(&dec);
    0
}

/// C-ABI: 生成新的 ES256 (P-256) PKCS8 PEM 私钥用于 RFC 9449 DPoP 绑定
/// 返回写入字节数（>0），或负值错误码。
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
    let bytes = pem.as_bytes();
    if bytes.len() + 1 > out_cap {
        return -3;
    }
    let out = slice::from_raw_parts_mut(out_buf, bytes.len() + 1);
    out[..bytes.len()].copy_from_slice(bytes);
    out[bytes.len()] = 0;
    bytes.len() as i32
}

/// C-ABI: 使用 P-256 PEM 私钥签发 RFC 9449 DPoP ES256 JWT（nonce 可为 NULL）
/// 返回写入字节数（>0），或负值错误码。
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
        return -1;
    }
    let Ok(pem) = CStr::from_ptr(pem_cstr).to_str() else { return -2 };
    let Ok(htm) = CStr::from_ptr(htm_cstr).to_str() else { return -2 };
    let Ok(htu) = CStr::from_ptr(htu_cstr).to_str() else { return -2 };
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
        Err(_) => return -3,
    };
    let bytes = jwt.as_bytes();
    if bytes.len() + 1 > out_cap {
        return -4;
    }
    let out = slice::from_raw_parts_mut(out_buf, bytes.len() + 1);
    out[..bytes.len()].copy_from_slice(bytes);
    out[bytes.len()] = 0;
    bytes.len() as i32
}
