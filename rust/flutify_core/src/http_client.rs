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
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

use tokio::runtime::Runtime;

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

/// reqwest clients cached by proxy address (one connection pool per proxy;
/// with HTTP/2, one connection per host).
/// An empty [proxy] means direct; otherwise it is `http://[user:pass@]host:port`
/// or `socks5h://…` (computed on the Dart side from the system / PAC / manual
/// settings). An invalid proxy address returns an error (starting with
/// `connect:`, so the caller can fall back to Dart).
pub fn client_for(proxy: &str) -> Result<reqwest::Client, String> {
    static CLIENTS: OnceLock<Mutex<HashMap<String, reqwest::Client>>> = OnceLock::new();
    let clients = CLIENTS.get_or_init(|| Mutex::new(HashMap::new()));
    if let Some(client) = clients.lock().unwrap().get(proxy) {
        return Ok(client.clone());
    }
    let mut builder = reqwest::Client::builder()
        .user_agent(crate::spotify_session::web_user_agent())
        .connect_timeout(Duration::from_secs(15))
        .pool_idle_timeout(Duration::from_secs(90))
        // Same as dart:io: do not follow redirects automatically; leave them
        // to the caller
        .redirect(reqwest::redirect::Policy::none());
    builder = if proxy.is_empty() {
        // Direct: do not read proxies from environment variables (Dart decides
        // the route)
        builder.no_proxy()
    } else {
        builder.proxy(reqwest::Proxy::all(proxy).map_err(|e| format!("connect:bad proxy: {e}"))?)
    };
    let client = builder.build().map_err(|e| format!("connect:{e}"))?;
    clients.lock().unwrap().insert(proxy.to_string(), client.clone());
    Ok(client)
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
        _ => client.execute(request).await.map_err(SendError::Http),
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

async fn execute(
    proxy: String,
    method: String,
    url: String,
    headers: Vec<HttpHeader>,
    body: Vec<u8>,
    timeout_ms: u64,
) -> HttpResult {
    let method = reqwest::Method::from_bytes(method.as_bytes())
        .map_err(|e| format!("connect:bad method: {e}"))?;
    let mut request = client_for(&proxy)?
        .request(method, &url)
        .timeout(Duration::from_millis(timeout_ms.max(1)));
    for header in headers {
        // HTTP/2 forbids connection-level headers; host is expressed by
        // :authority
        let lower = header.name.to_ascii_lowercase();
        if matches!(
            lower.as_str(),
            "host" | "connection" | "keep-alive" | "transfer-encoding" | "upgrade" | "content-length"
        ) {
            continue;
        }
        request = request.header(header.name, header.value);
    }
    if !body.is_empty() {
        request = request.body(body);
    }
    let response = request.send().await.map_err(|e| classify(&e))?;
    let status = response.status().as_u16();
    let version = format!("{:?}", response.version());
    let headers = response
        .headers()
        .iter()
        .filter_map(|(name, value)| {
            Some(HttpHeader {
                name: name.as_str().to_string(),
                value: value.to_str().ok()?.to_string(),
            })
        })
        .collect();
    let body = response
        .bytes()
        .await
        .map_err(|e| format!("request:{e}"))?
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
    runtime()
        .spawn(execute(proxy, method, url, headers, body, timeout_ms))
        .await
        .map_err(|e| format!("request:task failed: {e}"))?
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
