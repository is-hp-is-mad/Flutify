//! Session token renewal (web `access_token` / `client-token`), sent through
//! the proxy for this request.
//!
//! Same single-flight and epoch semantics as `backend::rust_ensure_*` (the
//! result is written back to the Rust session only if the session epoch has
//! not changed); the difference is that the proxy is passed in after Dart
//! routes by target address, since the global proxy in the Rust session does
//! not follow Dart's proxy settings.

use crate::api::backend::RustTokenResult;
use crate::http_client;
use crate::spotify_session;

/// Single-flight fetch of the web `access_token`; when `force_refresh` is
/// true, ignores the cache and mints a new one from the session's `sp_dc`.
pub async fn rust_session_ensure_web_access_token(
    force_refresh: bool,
    proxy: String,
) -> Result<RustTokenResult, String> {
    http_client::runtime()
        .spawn(spotify_session::with_request_proxy(proxy, async move {
            let minted = spotify_session::ensure_web_access_token(force_refresh).await?;
            Ok(RustTokenResult {
                token: minted.token,
                expiry_ms: minted.expiry_ms,
            })
        }))
        .await
        .map_err(|e| format!("join:{e}"))?
}

/// Single-flight fetch of the web player `client-token`; when
/// `force_refresh` is true, ignores the cache and requests a new one.
pub async fn rust_session_ensure_client_token(
    force_refresh: bool,
    proxy: String,
) -> Result<RustTokenResult, String> {
    http_client::runtime()
        .spawn(spotify_session::with_request_proxy(proxy, async move {
            let granted = spotify_session::ensure_client_token(force_refresh).await?;
            Ok(RustTokenResult {
                token: granted.token,
                expiry_ms: granted.expiry_ms,
            })
        }))
        .await
        .map_err(|e| format!("join:{e}"))?
}
