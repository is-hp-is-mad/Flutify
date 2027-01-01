//! HTTP/2 client (reqwest + rustls): for cases like the Spotify API that fire
//! a dozen requests at once, it multiplexes them over one connection, saving
//! the per-request connection / handshake that dart:io (HTTP/1.1 only) needs
//! for each concurrent request.
//!
//! The proxy address is computed by Dart from the system / PAC / manual
//! settings and passed in ([client_for]); Spotify requests go through the
//! single exit [send_request], which rewrites them to the self-hosted gateway
//! when it is enabled (config pushed via `net_config`). Certificate
//! diagnostics remain in the Dart network layer.
//! Certificates are trusted from both the system store and the Mozilla roots
//! (HTTPS inspection proxies on corporate networks still work).

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, AtomicI64, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::Duration;

use futures_util::future::{select, Either};
use futures_util::FutureExt;
use tokio::runtime::Runtime;
use tokio::sync::Notify;

pub struct HttpHeader {
    pub name: String,
    pub value: String,
}

pub struct HttpResponse {
    pub status: u16,
    pub headers: Vec<HttpHeader>,
    pub body: Vec<u8>,
    /// The protocol actually negotiated (`HTTP/2.0` / `HTTP/1.1`), for
    /// diagnostics.
    pub version: String,
}

/// Error prefixes: `connect:` means the request was never sent (connection /
/// TLS failure), so the caller can safely retry over another channel;
/// `timeout:` / `request:` mean the request may have been sent and should not
/// be retried automatically.
pub type HttpResult = Result<HttpResponse, String>;

/// The tokio runtime shared by network tasks (HTTP / downloads / WebSocket).
pub fn runtime() -> &'static Runtime {
    static RUNTIME: OnceLock<Runtime> = OnceLock::new();
    RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .thread_name("flutify-http")
            .enable_all()
            .build()
            .expect("tokio runtime")
    })
}

/// Cached clients: proxy address + whether every request opens a new
/// connection.
type ClientCache = Mutex<HashMap<(String, bool), reqwest::Client>>;

fn clients() -> &'static ClientCache {
    static CLIENTS: OnceLock<ClientCache> = OnceLock::new();
    CLIENTS.get_or_init(|| Mutex::new(HashMap::new()))
}

/// How long an unused connection stays open. Mobile carriers / OS Doze drop
/// idle TCP sockets much sooner than desktop networks, so keep mobile pools
/// shorter while desktop stays longer than a song.
#[cfg(any(target_os = "android", target_os = "ios", target_env = "ohos"))]
const POOL_IDLE: Duration = Duration::from_secs(75);
#[cfg(not(any(target_os = "android", target_os = "ios", target_env = "ohos")))]
const POOL_IDLE: Duration = Duration::from_secs(240);

/// reqwest clients cached by proxy address (one connection pool per proxy;
/// with HTTP/2, one connection per host).
/// An empty [proxy] means direct; otherwise it is `http://[user:pass@]host:port`
/// or `socks5h://…` (computed on the Dart side from the system / PAC / manual
/// settings). An invalid proxy address returns an error (starting with
/// `connect:`, so the caller can fall back to Dart).
pub fn client_for(proxy: &str) -> Result<reqwest::Client, String> {
    cached_client(proxy, false)
}

/// [fresh]: never reuses a connection, for checks that must see the current
/// network exit rather than the one an open connection was made through.
fn cached_client(proxy: &str, fresh: bool) -> Result<reqwest::Client, String> {
    let key = (proxy.to_string(), fresh);
    if let Some(client) = clients().lock().unwrap().get(&key) {
        return Ok(client.clone());
    }
    let mut builder = reqwest::Client::builder()
        .user_agent(crate::spotify_session::web_user_agent())
        .connect_timeout(Duration::from_secs(15))
        .tcp_keepalive(Duration::from_secs(30))
        .pool_idle_timeout(POOL_IDLE)
        // One HTTP/2 connection carries every request to a host, so a dead
        // one (Wi-Fi to mobile data, a NAT that forgot it) would hold all of
        // them until their timeouts. A request that hears nothing for a while
        // pings the server, and the connection is dropped if no answer comes.
        // Idle connections send nothing.
        .http2_keep_alive_interval(Duration::from_secs(8))
        .http2_keep_alive_timeout(Duration::from_secs(5))
        // Same as dart:io: do not follow redirects automatically; leave them
        // to the caller
        .redirect(reqwest::redirect::Policy::none());
    if fresh {
        builder = builder.pool_max_idle_per_host(0);
    }
    builder = if proxy.is_empty() {
        // Direct: do not read proxies from environment variables (Dart decides
        // the route)
        builder.no_proxy()
    } else {
        builder.proxy(reqwest::Proxy::all(proxy).map_err(|e| format!("connect:bad proxy: {e}"))?)
    };
    let client = builder.build().map_err(|e| format!("connect:{e}"))?;
    // Concurrent cold starts may build several clients outside the lock.
    // Keep the first pool so in-flight requests and later reads share it.
    Ok(clients().lock().unwrap().entry(key).or_insert(client).clone())
}

/// Forgets every pooled connection: the next request to each host connects
/// again. Called when the network changed or the app was suspended, where the
/// old connections are dead without anyone having said so. Requests in
/// progress keep their connection.
pub fn reset_connections() {
    clients().lock().unwrap().clear();
}

/// Evicts the pooled client for a single proxy so the next request opens a
/// fresh TCP/TLS/HTTP2 connection.
pub fn evict_client(proxy: &str) {
    clients()
        .lock()
        .unwrap()
        .remove(&(proxy.to_string(), false));
}

/// Whether [error] looks like a dead/stale pooled connection (NAT drop, OS
/// freezer/Doze, server idle close, HTTP/2 GOAWAY/RST) rather than a timeout,
/// a fresh TCP connect failure (e.g. unreachable host), or an application error.
pub fn is_stale_connection_error(error: &reqwest::Error) -> bool {
    if error.is_timeout() || error.is_connect() {
        return false;
    }
    let msg = error.to_string().to_ascii_lowercase();
    [
        "connection closed",
        "connection reset",
        "broken pipe",
        "unexpected eof",
        "incomplete message",
        "channel closed",
        "http2 error",
        "goaway",
        "connection aborted",
        "software caused connection abort",
    ]
    .iter()
    .any(|needle| msg.contains(needle))
}

/// Error of [send_request]: keeps the reqwest error (callers may need to tell
/// connect from timeout); anything else is a description.
#[derive(Debug)]
pub enum SendError {
    Http(reqwest::Error),
    Other(String),
}

impl std::fmt::Display for SendError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            SendError::Http(e) => write!(f, "{e}"),
            SendError::Other(s) => f.write_str(s),
        }
    }
}

/// Replacement for `RequestBuilder::send`: sends through [send_request]
/// (gateway rewriting / redirects are handled there).
pub trait RoutedSend {
    fn send_routed(self) -> impl std::future::Future<Output = Result<reqwest::Response, SendError>> + Send;
}

impl RoutedSend for reqwest::RequestBuilder {
    fn send_routed(self) -> impl std::future::Future<Output = Result<reqwest::Response, SendError>> + Send {
        send_request(self)
    }
}

/// Max redirects followed in gateway mode (same as Dart
/// `GatewayHttpClient.maxRedirects`).
const GATEWAY_MAX_REDIRECTS: usize = 5;

/// The single exit for Spotify requests: when the self-hosted gateway is off,
/// sends the request as is (redirects not followed, same behavior as
/// before); when the gateway is on and the target is covered by
/// [crate::net_config::gateway_supports], rewrites it to
/// `{gateway}/{host}{path}?{query}`, adds the gateway credential header,
/// sends it through the **gateway host's** proxy, and, like Dart's
/// `GatewayHttpClient`, follows GET / HEAD (and POST 303) redirects hop by
/// hop through the gateway, refusing HTTPS downgrades.
///
/// Requests already rewritten to the gateway address by Dart (downloads, the
/// HTTP/2 channel) can also pass through here: the gateway host itself is not
/// in the supported list, so it is not rewritten twice.
pub async fn send_request(builder: reqwest::RequestBuilder) -> Result<reqwest::Response, SendError> {
    let (client, request) = builder.build_split();
    let request = request.map_err(SendError::Http)?;
    match crate::net_config::get().gateway {
        Some(gateway) if crate::net_config::gateway_supports(request.url()) => {
            send_via_gateway(request, &gateway).await
        }
        _ => client.execute(request).await.map_err(|e| {
            if is_stale_connection_error(&e) {
                reset_connections();
            }
            SendError::Http(e)
        }),
    }
}

async fn send_via_gateway(
    request: reqwest::Request,
    gateway: &crate::net_config::GatewayConfig,
) -> Result<reqwest::Response, SendError> {
    use reqwest::header::{HeaderName, HeaderValue, CONTENT_LENGTH, CONTENT_TYPE, LOCATION};

    let gateway_client = client_for(&gateway.proxy).map_err(SendError::Other)?;
    let mut target = request.url().clone();
    let mut method = request.method().clone();
    let mut headers = request.headers().clone();
    let timeout = request.timeout().copied();
    let mut body = request.body().and_then(|b| b.as_bytes()).map(<[u8]>::to_vec);

    for hop in 0..=GATEWAY_MAX_REDIRECTS {
        let supported = crate::net_config::gateway_supports(&target);
        let url = if supported {
            let mut path = target.path().to_string();
            if let Some(q) = target.query() {
                path.push('?');
                path.push_str(q);
            }
            let routed = gateway.route(target.host_str().unwrap_or_default(), &path);
            reqwest::Url::parse(&routed).map_err(|e| SendError::Other(format!("gateway:bad url: {e}")))?
        } else {
            target.clone()
        };
        let mut req = reqwest::Request::new(method.clone(), url);
        *req.headers_mut() = headers.clone();
        if supported {
            for (k, v) in gateway.headers() {
                let name = HeaderName::from_bytes(k.as_bytes()).map_err(|e| SendError::Other(e.to_string()))?;
                let value = HeaderValue::from_str(&v).map_err(|e| SendError::Other(e.to_string()))?;
                req.headers_mut().insert(name, value);
            }
        }
        *req.timeout_mut() = timeout;
        if let Some(ref b) = body {
            *req.body_mut() = Some(b.clone().into());
        }
        // A redirect to a host outside the gateway (rare) connects through
        // the Spotify host's proxy without gateway credentials
        let client = if supported {
            gateway_client.clone()
        } else {
            client_for(&crate::net_config::get().proxy).map_err(SendError::Other)?
        };
        let response = client.execute(req).await.map_err(SendError::Http)?;

        let status = response.status();
        let location = response.headers().get(LOCATION).and_then(|v| v.to_str().ok()).map(str::to_string);
        let next_method = match (method.as_str(), status.as_u16()) {
            ("GET" | "HEAD", _) => Some(method.clone()),
            ("POST", 303) => Some(reqwest::Method::GET),
            _ => None,
        };
        let (Some(location), Some(next_method)) = (location, next_method) else {
            return Ok(response);
        };
        if !status.is_redirection() {
            return Ok(response);
        }
        if hop == GATEWAY_MAX_REDIRECTS {
            return Err(SendError::Other("request:Redirect limit exceeded".into()));
        }
        let next = target
            .join(&location)
            .map_err(|e| SendError::Other(format!("request:bad redirect: {e}")))?;
        if target.scheme() == "https" && next.scheme() != "https" {
            return Err(SendError::Other("request:Insecure redirect".into()));
        }
        if next_method != method {
            body = None;
            headers.remove(CONTENT_TYPE);
            headers.remove(CONTENT_LENGTH);
        }
        method = next_method;
        target = next;
    }
    Err(SendError::Other("request:Redirect limit exceeded".into()))
}

/// Direct client (for tests and calls that need no proxy).
pub fn shared_client() -> reqwest::Client {
    client_for("").expect("direct client")
}

fn classify(error: &reqwest::Error) -> String {
    if error.is_connect() {
        format!("connect:{error}")
    } else if error.is_timeout() {
        format!("timeout:{error}")
    } else {
        format!("request:{error}")
    }
}

/// One request as handed over by Dart.
pub struct HttpRequest {
    pub proxy: String,
    pub method: String,
    pub url: String,
    pub headers: Vec<HttpHeader>,
    pub body: Vec<u8>,
    /// See [cached_client].
    pub fresh: bool,
}

fn is_idempotent_method(method: &str) -> bool {
    method.eq_ignore_ascii_case("GET")
        || method.eq_ignore_ascii_case("HEAD")
        || method.eq_ignore_ascii_case("OPTIONS")
}

fn build(request: &HttpRequest, fresh: bool) -> Result<reqwest::RequestBuilder, String> {
    let method = reqwest::Method::from_bytes(request.method.as_bytes())
        .map_err(|e| format!("connect:bad method: {e}"))?;
    let mut builder = cached_client(&request.proxy, fresh)?.request(method, &request.url);
    for header in &request.headers {
        // HTTP/2 forbids connection-level headers; host is expressed by
        // :authority
        let lower = header.name.to_ascii_lowercase();
        if matches!(
            lower.as_str(),
            "host" | "connection" | "keep-alive" | "transfer-encoding" | "upgrade" | "content-length"
        ) {
            continue;
        }
        builder = builder.header(&header.name, &header.value);
    }
    if !request.body.is_empty() {
        builder = builder.body(request.body.clone());
    }
    Ok(builder)
}

fn headers_of(response: &reqwest::Response) -> Vec<HttpHeader> {
    response
        .headers()
        .iter()
        .filter_map(|(name, value)| {
            Some(HttpHeader {
                name: name.as_str().to_string(),
                value: value.to_str().ok()?.to_string(),
            })
        })
        .collect()
}

async fn send_with_stale_retry(
    request: &HttpRequest,
    timeout: Duration,
) -> Result<reqwest::Response, String> {
    match build(request, request.fresh)?
        .timeout(timeout)
        .send()
        .await
    {
        Ok(resp) => Ok(resp),
        Err(e) => {
            if !request.fresh && is_stale_connection_error(&e) {
                evict_client(&request.proxy);
                if is_idempotent_method(&request.method) {
                    return build(request, true)?
                        .timeout(timeout)
                        .send()
                        .await
                        .map_err(|e2| classify(&e2));
                }
            }
            Err(classify(&e))
        }
    }
}

async fn execute(request: HttpRequest, timeout_ms: u64) -> HttpResult {
    let response = send_with_stale_retry(&request, Duration::from_millis(timeout_ms.max(1))).await?;
    let status = response.status().as_u16();
    let version = format!("{:?}", response.version());
    let headers = headers_of(&response);
    let body = response
        .bytes()
        .await
        .map_err(|e| {
            if is_stale_connection_error(&e) {
                evict_client(&request.proxy);
            }
            format!("request:{e}")
        })?
        .to_vec();
    Ok(HttpResponse {
        status,
        headers,
        body,
        version,
    })
}

/// Sends a request and reads the whole response body. Runs on a separate
/// tokio runtime while the caller (an frb thread) only waits for the result;
/// concurrent calls share one connection pool (one connection under HTTP/2).
pub async fn send(
    proxy: String,
    method: String,
    url: String,
    headers: Vec<HttpHeader>,
    body: Vec<u8>,
    timeout_ms: u64,
) -> HttpResult {
    let request = HttpRequest { proxy, method, url, headers, body, fresh: false };
    runtime()
        .spawn(execute(request, timeout_ms))
        .await
        .map_err(|e| format!("request:task failed: {e}"))?
}

// ---------------------------------------------------------------------------
// Responses read piece by piece
// ---------------------------------------------------------------------------

/// A response whose body is still on the way: read it with [read_body], and
/// give it up early with [close_body].
pub struct OpenResponse {
    pub id: i64,
    pub status: u16,
    pub headers: Vec<HttpHeader>,
    pub version: String,
}

struct OpenBody {
    /// None once the end was reached.
    response: tokio::sync::Mutex<Option<reqwest::Response>>,
    closed: Notify,
    started: AtomicBool,
}

fn bodies() -> &'static Mutex<HashMap<i64, Arc<OpenBody>>> {
    static BODIES: OnceLock<Mutex<HashMap<i64, Arc<OpenBody>>>> = OnceLock::new();
    BODIES.get_or_init(|| Mutex::new(HashMap::new()))
}

static NEXT_ID: AtomicI64 = AtomicI64::new(1);

/// A body nobody started reading is dropped after this long. It would hold a
/// share of the connection's flow control window for good, for example when
/// the caller's own timeout passed just before the headers arrived.
const UNREAD_BODY_LIFETIME: Duration = Duration::from_secs(60);

/// At most this much is handed over in one [read_body].
const MAX_READ: usize = 256 * 1024;

/// Sends a request and returns once the response headers are here
/// ([timeout_ms] covers only that part). The caller pulls the body, so a slow
/// reader slows the server down instead of filling the memory.
pub async fn open(request: HttpRequest, timeout_ms: u64) -> Result<OpenResponse, String> {
    runtime()
        .spawn(async move {
            let limit = Duration::from_millis(timeout_ms.max(1));
            let response = tokio::time::timeout(limit, send_with_stale_retry(&request, limit))
                .await
                .map_err(|_| "timeout:no response headers".to_string())??;
            let id = NEXT_ID.fetch_add(1, Ordering::Relaxed);
            let opened = OpenResponse {
                id,
                status: response.status().as_u16(),
                headers: headers_of(&response),
                version: format!("{:?}", response.version()),
            };
            let body = Arc::new(OpenBody {
                response: tokio::sync::Mutex::new(Some(response)),
                closed: Notify::new(),
                started: AtomicBool::new(false),
            });
            let unread = Arc::downgrade(&body);
            bodies().lock().unwrap().insert(id, body);
            tokio::spawn(async move {
                tokio::time::sleep(UNREAD_BODY_LIFETIME).await;
                if unread.upgrade().is_some_and(|b| !b.started.load(Ordering::SeqCst)) {
                    close_body(id);
                }
            });
            Ok(opened)
        })
        .await
        .map_err(|e| format!("request:task failed: {e}"))?
}

/// The next piece of a body; None at the end. Waits at most [timeout_ms] for
/// the server to send something. After an error or the end the body is gone.
pub async fn read_body(id: i64, timeout_ms: u64) -> Result<Option<Vec<u8>>, String> {
    let Some(body) = bodies().lock().unwrap().get(&id).cloned() else {
        return Err("request:response closed".into());
    };
    body.started.store(true, Ordering::SeqCst);
    let result = runtime()
        .spawn(async move {
            let next = Box::pin(next_piece(&body, timeout_ms));
            let closed = Box::pin(body.closed.notified());
            match select(next, closed).await {
                Either::Left((piece, _)) => piece,
                Either::Right(_) => Err("request:response closed".into()),
            }
        })
        .await
        .map_err(|e| format!("request:task failed: {e}"))
        .and_then(|piece| piece);
    if !matches!(result, Ok(Some(_))) {
        bodies().lock().unwrap().remove(&id);
    }
    result
}

async fn next_piece(body: &OpenBody, timeout_ms: u64) -> Result<Option<Vec<u8>>, String> {
    let mut slot = body.response.lock().await;
    let Some(response) = slot.as_mut() else {
        return Ok(None);
    };
    let limit = Duration::from_millis(timeout_ms.max(1));
    let first = tokio::time::timeout(limit, response.chunk())
        .await
        .map_err(|_| "timeout:no data".to_string())?
        .map_err(|e| format!("request:{e}"))?;
    let Some(first) = first else {
        *slot = None;
        return Ok(None);
    };
    let mut out = first.to_vec();
    // HTTP/2 frames are 16 KB: hand over what has already arrived in one go
    let mut ended = false;
    while out.len() < MAX_READ {
        match response.chunk().now_or_never() {
            Some(Ok(Some(more))) => out.extend_from_slice(&more),
            Some(Ok(None)) => {
                ended = true;
                break;
            }
            Some(Err(e)) => return Err(format!("request:{e}")),
            None => break,
        }
    }
    if ended {
        *slot = None;
    }
    Ok(Some(out))
}

/// Gives up a body before its end (does nothing when it already ended).
pub fn close_body(id: i64) {
    if let Some(body) = bodies().lock().unwrap().remove(&id) {
        body.closed.notify_one();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn block<F: std::future::Future>(f: F) -> F::Output {
        // Tests drive it with a separate current-thread runtime (simulating
        // frb's non-tokio executor)
        tokio::runtime::Builder::new_current_thread()
            .enable_all()
            .build()
            .unwrap()
            .block_on(f)
    }

    #[test]
    fn unreachable_host_is_a_connect_error() {
        // Nothing listens on 127.0.0.1:1: the connection fails, an error that
        // is safe to retry over another channel
        let result = block(send(String::new(), "GET".into(), "https://127.0.0.1:1/".into(), vec![], vec![], 3000));
        let error = result.err().expect("should fail");
        assert!(error.starts_with("connect:"), "{error}");
    }

    #[test]
    fn invalid_method_is_rejected_before_sending() {
        let result = block(send(String::new(), "BAD METHOD".into(), "https://example.com/".into(), vec![], vec![], 3000));
        assert!(result.err().unwrap().starts_with("connect:"));
    }

    fn request(url: &str, fresh: bool) -> HttpRequest {
        HttpRequest {
            proxy: String::new(),
            method: "GET".into(),
            url: url.into(),
            headers: vec![],
            body: vec![],
            fresh,
        }
    }

    /// Answers every connection with [head] and then [pieces], one per
    /// [pause]; counts the connections.
    fn serve(head: String, pieces: Vec<Vec<u8>>, pause: Duration) -> (String, Arc<AtomicI64>) {
        use std::io::{Read, Write};
        let listener = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let url = format!("http://{}/file", listener.local_addr().unwrap());
        let connections = Arc::new(AtomicI64::new(0));
        let count = connections.clone();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { break };
                count.fetch_add(1, Ordering::SeqCst);
                let (head, pieces) = (head.clone(), pieces.clone());
                std::thread::spawn(move || {
                    let mut buffer = [0u8; 4096];
                    while stream.read(&mut buffer).is_ok_and(|n| n > 0) {
                        if stream.write_all(head.as_bytes()).is_err() {
                            return;
                        }
                        for piece in &pieces {
                            std::thread::sleep(pause);
                            if stream.write_all(piece).is_err() {
                                return;
                            }
                        }
                    }
                });
            }
        });
        (url, connections)
    }

    #[test]
    fn body_is_read_piece_by_piece_until_the_end() {
        let pieces = vec![vec![1u8; 1000], vec![2u8; 1000], vec![3u8; 1000]];
        let (url, _) = serve(
            "HTTP/1.1 206 Partial Content\r\nContent-Length: 3000\r\nX-Test: yes\r\n\r\n".into(),
            pieces.clone(),
            Duration::from_millis(30),
        );
        block(async {
            let opened = open(request(&url, false), 3000).await.unwrap();
            assert_eq!((opened.status, opened.version.as_str()), (206, "HTTP/1.1"));
            assert!(opened.headers.iter().any(|h| h.name == "x-test" && h.value == "yes"));
            let mut reads = 0;
            let mut all = Vec::new();
            while let Some(piece) = read_body(opened.id, 3000).await.unwrap() {
                reads += 1;
                all.extend(piece);
            }
            assert_eq!(all, pieces.concat());
            assert!(reads >= 2, "the first piece must not wait for the last");
            // The body is gone after its end
            assert!(read_body(opened.id, 100).await.is_err());
        });
    }

    #[test]
    fn closing_a_body_ends_a_waiting_read() {
        let (url, _) = serve(
            "HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n".into(),
            vec![],
            Duration::ZERO,
        );
        block(async {
            let opened = open(request(&url, false), 3000).await.unwrap();
            let id = opened.id;
            std::thread::spawn(move || {
                std::thread::sleep(Duration::from_millis(100));
                close_body(id);
            });
            let error = read_body(id, 10_000).await.unwrap_err();
            assert!(error.starts_with("request:"), "{error}");
        });
    }

    #[test]
    fn a_silent_server_times_out() {
        let (url, _) = serve(
            "HTTP/1.1 200 OK\r\nContent-Length: 10\r\n\r\n".into(),
            vec![],
            Duration::ZERO,
        );
        block(async {
            let opened = open(request(&url, false), 3000).await.unwrap();
            let error = read_body(opened.id, 100).await.unwrap_err();
            assert!(error.starts_with("timeout:"), "{error}");
        });
    }

    #[test]
    fn fresh_requests_never_reuse_a_connection() {
        let (url, connections) = serve(
            "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok".into(),
            vec![],
            Duration::ZERO,
        );
        block(async {
            for fresh in [false, true] {
                let before = connections.load(Ordering::SeqCst);
                for _ in 0..3 {
                    let opened = open(request(&url, fresh), 3000).await.unwrap();
                    while read_body(opened.id, 3000).await.unwrap().is_some() {}
                    // The connection returns to the pool in the background
                    std::thread::sleep(Duration::from_millis(50));
                }
                let used = connections.load(Ordering::SeqCst) - before;
                assert_eq!(used, if fresh { 3 } else { 1 });
            }
        });
    }

    /// Real network: checks that HTTP/2 can be negotiated with Spotify.
    /// Ignored by default (no network in CI); run locally with
    /// `cargo test -- --ignored`.
    #[test]
    #[ignore]
    fn negotiates_http2_with_spotify() {
        let response = block(send(
            String::new(),
            "GET".into(),
            "https://spclient.wg.spotify.com/".into(),
            vec![],
            vec![],
            15000,
        ))
        .expect("request");
        assert_eq!(response.version, "HTTP/2.0");
    }
}

#[cfg(test)]
mod gateway_tests {
    use super::*;
    use crate::net_config::GatewayConfig;
    use tokio::io::{AsyncReadExt, AsyncWriteExt};
    use tokio::net::TcpListener;

    /// Local "gateway": replies to each connection with a preset response in
    /// order, recording the request line and headers.
    async fn fake_gateway(responses: Vec<&'static str>) -> (String, tokio::task::JoinHandle<Vec<String>>) {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let base = format!("http://{}/gw", listener.local_addr().unwrap());
        let handle = tokio::spawn(async move {
            let mut seen = Vec::new();
            for resp in responses {
                let (mut sock, _) = listener.accept().await.unwrap();
                let mut buf = Vec::new();
                let mut chunk = [0u8; 1024];
                while !buf.windows(4).any(|w| w == b"\r\n\r\n") {
                    let n = sock.read(&mut chunk).await.unwrap();
                    if n == 0 {
                        break;
                    }
                    buf.extend_from_slice(&chunk[..n]);
                }
                seen.push(String::from_utf8_lossy(&buf).to_lowercase());
                sock.write_all(resp.as_bytes()).await.unwrap();
                sock.shutdown().await.ok();
            }
            seen
        });
        (base, handle)
    }

    #[test]
    fn gateway_rewrites_url_adds_credentials_and_follows_redirects() {
        runtime().block_on(async {
            let (base, server) = fake_gateway(vec![
                "HTTP/1.1 302 Found\r\nLocation: https://api.spotify.com/v1/next?x=1\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok",
            ])
            .await;
            let gateway = GatewayConfig {
                base,
                username: "u1".into(),
                password: "p1".into(),
                proxy: String::new(),
            };
            let request = shared_client()
                .get("https://api.spotify.com/v1/me?market=from_token")
                .header("Authorization", "Bearer t")
                .build()
                .unwrap();
            let response = send_via_gateway(request, &gateway).await.unwrap();
            assert_eq!(response.status().as_u16(), 200);
            assert_eq!(response.text().await.unwrap(), "ok");
            let seen = server.await.unwrap();
            assert!(seen[0].starts_with("get /gw/api.spotify.com/v1/me?market=from_token http/1.1"), "{}", seen[0]);
            assert!(seen[0].contains("x-proxy-user: u1") && seen[0].contains("x-proxy-pass: p1"));
            assert!(seen[0].contains("authorization: bearer t"));
            assert!(seen[1].starts_with("get /gw/api.spotify.com/v1/next?x=1 http/1.1"), "{}", seen[1]);
            assert!(seen[1].contains("x-proxy-user: u1"));
        });
    }

    #[test]
    fn gateway_refuses_https_downgrade_and_keeps_post_redirects() {
        runtime().block_on(async {
            let (base, server) = fake_gateway(vec![
                "HTTP/1.1 302 Found\r\nLocation: http://api.spotify.com/v1/x\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                "HTTP/1.1 307 Temporary Redirect\r\nLocation: /v1/y\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
            ])
            .await;
            let gateway = GatewayConfig { base, username: "u".into(), password: "p".into(), proxy: String::new() };
            let get = shared_client().get("https://api.spotify.com/v1/me").build().unwrap();
            let err = send_via_gateway(get, &gateway).await.unwrap_err();
            assert!(err.to_string().contains("Insecure redirect"));
            // POST + 307: not followed; handed back to the caller as is
            let post = shared_client().post("https://api.spotify.com/v1/me").body("b").build().unwrap();
            let response = send_via_gateway(post, &gateway).await.unwrap();
            assert_eq!(response.status().as_u16(), 307);
            server.await.unwrap();
        });
    }
}
