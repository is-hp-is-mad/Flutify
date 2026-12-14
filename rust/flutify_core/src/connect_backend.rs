//! Spotify Connect state API (connect-state/v1 HTTP) and Dealer control-plane
//! message helpers.

use crate::http_client::RoutedSend;
use crate::spotify_session;

/// Sends a `connect-state/v1` request through the Rust session channel
/// (Bearer, client-token, 401 refresh and proxy are handled automatically).
pub async fn connect_state_request(
    spclient_host: &str,
    method: &str,
    path: &str,
    connection_id: &str,
    body_json: Option<String>,
) -> Result<(u16, Vec<u8>), String> {
    let m = reqwest::Method::from_bytes(method.as_bytes())
        .map_err(|e| format!("invalid method:{e}"))?;
    let host = spclient_host.trim().trim_end_matches('/');
    let url = format!("https://{host}{path}");
    let headers = [
        ("Content-Type", "application/json"),
        ("X-Spotify-Connection-Id", connection_id),
    ];
    let body = body_json.map(|s| s.into_bytes());
    spotify_session::authorized_request(m, &url, &headers, body).await
}

/// Sends a `track-playback/v1/devices` request through the Rust HTTP/2
/// client (keeping the credentials and version headers the caller bound to
/// the `deviceId`).
#[allow(clippy::too_many_arguments)]
pub async fn track_playback_request(
    spclient_host: &str,
    method: &str,
    path: &str,
    bearer_token: &str,
    client_token: &str,
    app_version: &str,
    proxy: &str,
    body_json: Option<String>,
) -> Result<(u16, Vec<u8>), String> {
    let m = reqwest::Method::from_bytes(method.as_bytes())
        .map_err(|e| format!("invalid method:{e}"))?;
    let host = spclient_host.trim().trim_end_matches('/');
    let url = format!("https://{host}{path}");
    let client = spotify_session::client_for_proxy(proxy)?;
    let mut req = client
        .request(m, &url)
        .header("Authorization", format!("Bearer {bearer_token}"))
        .header("client-token", client_token)
        .header("User-Agent", spotify_session::connect_receiver_user_agent())
        .header("Origin", "https://open.spotify.com")
        .header("Referer", "https://open.spotify.com/")
        .header("app-platform", "WebPlayer")
        .header("spotify-app-version", app_version)
        .header("Content-Type", "application/json");
    if let Some(body) = body_json {
        req = req.body(body);
    }
    let res = tokio::time::timeout(std::time::Duration::from_secs(10), req.send_routed())
        .await
        .map_err(|_| "track-playback timeout".to_string())?
        .map_err(|e| format!("track-playback:{e}"))?;
    let status = res.status().as_u16();
    let bytes = res
        .bytes()
        .await
        .map_err(|e| format!("track-playback body:{e}"))?
        .to_vec();
    Ok((status, bytes))
}
