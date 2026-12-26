//! C-ABI export layer for Flutify (Dart FFI), HarmonyOS NEXT, Android, and iOS.
//! Zero external DLLs, zero Unicorn, 100% pure Rust.

use std::ffi::CStr;
use std::os::raw::c_char;
use std::slice;

use p256::ecdsa::SigningKey;
use p256::pkcs8::{EncodePrivateKey, LineEnding};
use rand_core::OsRng;

use crate::crypto::{decrypt_aes128_ctr_range, make_dpop_jwt};
use crate::lifted::extract_audio_key_cached;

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
    let enc = slice::from_raw_parts(in_buf, len);
    let dec = decrypt_aes128_ctr_range(&key, file_offset, enc);
    slice::from_raw_parts_mut(out_buf, len).copy_from_slice(&dec);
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
    let bytes = pem.as_bytes();
    if bytes.len() + 1 > out_cap {
        return -3;
    }
    let out = slice::from_raw_parts_mut(out_buf, bytes.len() + 1);
    out[..bytes.len()].copy_from_slice(bytes);
    out[bytes.len()] = 0;
    bytes.len() as i32
}

/// C-ABI: Signs an RFC 9449 DPoP ES256 JWT using a P-256 PEM private key (nonce may be NULL).
/// Returns the number of bytes written (>0), or a negative error code.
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
