//! Spotify session and token lifecycle management (the unified Rust network
//! core).
//!
//! Centrally holds `sp_dc`, the Web `access_token`, `client-token` and the
//! current proxy address:
//! - A single-flight mutex (`tokio::sync::Mutex`) stops concurrent requests
//!   from minting duplicate tokens;
//! - `authorized_get` / `authorized_post` / `pathfinder_query` attach auth
//!   headers and the proxy automatically,
//!   renew once via single flight and retry on 401, and back off and retry on
//!   429/503.

use std::sync::{Arc, OnceLock, RwLock};
use std::time::{Duration, SystemTime, UNIX_EPOCH};

use serde::Deserialize;
use serde_json::{json, Value};
use tokio::sync::Mutex;

use crate::http_client::RoutedSend;
use crate::http_client;
use crate::web_totp;

const TOKEN_ENDPOINT: &str = "https://open.spotify.com/api/token";
const SERVER_TIME_ENDPOINT: &str = "https://open.spotify.com/api/server-time";
const CLIENT_TOKEN_ENDPOINT: &str = "https://clienttoken.spotify.com/v1/clienttoken";
const PATHFINDER_ENDPOINT: &str = "https://api-partner.spotify.com/pathfinder/v2/query";

const WINDOWS_WEB_USER_AGENT: &str =
    "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Safari/537.36";
const MACOS_WEB_USER_AGENT: &str =
    "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Safari/537.36";
const LINUX_WEB_USER_AGENT: &str =
    "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/154.0.0.0 Safari/537.36";
const ANDROID_WEB_USER_AGENT: &str =
    "Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36";

/// Returns the web browser UA for the current compile target (aligned with
/// Dart `SpotifyAuthConstants.webUserAgent`).
///
/// On HarmonyOS (`target_env = "ohos"`), Rust also sets `target_os = "linux"`,
/// so the `ohos` branch must come before `linux`. It uses the mobile Chrome UA
/// because Spotify's web endpoints do not recognize OpenHarmony tokens.
pub fn web_user_agent() -> &'static str {
    if cfg!(target_os = "android") || cfg!(target_env = "ohos") {
        ANDROID_WEB_USER_AGENT
    } else if cfg!(target_os = "macos") {
        MACOS_WEB_USER_AGENT
    } else if cfg!(target_os = "linux") {
        LINUX_WEB_USER_AGENT
    } else {
        WINDOWS_WEB_USER_AGENT
    }
}

/// UA for the Connect playback side (track-playback): Android and HarmonyOS
/// register as the desktop web player (the mobile web player
/// does not show up in other devices' device lists); aligned with Dart
/// `SpotifyAuthConstants.connectReceiverOs`.
pub fn connect_receiver_user_agent() -> &'static str {
    if cfg!(target_os = "android") || cfg!(target_env = "ohos") {
        WINDOWS_WEB_USER_AGENT
    } else {
        web_user_agent()
    }
}

/// Minimal non-Chrome UA (for the `initialState` embedded in
/// `open.spotify.com` podcast SSR pages), with the OS matched to the current
/// platform.
pub fn podcast_user_agent() -> &'static str {
    if cfg!(target_os = "android") || cfg!(target_env = "ohos") {
        "Mozilla/5.0 (Linux; Android 14; Mobile)"
    } else if cfg!(target_os = "macos") {
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7)"
    } else if cfg!(target_os = "linux") {
        "Mozilla/5.0 (X11; Linux x86_64)"
    } else {
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64)"
    }
}

/// Platform field of `clienttoken`'s `js_sdk_data`, kept consistent with the
/// current OS and UA.
fn js_sdk_platform() -> (&'static str, &'static str, &'static str) {
    if cfg!(target_os = "android") || cfg!(target_env = "ohos") {
        ("android", "14", "smartphone")
    } else if cfg!(target_os = "macos") {
        ("osx", "10.15.7", "computer")
    } else if cfg!(target_os = "linux") {
        ("linux", "x86_64", "computer")
    } else {
        ("windows", "NT 10.0", "computer")
    }
}
const WEB_CLIENT_ID: &str = "d8a5ed958d274c2e8ee717e6a4b0971d";
/// Kept in sync with Dart `SpotifyAuthConstants.webClientVersion`: the
/// client-token and the API request headers must share one identity.
const WEB_CLIENT_VERSION: &str = "1.3.8.509.g26b6eac7300d";
const TOTP_VERSION: u32 = 61;
const OBFUSCATED_SECRET_V61: &str = r#",7/*F("rLJ2oxaKL^f+E1xvP@N"#;

/// Treat tokens as expired 60 seconds early to avoid sending requests that
/// 401 right at the boundary.
const EXPIRY_LEEWAY_MS: i64 = 60_000;

#[derive(Clone, Debug, Default)]
pub struct SessionState {
    pub sp_dc: String,
    pub access_token: String,
    pub access_token_expiry_ms: i64,
    pub client_token: String,
    pub client_token_expiry_ms: i64,
    pub device_id: String,
    pub proxy: String,
    pub epoch: u64,
}

#[derive(Clone, Debug)]
pub struct MintedToken {
    pub token: String,
    pub expiry_ms: i64,
}

#[derive(Clone, Debug)]
pub struct GrantedClientToken {
    pub token: String,
    pub expiry_ms: i64,
}

struct SessionRuntime {
    state: RwLock<SessionState>,
    access_refresh_lock: Mutex<()>,
    client_refresh_lock: Mutex<()>,
}

fn runtime_state() -> &'static SessionRuntime {
    static INSTANCE: OnceLock<SessionRuntime> = OnceLock::new();
    INSTANCE.get_or_init(|| SessionRuntime {
        state: RwLock::new(SessionState::default()),
        access_refresh_lock: Mutex::new(()),
        client_refresh_lock: Mutex::new(()),
    })
}

pub fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as i64
}

/// Device clock offsets below this are ignored: the TOTP window is 30 s and
/// token expiry has its own leeway, so only a clearly wrong clock matters.
const CLOCK_SKEW_THRESHOLD_MS: i64 = 120_000;

/// Rough offset of Spotify's clock from the device clock (server minus
/// local, in ms), or 0 when the difference is small. Network delay is not
/// compensated: an approximate value is enough here.
fn clock_offset_ms(server_ms: i64, local_ms: i64) -> i64 {
    let offset = server_ms - local_ms;
    if offset.abs() > CLOCK_SKEW_THRESHOLD_MS { offset } else { 0 }
}

/// Parses an HTTP `Date` header (`Wed, 16 Dec 2026 23:21:17 GMT`) into Unix
/// milliseconds.
fn parse_http_date_ms(value: &str) -> Option<i64> {
    let mut parts = value.split_whitespace().skip(1);
    let day: i64 = parts.next()?.parse().ok()?;
    let month = match parts.next()? {
        "Jan" => 1, "Feb" => 2, "Mar" => 3, "Apr" => 4, "May" => 5, "Jun" => 6,
        "Jul" => 7, "Aug" => 8, "Sep" => 9, "Oct" => 10, "Nov" => 11, "Dec" => 12,
        _ => return None,
    };
    let year: i64 = parts.next()?.parse().ok()?;
    let mut hms = parts.next()?.split(':').map(|p| p.parse::<i64>().ok());
    let (h, m, sec) = (hms.next()??, hms.next()??, hms.next()??);
    // Days since 1970-01-01 (Howard Hinnant's days_from_civil).
    let y = if month <= 2 { year - 1 } else { year };
    let era = y.div_euclid(400);
    let yoe = y - era * 400;
    let mp = (month + 9) % 12;
    let doy = (153 * mp + 2) / 5 + day - 1;
    let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy;
    let days = era * 146_097 + doe - 719_468;
    Some(((days * 24 + h) * 60 + m) * 60_000 + sec * 1000)
}

fn is_fresh(expiry_ms: i64) -> bool {
    expiry_ms > now_ms() + EXPIRY_LEEWAY_MS
}

/// Updates or initializes the Rust session state (synced after Dart sign-in,
/// startup restore, or refresh).
///
/// The only source of the proxy is `net_config` (pushed by Dart via
/// `rust_net_configure`): when [next]'s `proxy` is empty
/// the current proxy is kept, so the pushed configuration is not wiped out.
pub fn configure_session(mut next: SessionState) {
    let mut guard = runtime_state()
        .state
        .write()
        .unwrap_or_else(|e| e.into_inner());
    if next.proxy.is_empty() {
        next.proxy = guard.proxy.clone();
    }
    *guard = next;
}

/// Updates only the proxy address (called by `net_config::set`).
pub fn set_proxy(proxy: String) {
    let mut guard = runtime_state()
        .state
        .write()
        .unwrap_or_else(|e| e.into_inner());
    guard.proxy = proxy;
}

/// Clears the session credentials (keeps the proxy configuration).
pub fn clear_session() {
    let mut guard = runtime_state()
        .state
        .write()
        .unwrap_or_else(|e| e.into_inner());
    let proxy = guard.proxy.clone();
    let epoch = guard.epoch.wrapping_add(1);
    *guard = SessionState {
        proxy,
        epoch,
        ..SessionState::default()
    };
}

fn accept_language_slot() -> &'static RwLock<String> {
    static SLOT: OnceLock<RwLock<String>> = OnceLock::new();
    SLOT.get_or_init(|| RwLock::new(String::new()))
}

/// Sets the default Accept-Language for authorized requests (pushed by Dart
/// from the UI language, e.g. `zh-CN` / `zh-TW` / `en` / `ja`).
///
/// The server uses it to localize home section titles, radio names,
/// subtitles and other copy; an empty string means the header is omitted.
/// Stored separately from the session credentials: signing out or switching
/// accounts does not affect the UI language.
pub fn set_accept_language(language: String) {
    *accept_language_slot()
        .write()
        .unwrap_or_else(|e| e.into_inner()) = language.trim().to_string();
}

fn accept_language() -> String {
    accept_language_slot()
        .read()
        .unwrap_or_else(|e| e.into_inner())
        .clone()
}

pub fn snapshot() -> SessionState {
    runtime_state()
        .state
        .read()
        .unwrap_or_else(|e| e.into_inner())
        .clone()
}

tokio::task_local! {
    static REQUEST_PROXY: String;
}

pub(crate) async fn with_request_proxy<F, T>(proxy: String, f: F) -> T
where
    F: std::future::Future<Output = T>,
{
    REQUEST_PROXY.scope(proxy, f).await
}

tokio::task_local! {
    /// Task-scoped session override (multi-account backup): authorized requests
    /// in scope use these credentials instead, and renewals are written back
    /// only here, leaving the main session untouched.
    static REQUEST_SESSION: Arc<std::sync::Mutex<SessionState>>;
}

/// Runs [f] under the session credentials in [state] (see
/// [`REQUEST_SESSION`]).
/// An `access_token_expiry_ms` of 0 counts as expired; the token is minted
/// from `sp_dc` before the first request.
pub(crate) async fn with_session<F, T>(state: SessionState, f: F) -> T
where
    F: std::future::Future<Output = T>,
{
    REQUEST_SESSION
        .scope(Arc::new(std::sync::Mutex::new(state)), f)
        .await
}

fn session_override() -> Option<Arc<std::sync::Mutex<SessionState>>> {
    REQUEST_SESSION.try_with(Arc::clone).ok()
}

/// The session currently in effect (the task-scoped override wins).
fn current_session() -> SessionState {
    match session_override() {
        Some(s) => s.lock().unwrap_or_else(|e| e.into_inner()).clone(),
        None => snapshot(),
    }
}

/// `tokio::spawn`, but carries the current task's request-scoped proxy and
/// session override into the new task (task-locals are not inherited
/// automatically).
pub(crate) fn spawn_scoped<F, T>(f: F) -> tokio::task::JoinHandle<T>
where
    F: std::future::Future<Output = T> + Send + 'static,
    T: Send + 'static,
{
    let proxy = REQUEST_PROXY.try_with(Clone::clone).ok();
    let session = session_override();
    tokio::spawn(async move {
        match (proxy, session) {
            (Some(p), Some(s)) => REQUEST_PROXY.scope(p, REQUEST_SESSION.scope(s, f)).await,
            (Some(p), None) => REQUEST_PROXY.scope(p, f).await,
            (None, Some(s)) => REQUEST_SESSION.scope(s, f).await,
            (None, None) => f.await,
        }
    })
}

pub(crate) fn effective_proxy() -> String {
    REQUEST_PROXY
        .try_with(|p| p.clone())
        .unwrap_or_else(|_| snapshot().proxy)
}

pub(crate) fn client_for_proxy(proxy: &str) -> Result<reqwest::Client, String> {
    http_client::client_for(proxy)
}

pub(crate) fn client_for_url(_url: &str) -> Result<reqwest::Client, String> {
    let proxy = effective_proxy();
    http_client::client_for(&proxy)
}

/// Mints a Web `access_token` independently from the given `sp_dc` and
/// `proxy` (shared by sign-in and multi-account backup).
pub async fn mint_web_token(sp_dc: &str, proxy: &str) -> Result<MintedToken, String> {
    if sp_dc.is_empty() {
        return Err("auth:missing sp_dc".to_string());
    }
    let client = http_client::client_for(proxy)?;
    let secret = web_totp::deobfuscate_secret(OBFUSCATED_SECRET_V61);
    let local_now = now_ms();
    let mut totp_now = web_totp::totp(&secret, local_now, 30, 6);

    let mut totp_server = "unavailable".to_string();
    // Spotify's clock minus the device clock, when the device clock is far
    // off. Used for the TOTP and to bring the token's expiry (a server
    // timestamp) onto the device clock.
    let mut offset_ms = 0;
    if let Ok(Ok(st_res)) = tokio::time::timeout(
        Duration::from_secs(4),
        client
            .get(SERVER_TIME_ENDPOINT)
            .header("User-Agent", web_user_agent())
            .send_routed(),
    )
    .await
    {
        let date_ms = st_res
            .headers()
            .get("date")
            .and_then(|v| v.to_str().ok())
            .and_then(parse_http_date_ms);
        let body_ms = match st_res.bytes().await {
            Ok(bytes) => serde_json::from_slice::<Value>(&bytes)
                .ok()
                .and_then(|val| val.get("serverTime").and_then(|v| v.as_i64()))
                .map(|st| st * 1000),
            Err(_) => None,
        };
        if let Some(server_ms) = body_ms.or(date_ms) {
            totp_server = web_totp::totp(&secret, server_ms, 30, 6);
            offset_ms = clock_offset_ms(server_ms, local_now);
            if offset_ms != 0 {
                // A wrong device clock makes the local TOTP wrong too.
                totp_now = totp_server.clone();
            }
        }
    }

    let mut last_err = String::new();
    let mut res_opt = None;
    for attempt in 0..2 {
        let client = http_client::client_for(proxy)?;
        match tokio::time::timeout(
            Duration::from_secs(10),
            client
                .get(TOKEN_ENDPOINT)
                .query(&[
                    ("reason", "transport"),
                    ("productType", "web-player"),
                    ("totp", totp_now.as_str()),
                    ("totpVer", &TOTP_VERSION.to_string()),
                    ("totpServer", totp_server.as_str()),
                ])
                .header("Cookie", format!("sp_dc={sp_dc}"))
                .header("User-Agent", web_user_agent())
                .header("Accept", "application/json")
                .send_routed(),
        )
        .await
        {
            Ok(Ok(r)) => {
                res_opt = Some(r);
                break;
            }
            Ok(Err(e)) => {
                last_err = format!("request:/api/token failed: {e}");
                if attempt == 0 {
                    http_client::evict_client(proxy);
                    tokio::time::sleep(Duration::from_millis(400)).await;
                }
            }
            Err(_) => {
                last_err = "timeout:/api/token timed out".to_string();
                if attempt == 0 {
                    http_client::evict_client(proxy);
                    tokio::time::sleep(Duration::from_millis(400)).await;
                }
            }
        }
    }
    let res = res_opt.ok_or(last_err)?;

    let status = res.status().as_u16();
    let body = res
        .bytes()
        .await
        .map_err(|e| format!("request:read /api/token body failed: {e}"))?;
    if status != 200 {
        return Err(format!("http:{status}:/api/token"));
    }

    #[derive(Deserialize)]
    #[serde(rename_all = "camelCase")]
    struct TokenPayload {
        access_token: Option<String>,
        access_token_expiration_timestamp_ms: Option<i64>,
    }

    let parsed: TokenPayload = serde_json::from_slice(&body)
        .map_err(|e| format!("decode:/api/token invalid json: {e}"))?;
    let token = parsed
        .access_token
        .filter(|t| !t.is_empty())
        .ok_or_else(|| "decode:/api/token missing accessToken".to_string())?;
    let expiry_ms = parsed
        .access_token_expiration_timestamp_ms
        .map(|server_expiry| server_expiry - offset_ms)
        .unwrap_or(now_ms() + 3_600_000);
    Ok(MintedToken { token, expiry_ms })
}

/// Gets a valid `access_token` via single flight; returns the cached one if
/// still valid, otherwise takes the lock and refreshes with `sp_dc`.
pub async fn ensure_web_access_token(force_refresh: bool) -> Result<MintedToken, String> {
    if let Some(ov) = session_override() {
        return ensure_override_access_token(&ov, force_refresh).await;
    }
    if !force_refresh {
        let s = snapshot();
        if !s.access_token.is_empty() && is_fresh(s.access_token_expiry_ms) {
            return Ok(MintedToken {
                token: s.access_token,
                expiry_ms: s.access_token_expiry_ms,
            });
        }
    }

    let _lock = runtime_state().access_refresh_lock.lock().await;
    let s = snapshot();
    if !force_refresh && !s.access_token.is_empty() && is_fresh(s.access_token_expiry_ms) {
        return Ok(MintedToken {
            token: s.access_token,
            expiry_ms: s.access_token_expiry_ms,
        });
    }
    let proxy = effective_proxy();
    let minted = mint_web_token(&s.sp_dc, &proxy).await?;
    let mut guard = runtime_state().state.write().unwrap();
    if guard.epoch == s.epoch {
        guard.access_token = minted.token.clone();
        guard.access_token_expiry_ms = minted.expiry_ms;
    }
    Ok(minted)
}

/// Requests a Web `client-token` (matching `open.spotify.com`).
pub async fn request_web_client_token(
    device_id: &str,
    proxy: &str,
) -> Result<GrantedClientToken, String> {
    let client = http_client::client_for(proxy)?;
    let (os, os_version, device_type) = js_sdk_platform();
    let payload = json!({
        "client_data": {
            "client_version": WEB_CLIENT_VERSION,
            "client_id": WEB_CLIENT_ID,
            "js_sdk_data": {
                "device_brand": "unknown",
                "device_model": "unknown",
                "os": os,
                "os_version": os_version,
                "device_id": device_id,
                "device_type": device_type,
            }
        }
    });
    let res = tokio::time::timeout(
        Duration::from_secs(10),
        client
            .post(CLIENT_TOKEN_ENDPOINT)
            .header("Accept", "application/json")
            .header("Content-Type", "application/json")
            .header("User-Agent", web_user_agent())
            .body(payload.to_string())
            .send_routed(),
    )
    .await
    .map_err(|_| "timeout:clienttoken timed out".to_string())?
    .map_err(|e| format!("request:clienttoken failed: {e}"))?;

    let status = res.status().as_u16();
    if status != 200 {
        return Err(format!("http:{status}:clienttoken"));
    }
    let bytes = res
        .bytes()
        .await
        .map_err(|e| format!("request:read clienttoken failed: {e}"))?;
    let val: Value =
        serde_json::from_slice(&bytes).map_err(|e| format!("decode:clienttoken: {e}"))?;
    let granted = val
        .get("granted_token")
        .ok_or_else(|| "decode:clienttoken missing granted_token".to_string())?;
    let token = granted
        .get("token")
        .and_then(|v| v.as_str())
        .filter(|s| !s.is_empty())
        .ok_or_else(|| "decode:clienttoken missing token".to_string())?
        .to_string();
    let refresh_after = granted
        .get("refresh_after_seconds")
        .and_then(|v| v.as_i64())
        .unwrap_or(1_209_600);
    let expires_after = granted
        .get("expires_after_seconds")
        .and_then(|v| v.as_i64())
        .unwrap_or(refresh_after);
    let ttl_sec = refresh_after.min(expires_after).max(60);
    Ok(GrantedClientToken {
        token,
        expiry_ms: now_ms() + ttl_sec * 1000,
    })
}

/// Gets a valid `client-token` via single flight.
pub async fn ensure_client_token(force_refresh: bool) -> Result<GrantedClientToken, String> {
    if let Some(ov) = session_override() {
        return ensure_override_client_token(&ov, force_refresh).await;
    }
    if !force_refresh {
        let s = snapshot();
        if !s.client_token.is_empty() && is_fresh(s.client_token_expiry_ms) {
            return Ok(GrantedClientToken {
                token: s.client_token,
                expiry_ms: s.client_token_expiry_ms,
            });
        }
    }

    let _lock = runtime_state().client_refresh_lock.lock().await;
    let s = snapshot();
    if !force_refresh && !s.client_token.is_empty() && is_fresh(s.client_token_expiry_ms) {
        return Ok(GrantedClientToken {
            token: s.client_token,
            expiry_ms: s.client_token_expiry_ms,
        });
    }
    if s.device_id.is_empty() {
        return Err("auth:missing device_id".to_string());
    }
    let proxy = effective_proxy();
    let granted = request_web_client_token(&s.device_id, &proxy).await?;
    let mut guard = runtime_state().state.write().unwrap();
    if guard.epoch == s.epoch {
        guard.client_token = granted.token.clone();
        guard.client_token_expiry_ms = granted.expiry_ms;
    }
    Ok(granted)
}

/// access_token for a task-scoped session: used as is if not expired,
/// otherwise minted from its own `sp_dc` and written back to the override
/// (backup tasks run serially, so no single flight is needed).
async fn ensure_override_access_token(
    ov: &Arc<std::sync::Mutex<SessionState>>,
    force_refresh: bool,
) -> Result<MintedToken, String> {
    let s = ov.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if !force_refresh && !s.access_token.is_empty() && is_fresh(s.access_token_expiry_ms) {
        return Ok(MintedToken {
            token: s.access_token,
            expiry_ms: s.access_token_expiry_ms,
        });
    }
    let minted = mint_web_token(&s.sp_dc, &effective_proxy()).await?;
    let mut guard = ov.lock().unwrap_or_else(|e| e.into_inner());
    guard.access_token = minted.token.clone();
    guard.access_token_expiry_ms = minted.expiry_ms;
    Ok(minted)
}

/// client-token for a task-scoped session: used if present; if absent and a
/// device_id is given, requested once.
async fn ensure_override_client_token(
    ov: &Arc<std::sync::Mutex<SessionState>>,
    force_refresh: bool,
) -> Result<GrantedClientToken, String> {
    let s = ov.lock().unwrap_or_else(|e| e.into_inner()).clone();
    if !force_refresh && !s.client_token.is_empty() && is_fresh(s.client_token_expiry_ms) {
        return Ok(GrantedClientToken {
            token: s.client_token,
            expiry_ms: s.client_token_expiry_ms,
        });
    }
    if s.device_id.is_empty() {
        return Err("auth:missing device_id".to_string());
    }
    let granted = request_web_client_token(&s.device_id, &effective_proxy()).await?;
    let mut guard = ov.lock().unwrap_or_else(|e| e.into_inner());
    guard.client_token = granted.token.clone();
    guard.client_token_expiry_ms = granted.expiry_ms;
    Ok(granted)
}

/// Headers for authorized requests: sent as the Web Player by default;
/// same-named headers in [extra] (case-insensitive) *override* the defaults.
/// When [accept_language] is non-empty it is the default Accept-Language
/// (see [set_accept_language]).
///
/// We cannot append with `RequestBuilder::header` one by one: a same-named
/// header would appear twice (e.g. `app-platform: WebPlayer` and
/// `app-platform: Android` side by side), the server treats it as WebPlayer,
/// and the Android-identity Watch Feed endpoint then returns empty content.
fn request_headers(
    access_token: &str,
    client_token: Option<&str>,
    accept_language: &str,
    extra: &[(&str, &str)],
) -> Result<reqwest::header::HeaderMap, String> {
    use reqwest::header::{HeaderMap, HeaderName, HeaderValue};
    let mut map = HeaderMap::new();
    let mut set = |name: &str, value: &str| -> Result<(), String> {
        let name = HeaderName::from_bytes(name.as_bytes()).map_err(|e| format!("request:header {name}: {e}"))?;
        let value = HeaderValue::from_str(value).map_err(|e| format!("request:header value: {e}"))?;
        map.insert(name, value);
        Ok(())
    };
    set("authorization", &format!("Bearer {access_token}"))?;
    set("user-agent", web_user_agent())?;
    set("app-platform", "WebPlayer")?;
    set("spotify-app-version", WEB_CLIENT_VERSION)?;
    if let Some(ct) = client_token.filter(|v| !v.is_empty()) {
        set("client-token", ct)?;
    }
    if !accept_language.is_empty() {
        set("accept-language", accept_language)?;
    }
    for (k, v) in extra {
        set(k, v)?;
    }
    Ok(map)
}

/// Sends an authorized HTTP request, handling single-flight renewal on 401
/// and backoff retries on 429/503 automatically.
pub async fn authorized_request(
    method: reqwest::Method,
    url: &str,
    extra_headers: &[(&str, &str)],
    body: Option<Vec<u8>>,
) -> Result<(u16, Vec<u8>), String> {
    let mut refreshed_auth = false;
    let mut backoff_ms = 400u64;

    for attempt in 0..4 {
        let access = ensure_web_access_token(false).await?;
        let client_tok = ensure_client_token(false).await.ok().map(|g| g.token);
        let proxy = effective_proxy();
        let client = http_client::client_for(&proxy)?;

        let headers = request_headers(
            &access.token,
            client_tok.as_deref(),
            &accept_language(),
            extra_headers,
        )?;
        let mut req = client.request(method.clone(), url).headers(headers);
        if let Some(ref bytes) = body {
            req = req.body(bytes.clone());
        }

        let send_res = tokio::time::timeout(Duration::from_secs(20), req.send_routed()).await;
        let res = match send_res {
            Ok(Ok(r)) => r,
            Ok(Err(e)) => {
                let can_retry = attempt < 2
                    && (method == reqwest::Method::GET
                        || method == reqwest::Method::HEAD
                        || url == PATHFINDER_ENDPOINT);
                if can_retry {
                    http_client::evict_client(&proxy);
                    tokio::time::sleep(Duration::from_millis(backoff_ms)).await;
                    backoff_ms = (backoff_ms * 2).min(2000);
                    continue;
                }
                return Err(format!("request:{e}"));
            }
            Err(_) => {
                let can_retry = attempt < 2
                    && (method == reqwest::Method::GET
                        || method == reqwest::Method::HEAD
                        || url == PATHFINDER_ENDPOINT);
                if can_retry {
                    http_client::evict_client(&proxy);
                    tokio::time::sleep(Duration::from_millis(backoff_ms)).await;
                    backoff_ms = (backoff_ms * 2).min(2000);
                    continue;
                }
                return Err(format!("timeout:{url}"));
            }
        };
        let status = res.status().as_u16();
        let retry_after = res
            .headers()
            .get("retry-after")
            .and_then(|v| v.to_str().ok())
            .and_then(|s| s.parse::<u64>().ok());
        let resp_bytes = res
            .bytes()
            .await
            .map_err(|e| format!("request:read body failed: {e}"))?
            .to_vec();

        if status == 401
            && attempt < 3
            && !refreshed_auth
            && !current_session().sp_dc.is_empty()
            && ensure_web_access_token(true).await.is_ok()
        {
            refreshed_auth = true;
            continue;
        }
        if (status == 429 || status == 503) && attempt < 3 {
            let wait_ms = retry_after
                .map(|sec| sec.clamp(1, 10) * 1000)
                .unwrap_or(backoff_ms);
            tokio::time::sleep(Duration::from_millis(wait_ms)).await;
            backoff_ms = (backoff_ms * 2).min(4000);
            continue;
        }
        return Ok((status, resp_bytes));
    }
    Err(format!("http:429:{url}"))
}

/// Runs a Pathfinder GraphQL POST query and returns the raw JSON `data`
/// object.
pub async fn pathfinder_query(
    operation_name: &str,
    sha256_hash: &str,
    variables: Value,
) -> Result<Value, String> {
    let payload = json!({
        "variables": variables,
        "operationName": operation_name,
        "extensions": {
            "persistedQuery": {
                "version": 1,
                "sha256Hash": sha256_hash,
            }
        }
    });
    let (status, bytes) = authorized_request(
        reqwest::Method::POST,
        PATHFINDER_ENDPOINT,
        &[
            ("Accept", "application/json"),
            ("Content-Type", "application/json;charset=UTF-8"),
        ],
        Some(payload.to_string().into_bytes()),
    )
    .await?;

    let val: Value = serde_json::from_slice(&bytes)
        .map_err(|e| format!("decode:pathfinder {operation_name}: {e}"))?;
    if status != 200 {
        return Err(format!("http:{status}:pathfinder {operation_name}"));
    }
    val.get("data")
        .cloned()
        .filter(|d| d.is_object())
        .ok_or_else(|| format!("pathfinder:{operation_name}:missing data"))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn http_date_parses_to_unix_ms() {
        assert_eq!(parse_http_date_ms("Thu, 01 Jan 1970 00:00:00 GMT"), Some(0));
        assert_eq!(
            parse_http_date_ms("Wed, 16 Dec 2026 23:21:17 GMT"),
            Some(1_797_463_277_000)
        );
        assert_eq!(parse_http_date_ms("Tue, 29 Feb 2028 12:00:00 GMT"), Some(1_835_438_400_000));
        assert_eq!(parse_http_date_ms("not a date"), None);
    }

    #[test]
    fn small_clock_offsets_are_ignored() {
        assert_eq!(clock_offset_ms(1_000_000 + 30_000, 1_000_000), 0);
        assert_eq!(clock_offset_ms(1_000_000, 1_000_000 + 600_000), -600_000);
        assert_eq!(clock_offset_ms(1_000_000 + 3_600_000, 1_000_000), 3_600_000);
    }

    fn block_on<F: std::future::Future>(f: F) -> F::Output {
        tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap()
            .block_on(f)
    }

    #[test]
    fn session_override_is_task_scoped_and_inherited_by_spawn_scoped() {
        let far = now_ms() + 3_600_000;
        let state = SessionState {
            sp_dc: "backup-dc".to_string(),
            access_token: "backup-at".to_string(),
            access_token_expiry_ms: far,
            client_token: "backup-ct".to_string(),
            client_token_expiry_ms: far,
            ..SessionState::default()
        };
        let (direct, spawned, outside) = block_on(async {
            let inside = with_session(state, async {
                let direct = ensure_web_access_token(false).await.unwrap().token;
                let spawned = spawn_scoped(async {
                    (
                        ensure_web_access_token(false).await.unwrap().token,
                        ensure_client_token(false).await.unwrap().token,
                        current_session().sp_dc,
                    )
                })
                .await
                .unwrap();
                (direct, spawned)
            })
            .await;
            (inside.0, inside.1, session_override().is_none())
        });
        assert_eq!(direct, "backup-at");
        assert_eq!(
            spawned,
            ("backup-at".to_string(), "backup-ct".to_string(), "backup-dc".to_string())
        );
        // Unaffected outside the scope
        assert!(outside);
    }

    #[test]
    fn extra_headers_override_defaults_instead_of_duplicating() {
        let h = request_headers(
            "tok",
            Some("ct"),
            "zh-CN",
            &[("App-Platform", "Android"), ("user-agent", "Spotify/9 Android"), ("accept", "application/protobuf")],
        )
        .unwrap();
        let all = |n: &str| h.get_all(n).iter().map(|v| v.to_str().unwrap().to_string()).collect::<Vec<_>>();
        assert_eq!(all("app-platform"), ["Android"]);
        assert_eq!(all("user-agent"), ["Spotify/9 Android"]);
        assert_eq!(all("spotify-app-version"), [WEB_CLIENT_VERSION]);
        assert_eq!(all("authorization"), ["Bearer tok"]);
        assert_eq!(all("client-token"), ["ct"]);
        assert_eq!(all("accept"), ["application/protobuf"]);
        assert_eq!(all("accept-language"), ["zh-CN"]);
        let no_ct = request_headers("tok", Some(""), "", &[]).unwrap();
        assert!(no_ct.get("client-token").is_none());
        assert!(no_ct.get("accept-language").is_none());
        // An Accept-Language given explicitly by the caller wins, and only one copy
        // is sent
        let own = request_headers("tok", None, "zh-CN", &[("Accept-Language", "en")]).unwrap();
        assert_eq!(own.get_all("accept-language").iter().count(), 1);
        assert_eq!(own.get("accept-language").unwrap(), "en");
    }

    #[test]
    fn spawn_scoped_keeps_request_proxy() {
        let proxy = block_on(with_request_proxy("socks5h://127.0.0.1:1".to_string(), async {
            spawn_scoped(async { effective_proxy() }).await.unwrap()
        }));
        assert_eq!(proxy, "socks5h://127.0.0.1:1");
    }

    #[test]
    fn configure_and_clear_session_preserves_proxy_and_bumps_epoch() {
        configure_session(SessionState {
            sp_dc: "dc-1".to_string(),
            access_token: "at-1".to_string(),
            access_token_expiry_ms: now_ms() + 120_000,
            client_token: "ct-1".to_string(),
            client_token_expiry_ms: now_ms() + 120_000,
            device_id: "dev-1".to_string(),
            proxy: "http://127.0.0.1:7890".to_string(),
            epoch: 7,
        });
        let snap = snapshot();
        assert_eq!(snap.sp_dc, "dc-1");
        assert_eq!(snap.proxy, "http://127.0.0.1:7890");

        clear_session();
        let cleared = snapshot();
        assert!(cleared.sp_dc.is_empty());
        assert!(cleared.access_token.is_empty());
        assert_eq!(cleared.proxy, "http://127.0.0.1:7890");
        assert_eq!(cleared.epoch, 8);
    }

    #[test]
    fn platform_user_agent_and_js_sdk_match_target_os() {
        let ua = web_user_agent();
        let podcast_ua = podcast_user_agent();
        let (os, _, device_type) = js_sdk_platform();
        assert!(!podcast_ua.contains("Chrome/"));
        if cfg!(target_os = "android") {
            assert!(ua.contains("Android"));
            assert_eq!(os, "android");
            assert_eq!(device_type, "smartphone");
        } else if cfg!(target_os = "macos") {
            assert!(ua.contains("Macintosh"));
            assert_eq!(os, "osx");
            assert_eq!(device_type, "computer");
        } else if cfg!(target_os = "linux") {
            assert!(ua.contains("X11; Linux"));
            assert_eq!(os, "linux");
            assert_eq!(device_type, "computer");
        } else {
            assert!(ua.contains("Windows NT 10.0"));
            assert_eq!(os, "windows");
            assert_eq!(device_type, "computer");
        }
    }

    #[test]
    fn connect_receiver_user_agent_is_desktop() {
        let ua = connect_receiver_user_agent();
        assert!(!ua.contains("Mobile"));
        assert!(!ua.contains("Android"));
        if !cfg!(target_os = "android") {
            assert_eq!(ua, web_user_agent());
        }
    }
}
