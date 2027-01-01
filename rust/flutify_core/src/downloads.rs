//! Audio downloads:
//! - [download_to_file]: the main EME path. Multi-connection segmented Range
//!   download written straight to a file, reporting progress as "contiguous
//!   bytes available from 0", with the same semantics as
//!   `lib/services/eme/segmented_download.dart`; when the CDN supports
//!   HTTP/2, all segments share one connection.
//!
//! Results are reported one by one through a callback (the api layer wires
//! it to frb's StreamSink); a callback returning false means the caller has
//! cancelled, and the download stops immediately.
//! The proxy / gateway route is chosen on the Dart side from the network
//! settings and passed in.

use std::fs::{File, OpenOptions};
use std::io::{Seek, SeekFrom, Write};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use futures_util::StreamExt;

use crate::http_client;

/// Download event. `kind`: 0 = metadata (status / total, and the negotiated
/// protocol such as `HTTP/2.0` in message), 1 = data chunk
/// (data), 2 = progress (bytes / total), 3 = done (total), 4 = failed
/// (message; starting with `connect:` means not a single byte was received
/// yet).
#[derive(Debug, Clone, Default)]
pub struct DownloadEvent {
    pub kind: u8,
    pub status: u16,
    pub total: u64,
    pub bytes: u64,
    pub data: Vec<u8>,
    pub message: String,
}

pub const EVENT_META: u8 = 0;
pub const EVENT_DATA: u8 = 1;
pub const EVENT_PROGRESS: u8 = 2;
pub const EVENT_DONE: u8 = 3;
pub const EVENT_ERROR: u8 = 4;

/// Event callback: returning false means the caller no longer listens
/// (cancelled).
pub type Emit = Arc<dyn Fn(DownloadEvent) -> bool + Send + Sync>;

fn request(
    proxy: &str,
    url: &str,
    headers: &[(String, String)],
    range: Option<(u64, Option<u64>)>,
) -> Result<reqwest::RequestBuilder, String> {
    let mut builder = http_client::client_for(proxy)?
        .get(url)
        .timeout(Duration::from_secs(120));
    for (name, value) in headers {
        builder = builder.header(name.as_str(), value.as_str());
    }
    if let Some((start, end)) = range {
        let value = match end {
            Some(end) => format!("bytes={start}-{end}"),
            None => format!("bytes={start}-"),
        };
        builder = builder.header("Range", value);
    }
    Ok(builder)
}

fn error_text(e: &reqwest::Error) -> String {
    if e.is_connect() {
        format!("connect:{e}")
    } else {
        format!("request:{e}")
    }
}

/// The total from `Content-Range: bytes a-b/total`.
fn total_from_content_range(response: &reqwest::Response) -> Option<u64> {
    let value = response.headers().get("content-range")?.to_str().ok()?;
    value.rsplit('/').next()?.trim().parse().ok()
}

// ---------------------------------------------------------------------------
// Segmented download to file (EME path)
// ---------------------------------------------------------------------------

pub struct FileDownloadOptions {
    /// Proxy address (empty = direct), see [http_client::client_for].
    pub proxy: String,
    pub urls: Vec<String>,
    pub headers: Vec<(String, String)>,
    pub path: String,
    pub segment_bytes: u64,
    pub connections: u32,
    /// Answers with an error status in a row before giving up.
    pub max_attempts_per_segment: u32,
    pub patience: Patience,
}

/// How long a download puts up with a bad connection. The song plays from the
/// part already on disk meanwhile, so waiting beats failing.
#[derive(Debug, Clone, Copy)]
pub struct Patience {
    /// Nothing heard for this long: the connection is taken for dead and the
    /// rest is asked for again. HTTP/1.1 through a proxy has no ping, so
    /// without this a dropped connection held the song until the request's
    /// own timeout.
    pub stall: Duration,
    /// A segment that gets no byte for this long fails the download.
    pub give_up: Duration,
    /// Pause before the second try in a row without progress; doubles up to
    /// [Patience::max_delay].
    pub first_delay: Duration,
    pub max_delay: Duration,
}

impl Default for Patience {
    fn default() -> Self {
        Self {
            stall: Duration::from_secs(10),
            give_up: Duration::from_secs(60),
            first_delay: Duration::from_millis(500),
            max_delay: Duration::from_secs(5),
        }
    }
}

/// Why one try at a segment ended early.
enum Failure {
    /// The connection dropped, stalled or could not be made, or the server
    /// had a fault of its own (5xx): worth waiting for.
    Connection(String),
    /// The server answered and said no.
    Refused(String),
    /// Cancelled, or the file can't be written: trying again can't help.
    Fatal(String),
}

impl Failure {
    fn status(status: u16) -> Self {
        let message = format!("request:分段请求 HTTP {status}");
        if status >= 500 { Self::Connection(message) } else { Self::Refused(message) }
    }

    fn into_message(self) -> String {
        match self {
            Self::Connection(m) | Self::Refused(m) | Self::Fatal(m) => m,
        }
    }
}

struct Segments {
    /// Bytes written in order per segment / length of each segment.
    got: Vec<u64>,
    len: Vec<u64>,
    total: u64,
}

impl Segments {
    /// Bytes written contiguously from 0: the complete leading segments + the
    /// written part of the first unfinished segment.
    fn contiguous(&self) -> u64 {
        let mut sum = 0;
        for (got, len) in self.got.iter().zip(&self.len) {
            sum += got;
            if got < len {
                break;
            }
        }
        sum
    }
}

struct Shared {
    options: FileDownloadOptions,
    file: Mutex<File>,
    segments: Mutex<Segments>,
    cursor: Mutex<usize>,
    cancelled: AtomicBool,
    emit: Emit,
}

impl Shared {
    fn next_url(&self) -> String {
        let mut cursor = self.cursor.lock().unwrap();
        let url = self.options.urls[*cursor % self.options.urls.len()].clone();
        *cursor += 1;
        url
    }

    fn report(&self) {
        let (bytes, total) = {
            let segments = self.segments.lock().unwrap();
            (segments.contiguous(), segments.total)
        };
        if !(self.emit)(DownloadEvent { kind: EVENT_PROGRESS, bytes, total, ..Default::default() }) {
            self.cancelled.store(true, Ordering::SeqCst);
        }
    }

    fn write(&self, index: usize, data: &[u8]) -> Result<(), String> {
        let offset = index as u64 * self.options.segment_bytes;
        {
            let mut segments = self.segments.lock().unwrap();
            let position = offset + segments.got[index];
            let mut file = self.file.lock().unwrap();
            file.seek(SeekFrom::Start(position)).map_err(|e| format!("request:写文件失败：{e}"))?;
            file.write_all(data).map_err(|e| format!("request:写文件失败：{e}"))?;
            segments.got[index] += data.len() as u64;
        }
        self.report();
        Ok(())
    }

    fn is_cancelled(&self) -> bool {
        self.cancelled.load(Ordering::SeqCst)
    }

    /// Writes the response body in order at the current position of segment
    /// [index].
    async fn consume(&self, response: reqwest::Response, index: usize) -> Result<(), Failure> {
        let mut stream = response.bytes_stream();
        loop {
            let next = tokio::time::timeout(self.options.patience.stall, stream.next())
                .await
                .map_err(|_| Failure::Connection("request:连接没有数据".into()))?;
            let Some(chunk) = next else { return Ok(()) };
            if self.is_cancelled() {
                return Err(Failure::Fatal("request:下载已取消".into()));
            }
            let chunk = chunk.map_err(|e| Failure::Connection(format!("request:{e}")))?;
            self.write(index, &chunk).map_err(Failure::Fatal)?;
        }
    }

    /// One try at what is missing of segment [index]. Ok also when the
    /// response ended early.
    async fn try_segment(&self, index: usize, start: u64, end: u64) -> Result<(), Failure> {
        let url = self.next_url();
        let builder = request(&self.options.proxy, &url, &self.options.headers, Some((start, Some(end))))
            .map_err(Failure::Fatal)?;
        let response = tokio::time::timeout(self.options.patience.stall, builder.send())
            .await
            .map_err(|_| Failure::Connection("request:连接没有回应".into()))?
            .map_err(|e| Failure::Connection(error_text(&e)))?;
        match response.status().as_u16() {
            206 => self.consume(response, index).await,
            status => Err(Failure::status(status)),
        }
    }

    /// Fetches segment [index]; on failure resumes from the received position
    /// and rotates CDNs. Any progress starts the patience over.
    async fn fetch_segment(&self, index: usize) -> Result<(), String> {
        let patience = self.options.patience;
        let mut refusals = 0;
        let mut silent_since = Instant::now();
        let mut delay = patience.first_delay;
        loop {
            if self.is_cancelled() {
                return Err("request:下载已取消".into());
            }
            let (start, end) = {
                let segments = self.segments.lock().unwrap();
                let base = index as u64 * self.options.segment_bytes;
                (base + segments.got[index], base + segments.len[index] - 1)
            };
            if start > end {
                return Ok(());
            }
            let failure = match self.try_segment(index, start, end).await {
                Ok(()) => Failure::Connection("request:分段响应提前结束".into()),
                Err(failure) => failure,
            };
            let (got, len) = {
                let segments = self.segments.lock().unwrap();
                (segments.got[index], segments.len[index])
            };
            if got >= len {
                return Ok(());
            }
            let progressed = index as u64 * self.options.segment_bytes + got > start;
            if progressed {
                refusals = 0;
                silent_since = Instant::now();
                delay = patience.first_delay;
            }
            match failure {
                Failure::Fatal(message) => return Err(message),
                Failure::Refused(message) => {
                    refusals += 1;
                    if refusals >= self.options.max_attempts_per_segment.max(1) {
                        return Err(message);
                    }
                }
                Failure::Connection(message) => {
                    if silent_since.elapsed() >= patience.give_up {
                        return Err(message);
                    }
                    if !progressed {
                        tokio::time::sleep(delay).await;
                        delay = (delay * 2).min(patience.max_delay);
                    }
                }
            }
        }
    }
}

/// Downloads the whole file to [FileDownloadOptions::path]; reports the total
/// bytes on completion.
pub async fn download_to_file(options: FileDownloadOptions, emit: Emit) {
    if let Err(message) = run_file(options, emit.clone()).await {
        emit(DownloadEvent { kind: EVENT_ERROR, message, ..Default::default() });
    }
}

/// The answer to the first request. A server that stays silent is asked once
/// more on another address; the caller has retries of its own for everything
/// else, since nothing plays yet.
async fn first_response(shared: &Shared) -> Result<reqwest::Response, String> {
    let end = shared.options.segment_bytes - 1;
    for _ in 0..2 {
        let url = shared.next_url();
        let sent = request(&shared.options.proxy, &url, &shared.options.headers, Some((0, Some(end))))?.send();
        if let Ok(response) = tokio::time::timeout(shared.options.patience.stall, sent).await {
            return response.map_err(|e| error_text(&e));
        }
    }
    Err("connect:CDN 没有回应".into())
}

async fn run_file(options: FileDownloadOptions, emit: Emit) -> Result<(), String> {
    if options.urls.is_empty() {
        return Err("request:没有可用的 CDN 地址".into());
    }
    if let Some(parent) = std::path::Path::new(&options.path).parent() {
        std::fs::create_dir_all(parent).map_err(|e| format!("request:创建目录失败：{e}"))?;
    }
    let file = OpenOptions::new()
        .create(true)
        .write(true)
        .truncate(true)
        .open(&options.path)
        .map_err(|e| format!("request:打开文件失败：{e}"))?;
    let segment_bytes = options.segment_bytes.max(1);
    let shared = Arc::new(Shared {
        file: Mutex::new(file),
        segments: Mutex::new(Segments { got: vec![0], len: vec![u64::MAX], total: 0 }),
        cursor: Mutex::new(0),
        cancelled: AtomicBool::new(false),
        emit,
        options: FileDownloadOptions { segment_bytes, ..options },
    });

    let first = first_response(&shared).await?;
    let status = first.status().as_u16();
    let version = format!("{:?}", first.version());
    if status == 200 {
        // No Range support: the whole file is written in order from this one
        // response
        let total = first.content_length().unwrap_or(0);
        *shared.segments.lock().unwrap() = Segments { got: vec![0], len: vec![u64::MAX], total };
        (shared.emit)(DownloadEvent { kind: EVENT_META, status, total, message: version, ..Default::default() });
        shared.consume(first, 0).await.map_err(Failure::into_message)?;
        let written = shared.segments.lock().unwrap().got[0];
        (shared.emit)(DownloadEvent { kind: EVENT_DONE, total: written, ..Default::default() });
        return Ok(());
    }
    if status != 206 {
        return Err(format!("request:CDN 返回 HTTP {status}"));
    }
    const MAX_DOWNLOAD_BYTES: u64 = 4 * 1024 * 1024 * 1024;
    const MAX_SEGMENTS: u64 = 65_536;
    let total = total_from_content_range(&first)
        .filter(|t| *t > 0 && *t <= MAX_DOWNLOAD_BYTES)
        .ok_or_else(|| "request:CDN 返回无效的 Content-Range 总长".to_string())?;
    let raw_count = total.div_ceil(segment_bytes);
    if raw_count == 0 || raw_count > MAX_SEGMENTS {
        return Err("request:CDN 分片数量超出上限".to_string());
    }
    let count = raw_count as usize;
    *shared.segments.lock().unwrap() = Segments {
        got: vec![0; count],
        len: (0..count)
            .map(|i| segment_bytes.min(total - i as u64 * segment_bytes))
            .collect(),
        total,
    };
    (shared.emit)(DownloadEvent { kind: EVENT_META, status, total, message: version, ..Default::default() });

    let next = Arc::new(Mutex::new(1usize));
    let mut tasks = Vec::new();
    // The first segment runs alongside the other connections
    {
        let shared = shared.clone();
        tasks.push(tokio::spawn(async move {
            if let Err(Failure::Fatal(message)) = shared.consume(first, 0).await {
                return Err(message);
            }
            // Returns at once when nothing is missing
            shared.fetch_segment(0).await
        }));
    }
    for _ in 0..shared.options.connections.saturating_sub(1).max(1) {
        let shared = shared.clone();
        let next = next.clone();
        tasks.push(tokio::spawn(async move {
            loop {
                let index = {
                    let mut n = next.lock().unwrap();
                    if *n >= count {
                        return Ok(());
                    }
                    let i = *n;
                    *n += 1;
                    i
                };
                shared.fetch_segment(index).await?;
            }
        }));
    }
    let mut first_error = None;
    for task in tasks {
        let result = task.await.map_err(|e| format!("request:task failed: {e}")).and_then(|r| r);
        if let Err(e) = result {
            shared.cancelled.store(true, Ordering::SeqCst);
            first_error.get_or_insert(e);
        }
    }
    if let Some(e) = first_error {
        return Err(e);
    }
    shared.file.lock().unwrap().flush().map_err(|e| format!("request:{e}"))?;
    (shared.emit)(DownloadEvent { kind: EVENT_DONE, total, ..Default::default() });
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::io::Read;
    use std::net::TcpListener;
    use std::sync::atomic::AtomicUsize;

    /// Minimal HTTP/1.1 Range server (for tests) that returns the requested
    /// range of [body]; with `support_range=false` it always returns the full
    /// 200.
    fn serve(body: Vec<u8>, support_range: bool, requests: Arc<AtomicUsize>) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let mut stream = match stream { Ok(s) => s, Err(_) => break };
                let body = body.clone();
                let requests = requests.clone();
                std::thread::spawn(move || {
                    let mut buf = [0u8; 4096];
                    let n = stream.read(&mut buf).unwrap_or(0);
                    requests.fetch_add(1, Ordering::SeqCst);
                    let text = String::from_utf8_lossy(&buf[..n]).to_lowercase();
                    let range = text.lines().find_map(|l| l.strip_prefix("range: bytes=")).map(|r| {
                        let (a, b) = r.trim().split_once('-').unwrap();
                        let a: usize = a.parse().unwrap();
                        let b = if b.is_empty() { body.len() - 1 } else { b.parse::<usize>().unwrap().min(body.len() - 1) };
                        (a, b)
                    });
                    let response = match (support_range, range) {
                        (true, Some((a, b))) => {
                            let mut r = format!(
                                "HTTP/1.1 206 Partial Content\r\nContent-Length: {}\r\nContent-Range: bytes {a}-{b}/{}\r\nConnection: close\r\n\r\n",
                                b - a + 1,
                                body.len()
                            )
                            .into_bytes();
                            r.extend_from_slice(&body[a..=b]);
                            r
                        }
                        _ => {
                            let mut r = format!(
                                "HTTP/1.1 200 OK\r\nContent-Length: {}\r\nConnection: close\r\n\r\n",
                                body.len()
                            )
                            .into_bytes();
                            r.extend_from_slice(&body);
                            r
                        }
                    };
                    let _ = stream.write_all(&response);
                });
            }
        });
        format!("http://{addr}/audio")
    }

    fn block<F: std::future::Future>(f: F) -> F::Output {
        tokio::runtime::Builder::new_multi_thread().worker_threads(2).enable_all().build().unwrap().block_on(f)
    }

    fn collect() -> (Emit, Arc<Mutex<Vec<DownloadEvent>>>) {
        let events = Arc::new(Mutex::new(Vec::new()));
        let sink = events.clone();
        (Arc::new(move |e| { sink.lock().unwrap().push(e); true }), events)
    }

    fn body(len: usize) -> Vec<u8> {
        (0..len).map(|i| (i * 31 % 251) as u8).collect()
    }

    #[test]
    fn segmented_file_download_matches_and_reports_contiguous_progress() {
        let data = body(10_000);
        let url = serve(data.clone(), true, Arc::new(AtomicUsize::new(0)));
        let path = std::env::temp_dir().join(format!("flutify_seg_{}.bin", std::process::id()));
        let (emit, events) = collect();
        block(download_to_file(
            FileDownloadOptions {
                proxy: String::new(),
                urls: vec![url],
                headers: vec![],
                path: path.to_string_lossy().into(),
                segment_bytes: 1024,
                connections: 3,
                max_attempts_per_segment: 2,
                patience: Patience::default(),
            },
            emit,
        ));
        let written = std::fs::read(&path).unwrap();
        std::fs::remove_file(&path).ok();
        assert_eq!(written, data);
        let events = events.lock().unwrap();
        assert_eq!(events.last().unwrap().kind, EVENT_DONE, "{:?}", events.last());
        // Contiguous available bytes never decrease and end at the total
        // length
        let progress: Vec<u64> = events.iter().filter(|e| e.kind == EVENT_PROGRESS).map(|e| e.bytes).collect();
        assert!(progress.windows(2).all(|w| w[0] <= w[1]));
        assert_eq!(*progress.last().unwrap(), 10_000);
    }

    #[test]
    fn file_download_without_range_support_falls_back_to_single_stream() {
        let data = body(5000);
        let url = serve(data.clone(), false, Arc::new(AtomicUsize::new(0)));
        let path = std::env::temp_dir().join(format!("flutify_full_{}.bin", std::process::id()));
        let (emit, events) = collect();
        block(download_to_file(
            FileDownloadOptions {
                proxy: String::new(),
                urls: vec![url],
                headers: vec![],
                path: path.to_string_lossy().into(),
                segment_bytes: 1024,
                connections: 3,
                max_attempts_per_segment: 2,
                patience: Patience::default(),
            },
            emit,
        ));
        assert_eq!(std::fs::read(&path).unwrap(), data);
        std::fs::remove_file(&path).ok();
        assert_eq!(events.lock().unwrap().last().unwrap().kind, EVENT_DONE);
    }

    /// What the server of [flaky] does with a request.
    #[derive(Clone, Copy, PartialEq)]
    enum Act {
        /// Sends half of the range, then nothing, without closing.
        Stall,
        /// Closes without an answer.
        Drop,
        Refuse,
        Serve,
    }

    /// Range server whose [act] picks the behaviour from the request number
    /// (from 0) and the start of the range.
    fn flaky(body: Vec<u8>, act: impl Fn(usize, usize) -> Act + Send + Sync + 'static) -> String {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let act = Arc::new(act);
        let count = Arc::new(AtomicUsize::new(0));
        std::thread::spawn(move || {
            for stream in listener.incoming() {
                let Ok(mut stream) = stream else { break };
                let (body, act, count) = (body.clone(), act.clone(), count.clone());
                std::thread::spawn(move || {
                    let mut buf = [0u8; 4096];
                    let n = stream.read(&mut buf).unwrap_or(0);
                    let text = String::from_utf8_lossy(&buf[..n]).to_lowercase();
                    let range = text.lines().find_map(|l| l.strip_prefix("range: bytes=")).unwrap().to_string();
                    let (a, b) = range.trim().split_once('-').unwrap();
                    let a: usize = a.parse().unwrap();
                    let b = b.parse::<usize>().unwrap().min(body.len() - 1);
                    let what = act(count.fetch_add(1, Ordering::SeqCst), a);
                    if what == Act::Drop {
                        return;
                    }
                    if what == Act::Refuse {
                        let _ = stream.write_all(b"HTTP/1.1 403 Forbidden\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
                        return;
                    }
                    let mut r = format!(
                        "HTTP/1.1 206 Partial Content\r\nContent-Length: {}\r\nContent-Range: bytes {a}-{b}/{}\r\nConnection: close\r\n\r\n",
                        b - a + 1,
                        body.len()
                    )
                    .into_bytes();
                    let end = if what == Act::Stall { a + (b - a) / 2 } else { b + 1 };
                    r.extend_from_slice(&body[a..end]);
                    let _ = stream.write_all(&r);
                    if what == Act::Stall {
                        std::thread::sleep(Duration::from_secs(20));
                    }
                });
            }
        });
        format!("http://{addr}/audio")
    }

    fn download(name: &str, url: String, give_up: Duration) -> (Vec<u8>, DownloadEvent, Duration) {
        let path = std::env::temp_dir().join(format!("flutify_{name}_{}.bin", std::process::id()));
        let (emit, events) = collect();
        let started = Instant::now();
        block(download_to_file(
            FileDownloadOptions {
                proxy: String::new(),
                urls: vec![url],
                headers: vec![],
                path: path.to_string_lossy().into(),
                segment_bytes: 1024,
                connections: 2,
                max_attempts_per_segment: 3,
                patience: Patience {
                    stall: Duration::from_millis(500),
                    give_up,
                    first_delay: Duration::from_millis(20),
                    max_delay: Duration::from_millis(50),
                },
            },
            emit,
        ));
        let took = started.elapsed();
        let written = std::fs::read(&path).unwrap();
        std::fs::remove_file(&path).ok();
        let last = events.lock().unwrap().last().unwrap().clone();
        (written, last, took)
    }

    #[test]
    fn a_silent_connection_is_replaced_and_the_rest_resumed() {
        let data = body(5000);
        // The first response stalls half way, and so does one later segment
        let url = flaky(data.clone(), |n, start| if n == 0 || start == 3072 { Act::Stall } else { Act::Serve });
        let (written, last, took) = download("stall", url, Duration::from_secs(10));
        assert_eq!(last.kind, EVENT_DONE, "{last:?}");
        assert_eq!(written, data);
        assert!(took < Duration::from_secs(5), "{took:?}");
    }

    #[test]
    fn a_short_outage_does_not_end_the_download() {
        let data = body(5000);
        // Many more failures in a row than max_attempts_per_segment
        let url = flaky(data.clone(), |n, _| if (1..12).contains(&n) { Act::Drop } else { Act::Serve });
        let (written, last, _) = download("outage", url, Duration::from_secs(10));
        assert_eq!(last.kind, EVENT_DONE, "{last:?}");
        assert_eq!(written, data);
    }

    #[test]
    fn a_lasting_outage_and_a_refusal_still_fail() {
        let url = flaky(body(5000), |n, _| if n == 0 { Act::Serve } else { Act::Drop });
        let (_, last, took) = download("offline", url, Duration::from_millis(400));
        assert_eq!(last.kind, EVENT_ERROR);
        assert!(took >= Duration::from_millis(400), "{took:?}");

        // An answer that says no is not waited out
        let url = flaky(body(5000), |n, _| if n == 0 { Act::Serve } else { Act::Refuse });
        let (_, last, took) = download("refused", url, Duration::from_secs(30));
        assert_eq!(last.kind, EVENT_ERROR);
        assert!(last.message.contains("403"), "{last:?}");
        assert!(took < Duration::from_secs(5), "{took:?}");
    }
}
