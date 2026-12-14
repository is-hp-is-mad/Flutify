//! Cryptographic primitives for the Access Point handshake (after
//! librespot's `handshake.rs` / `diffie_hellman.rs`):
//! - DH (768-bit Oakley Group 1, generator 2);
//! - Handshake key derivation (HMAC-SHA1 chain);
//! - Server DH public key signature verification (RSA PKCS#1 v1.5 + SHA-1).
//!
//! Behavior matches `lib/services/protocol/ap_crypto.dart` byte for byte (see
//! tests/fixtures/ap_vectors.txt).

use num_bigint::BigUint;

use crate::web_totp::{hmac_sha1, sha1};

/// RFC 2409 Oakley Group 1 (768 bits / 96 bytes).
const DH_PRIME_HEX: &str = concat!(
    "ffffffffffffffffc90fdaa22168c234c4c6628b80dc1cd129024e088a67cc74",
    "020bbea63b139b22514a08798e3404ddef9519b3cd3a431b302b0a6df25f1437",
    "4fe1356d6d51c245e485b576625e7ec6f44c42e9a63a3620ffffffffffffffff",
);

/// Fixed length of the DH public key (bytes), sent big-endian and padded.
pub const DH_KEY_LENGTH: usize = 96;

fn dh_prime() -> BigUint {
    BigUint::parse_bytes(DH_PRIME_HEX.as_bytes(), 16).expect("valid prime")
}

/// Pads big-endian to [length] bytes; errors if too long.
fn to_be_padded(value: &BigUint, length: usize) -> Result<Vec<u8>, String> {
    let bytes = value.to_bytes_be();
    if bytes.len() > length {
        return Err("value too large".to_string());
    }
    let mut out = vec![0u8; length - bytes.len()];
    out.extend_from_slice(&bytes);
    Ok(out)
}

/// Minimal big-endian bytes (no leading zeros; 0 is a single 0 byte), same as
/// librespot's `to_bytes_be`.
fn to_be_minimal(value: &BigUint) -> Vec<u8> {
    value.to_bytes_be()
}

/// Private key (95 bytes little-endian) → 96-byte big-endian public key
/// `2^priv mod p`.
pub fn dh_public_key(private_le: &[u8]) -> Result<Vec<u8>, String> {
    let private = BigUint::from_bytes_le(private_le);
    let public = BigUint::from(2u32).modpow(&private, &dh_prime());
    to_be_padded(&public, DH_KEY_LENGTH)
}

/// Shared secret `remote^priv mod p` (minimal big-endian bytes).
pub fn dh_shared_secret(private_le: &[u8], remote_be: &[u8]) -> Vec<u8> {
    let private = BigUint::from_bytes_le(private_le);
    let remote = BigUint::from_bytes_be(remote_be);
    to_be_minimal(&remote.modpow(&private, &dh_prime()))
}

pub struct ApKeys {
    pub challenge: Vec<u8>,
    pub send_key: Vec<u8>,
    pub recv_key: Vec<u8>,
}

/// Derives challenge / send_key / recv_key from the bytes of both sides'
/// handshake packets (including frame headers):
/// `data = HMAC(shared, packets || i) for i in 1..=5`,
/// `challenge = HMAC(data[0..20], packets)`, `send = data[20..52]`,
/// `recv = data[52..84]`.
pub fn compute_keys(shared_secret: &[u8], handshake_packets: &[u8]) -> ApKeys {
    let mut data = Vec::with_capacity(100);
    let mut message = Vec::with_capacity(handshake_packets.len() + 1);
    message.extend_from_slice(handshake_packets);
    message.push(0);
    for i in 1..=5u8 {
        *message.last_mut().unwrap() = i;
        data.extend_from_slice(&hmac_sha1(shared_secret, &message));
    }
    ApKeys {
        challenge: hmac_sha1(&data[0..20], handshake_packets).to_vec(),
        send_key: data[20..52].to_vec(),
        recv_key: data[52..84].to_vec(),
    }
}

const SHA1_DIGEST_INFO: [u8; 15] = [
    0x30, 0x21, 0x30, 0x09, 0x06, 0x05, 0x2b, 0x0e, 0x03, 0x02, 0x1a, 0x05, 0x00, 0x04, 0x14,
];

/// RSA PKCS#1 v1.5 + SHA-1 signature verification (e = 65537): `sig^e mod n`
/// should be `00 01 FF..FF 00 || DigestInfo(SHA-1) || H(message)`, with at
/// least 8 FF bytes.
pub fn rsa_verify_pkcs1_sha1(modulus: &[u8], signature: &[u8], message: &[u8]) -> bool {
    let n = BigUint::from_bytes_be(modulus);
    if n == BigUint::from(0u32) {
        return false;
    }
    let s = BigUint::from_bytes_be(signature);
    let m = s.modpow(&BigUint::from(65537u32), &n);
    let em = match to_be_padded(&m, modulus.len()) {
        Ok(em) => em,
        Err(_) => return false,
    };

    let hash = sha1(message);
    let expected_len = SHA1_DIGEST_INFO.len() + hash.len();
    if em.len() < expected_len + 11 {
        return false;
    }
    let sep = em.len() - expected_len - 1;
    if em[0] != 0x00 || em[1] != 0x01 {
        return false;
    }
    if em[2..sep].iter().any(|&b| b != 0xff) || em[sep] != 0x00 {
        return false;
    }
    em[sep + 1..sep + 1 + SHA1_DIGEST_INFO.len()] == SHA1_DIGEST_INFO
        && em[sep + 1 + SHA1_DIGEST_INFO.len()..] == hash
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::test_vectors::{hex, vector};

    #[test]
    fn dh_matches_dart() {
        assert_eq!(dh_public_key(&hex(&vector("privA"))).unwrap(), hex(&vector("pubA")));
        assert_eq!(dh_public_key(&hex(&vector("privB"))).unwrap(), hex(&vector("pubB")));
        let shared = dh_shared_secret(&hex(&vector("privA")), &hex(&vector("pubB")));
        assert_eq!(shared, hex(&vector("shared")));
        // Symmetric: side B computes the same shared secret
        assert_eq!(dh_shared_secret(&hex(&vector("privB")), &hex(&vector("pubA"))), shared);
    }

    #[test]
    fn handshake_keys_match_dart() {
        let keys = compute_keys(&hex(&vector("shared")), &hex(&vector("packets")));
        assert_eq!(keys.challenge, hex(&vector("challenge")));
        assert_eq!(keys.send_key, hex(&vector("sendKey")));
        assert_eq!(keys.recv_key, hex(&vector("recvKey")));
    }

    /// Golden vectors (computed independently with Python hmac, migrated from
    /// the original Dart ap_crypto_test).
    #[test]
    fn handshake_keys_golden_vector() {
        let shared = hex(&"c3a5".repeat(24));
        let packets = hex(&format!("0004{}", "11".repeat(38)));
        let keys = compute_keys(&shared, &packets);
        let hex_of = |b: &[u8]| b.iter().map(|x| format!("{x:02x}")).collect::<String>();
        assert_eq!(hex_of(&keys.challenge), "0fee68ecd08aa430a621123f6f0aa18a8afdf7aa");
        assert_eq!(hex_of(&keys.send_key), "d8947260e647236b706bd310e01b69c72f91efcbf44056ff5ca445e0836fad99");
        assert_eq!(hex_of(&keys.recv_key), "8503147c08360c29aec41443f6e0edfbb34853e3cacc6ae5935aad0a946953d3");
    }

    #[test]
    fn rsa_accepts_valid_and_rejects_tampered() {
        let n = hex(&vector("rsaN"));
        let sig = hex(&vector("rsaSig"));
        let mut msg = hex(&vector("rsaMsg"));
        assert!(rsa_verify_pkcs1_sha1(&n, &sig, &msg));
        msg[0] ^= 1;
        assert!(!rsa_verify_pkcs1_sha1(&n, &sig, &msg));
        assert!(!rsa_verify_pkcs1_sha1(&n, &sig[1..], &hex(&vector("rsaMsg"))));
    }

    #[test]
    fn rsa_rejects_forged_and_degenerate() {
        let modulus: Vec<u8> = (0..=255u8).collect();
        let signature: Vec<u8> = (0..=255u8).rev().collect();
        assert!(!rsa_verify_pkcs1_sha1(&modulus, &signature, &[1, 2, 3]));
        assert!(!rsa_verify_pkcs1_sha1(&[0; 256], &signature, &[1, 2, 3]));
    }
}
