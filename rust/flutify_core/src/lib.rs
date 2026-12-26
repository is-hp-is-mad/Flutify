mod frb_generated; /* AUTO INJECTED BY flutter_rust_bridge. This line may not be accurate, and you can change it according to your needs. */
// Flutify's Rust core.
//
// Contains backend modules for lyrics parsing, script detection, OpenCC
// Simplified / Traditional phrase-level conversion, bilingual lyrics
// splitting, artist / title matching, Spotify ID and share link parsing,
// audio loudness normalization, Shannon and AP packet encoding / decoding,
// the AP handshake (DH / key derivation / RSA signature verification),
// Hashcash, web TOTP, SHA-256 of large files, and more.

pub mod ap_client;
pub mod ap_crypto;
pub mod api;
pub mod artist_match;
pub mod backup_backend;
pub mod audio_normalization;
pub mod catalog_backend;
pub mod connect_backend;
pub mod downloads;
pub mod drm_backend;
pub mod file_hash;
pub mod hashcash;
pub mod http_client;
pub mod lrc;
pub mod lyric_script;
pub mod lyrics_backend;
pub mod lyrics_title;
pub mod net_config;
pub mod proto_lite;
pub mod qrc;
pub mod rich_lyrics;
pub mod shannon;
pub mod spotify_backend;
pub mod spotify_id;
pub mod spotify_link;
pub mod spotify_session;
#[cfg(test)]
mod test_vectors;
pub mod translation_markers;
pub mod translation_merge;
pub mod ttml;
pub mod watchfeed_backend;
pub mod web_totp;
pub mod ws;
pub mod yrc;
pub mod zh_script;

// Re-export pure-Rust PlayPlay v5 C-ABI symbols (playplay_extract_key,
// playplay_decrypt_range, playplay_generate_es256_pem, playplay_make_dpop_jwt)
// directly from rust_lib_flutify for zero-codegen dart:ffi invocation.
pub use playplay_core::ffi::*;
