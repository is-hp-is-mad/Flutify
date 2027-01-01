pub mod crypto;
pub mod ffi;
pub mod lifted;
pub mod logger;
pub mod lyrics_fmt;
pub mod palette;
pub mod proto;
pub mod qr;
pub mod rhythm;

#[cfg(feature = "http-client")]
pub mod client;

pub const SPOTIFY_CLIENT_ID: &str = "65b708073fc0480ea92a077233ca87bd";
pub const PLAYPLAY_VERSION: u64 = 5;
pub const PLAYPLAY_TOKEN: [u8; 16] = [
    0x02, 0x5E, 0xE5, 0x0F, 0x4D, 0x14, 0x89, 0xD0,
    0x24, 0x01, 0x28, 0x6D, 0xF8, 0x3F, 0x03, 0x32,
];
pub const SPOTIFY_AUDIO_IV: [u8; 16] = [
    0x72, 0xE0, 0x67, 0xFB, 0xDD, 0xCB, 0xCF, 0x77,
    0xEB, 0xE8, 0xBC, 0x64, 0x3F, 0x63, 0x0D, 0x93,
];
pub const SPOTIFY_OGG_HEADER_SIZE: usize = 0xA7;

#[derive(Debug, thiserror::Error)]
pub enum PlayPlayError {
    #[error("invalid hex or length: {0}")]
    InvalidInput(String),
    #[error("lifted VM error: {0}")]
    Vm(String),
    #[error("crypto error: {0}")]
    Crypto(String),
    #[error("invalid P-256 PEM: {0}")]
    InvalidDpopKey(p256::pkcs8::Error),
    #[error("protocol error: {0}")]
    Protocol(String),
    #[cfg(feature = "http-client")]
    #[error("http error: {0}")]
    Http(#[from] reqwest::Error),
}

pub type Result<T> = std::result::Result<T, PlayPlayError>;
