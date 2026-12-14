use crate::audio_normalization::AudioNormalization;
use crate::file_hash;
use crate::http_client;
use crate::spotify_id::SpotifyId;
use crate::spotify_link;
use crate::web_totp;

/// A parsed Spotify share link / URI target.
pub struct SpotifyLinkTarget {
    pub kind: String,
    pub id: String,
    pub uri: String,
}

/// Parses `spotify:track:xxx` (and `album` / `playlist` / `artist`) or an
/// `open.spotify.com` share link.
#[flutter_rust_bridge::frb(sync)]
pub fn parse_spotify_link(input: String) -> Option<SpotifyLinkTarget> {
    let link = spotify_link::parse_spotify_link(&input)?;
    Some(SpotifyLinkTarget {
        kind: link.kind,
        id: link.id,
        uri: link.uri,
    })
}

/// Parses a 16-byte raw GID from a 22-character base62 ID.
#[flutter_rust_bridge::frb(sync)]
pub fn spotify_id_from_base62(src: String) -> Result<Vec<u8>, String> {
    Ok(SpotifyId::from_base62(&src)?.raw.to_vec())
}

/// Parses a 16-byte raw GID from a 32-character hex GID.
#[flutter_rust_bridge::frb(sync)]
pub fn spotify_id_from_base16(src: String) -> Result<Vec<u8>, String> {
    Ok(SpotifyId::from_base16(&src)?.raw.to_vec())
}

/// Converts a 16-byte raw GID to 22-character base62.
#[flutter_rust_bridge::frb(sync)]
pub fn spotify_id_to_base62(raw: Vec<u8>) -> Result<String, String> {
    Ok(SpotifyId::from_raw(&raw)?.to_base62())
}

/// Converts a 16-byte raw GID to 32-character lowercase hex.
#[flutter_rust_bridge::frb(sync)]
pub fn spotify_id_to_base16(raw: Vec<u8>) -> Result<String, String> {
    Ok(SpotifyId::from_raw(&raw)?.to_base16())
}

/// Audio loudness normalization data.
pub struct NormalizationInfo {
    pub track_gain_db: f64,
    pub track_peak: f64,
    pub volume_factor: f64,
}

/// Parses a 16-byte Spotify audio loudness header; returns None if invalid.
#[flutter_rust_bridge::frb(sync)]
pub fn parse_audio_normalization(bytes: Vec<u8>) -> Option<NormalizationInfo> {
    let norm = AudioNormalization::parse(&bytes)?;
    Some(NormalizationInfo {
        track_gain_db: norm.track_gain_db,
        track_peak: norm.track_peak,
        volume_factor: norm.volume_factor(),
    })
}

/// Computes the player volume multiplier from gain and peak ([0.0, 1.0]).
#[flutter_rust_bridge::frb(sync)]
pub fn normalization_volume_factor(track_gain_db: f64, track_peak: f64) -> f64 {
    AudioNormalization::compute_volume_factor(track_gain_db, track_peak)
}

/// Generates the 6-digit web player TOTP for a given millisecond timestamp
/// using the built-in V61 key.
#[flutter_rust_bridge::frb(sync)]
pub fn generate_web_player_totp_v61(timestamp_ms: i64) -> String {
    web_totp::web_player_totp_v61(timestamp_ms)
}

/// SHA-256 of a file (lowercase hex). Slow for large files, so it runs on a
/// background thread (not sync) and does not block Dart.
pub fn sha256_file(path: String) -> Result<String, String> {
    file_hash::sha256_file(&path)
}

/// HTTP header (name / value).
pub struct HttpHeaderEntry {
    pub name: String,
    pub value: String,
}

/// HTTP response (full body).
pub struct HttpResponseData {
    pub status: u16,
    pub headers: Vec<HttpHeaderEntry>,
    pub body: Vec<u8>,
    /// The protocol actually negotiated (`HTTP/2.0` / `HTTP/1.1`).
    pub version: String,
}

/// Sends a request through the Rust HTTP/2 client. An empty [proxy] means
/// direct, otherwise it is the proxy address chosen on the Dart side
/// (`http://[user:pass@]host:port` / `socks5h://…`); the gateway is handled
/// on the Dart side and does not go through here.
/// Errors start with `connect:` (not sent; safe to retry over another
/// channel) / `timeout:` / `request:`.
pub async fn http_send(
    proxy: String,
    method: String,
    url: String,
    headers: Vec<HttpHeaderEntry>,
    body: Vec<u8>,
    timeout_ms: u64,
) -> Result<HttpResponseData, String> {
    let response = http_client::send(
        proxy,
        method,
        url,
        headers
            .into_iter()
            .map(|h| http_client::HttpHeader { name: h.name, value: h.value })
            .collect(),
        body,
        timeout_ms,
    )
    .await?;
    Ok(HttpResponseData {
        status: response.status,
        headers: response
            .headers
            .into_iter()
            .map(|h| HttpHeaderEntry { name: h.name, value: h.value })
            .collect(),
        body: response.body,
        version: response.version,
    })
}
