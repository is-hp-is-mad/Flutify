use aes::cipher::{KeyIvInit, StreamCipher, StreamCipherSeek};
use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use p256::ecdsa::{signature::Signer, Signature, SigningKey};
use p256::elliptic_curve::rand_core::{OsRng, RngCore};
use p256::pkcs8::DecodePrivateKey;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::time::{SystemTime, UNIX_EPOCH};

use crate::{PlayPlayError, Result, SPOTIFY_AUDIO_IV, SPOTIFY_CLIENT_ID};

type Aes128Ctr = ctr::Ctr128BE<aes::Aes128>;

/// Pure-Rust hardware-accelerated AES-128-CTR arbitrary-offset streaming decryption.
pub fn decrypt_aes128_ctr_range(audio_key: &[u8; 16], file_offset: u64, encrypted: &[u8]) -> Vec<u8> {
    if encrypted.is_empty() {
        return Vec::new();
    }
    let mut out = encrypted.to_vec();
    decrypt_aes128_ctr_in_place(audio_key, file_offset, &mut out);
    out
}

/// Zero-copy in-place AES-128-CTR decryption at an arbitrary byte offset.
pub fn decrypt_aes128_ctr_in_place(audio_key: &[u8; 16], file_offset: u64, buf: &mut [u8]) {
    if buf.is_empty() {
        return;
    }
    let mut cipher = Aes128Ctr::new(audio_key.into(), (&SPOTIFY_AUDIO_IV).into());
    cipher.seek(file_offset);
    cipher.apply_keystream(buf);
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PortableCredentials {
    #[serde(default = "default_client_id")]
    pub client_id: String,
    pub refresh_token: String,
    pub dpop_private_key_pem: String,
}

fn default_client_id() -> String {
    SPOTIFY_CLIENT_ID.to_string()
}

/// Signs an RFC 9449 DPoP ES256 (P-256) JWT.
pub fn make_dpop_jwt(pem: &str, htm: &str, htu: &str, nonce: Option<&str>) -> Result<String> {
    let signing_key = SigningKey::from_pkcs8_pem(pem.trim())
        .map_err(PlayPlayError::InvalidDpopKey)?;
    let verifying_key = signing_key.verifying_key();
    let point = verifying_key.to_encoded_point(false);
    let x = point.x().ok_or_else(|| PlayPlayError::Crypto("missing EC x".into()))?;
    let y = point.y().ok_or_else(|| PlayPlayError::Crypto("missing EC y".into()))?;

    let jwk = serde_json::json!({
        "crv": "P-256",
        "kty": "EC",
        "x": URL_SAFE_NO_PAD.encode(x),
        "y": URL_SAFE_NO_PAD.encode(y),
    });
    let hdr = serde_json::json!({
        "alg": "ES256",
        "typ": "dpop+jwt",
        "jwk": jwk,
    });
    let now = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_secs();
    let mut jti_bytes = [0u8; 16];
    OsRng.fill_bytes(&mut jti_bytes);
    let jti = hex::encode(jti_bytes);
    let mut pay = serde_json::json!({
        "htm": htm,
        "htu": htu,
        "iat": now,
        "jti": jti,
    });
    if let Some(n) = nonce {
        pay["nonce"] = serde_json::Value::String(n.to_string());
    }

    let hdr_b64 = URL_SAFE_NO_PAD.encode(hdr.to_string().as_bytes());
    let pay_b64 = URL_SAFE_NO_PAD.encode(pay.to_string().as_bytes());
    let signing_input = format!("{hdr_b64}.{pay_b64}");

    let sig: Signature = signing_key.sign(signing_input.as_bytes());
    let sig_b64 = URL_SAFE_NO_PAD.encode(sig.to_bytes());
    Ok(format!("{signing_input}.{sig_b64}"))
}

/// Generates a cryptographically random PKCE pair (`code_verifier`,
/// `code_challenge` via SHA-256 S256) serialized as JSON.
pub fn generate_pkce_json() -> String {
    let mut verifier_bytes = [0u8; 48];
    OsRng.fill_bytes(&mut verifier_bytes);
    let verifier = URL_SAFE_NO_PAD.encode(verifier_bytes);
    let digest = Sha256::digest(verifier.as_bytes());
    let challenge = URL_SAFE_NO_PAD.encode(digest);
    serde_json::json!({
        "verifier": verifier,
        "challenge": challenge,
    })
    .to_string()
}

#[cfg(test)]
mod tests {
    use super::*;
    use p256::pkcs8::{EncodePrivateKey, LineEnding};

    #[test]
    fn make_dpop_jwt_trims_pem_and_reports_parse_error_without_secret() {
        let key = SigningKey::random(&mut OsRng);
        let pem = key.to_pkcs8_pem(LineEnding::LF).expect("pkcs8 pem");
        assert!(make_dpop_jwt(&pem, "POST", "https://accounts.spotify.com/api/token", None).is_ok());
        assert!(make_dpop_jwt(
            &format!("  {}\n  ", &*pem),
            "POST",
            "https://accounts.spotify.com/api/token",
            None
        )
        .is_ok());
        assert!(make_dpop_jwt(
            &pem.replace('\n', "\r\n"),
            "POST",
            "https://accounts.spotify.com/api/token",
            None
        )
        .is_ok());

        let bad_marker = "TOP_SECRET_MARKER_VALUE";
        let err = make_dpop_jwt(bad_marker, "POST", "https://accounts.spotify.com/api/token", None)
            .expect_err("bad pem must fail")
            .to_string();
        assert!(err.contains("invalid P-256 PEM"), "unexpected error: {err}");
        assert!(!err.contains(bad_marker), "error must not echo PEM input");
    }
}
