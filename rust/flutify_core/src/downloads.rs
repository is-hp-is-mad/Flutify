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
use std::time::Duration;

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
    pub max_attempts_per_segment: u32,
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

    /// Writes the response body in order at the current position of segment
    /// [index].
    async fn consume(&self, response: reqwest::Response, index: usize) -> Result<(), String> {
        let mut stream = response.bytes_stream();
        while let Some(chunk) = stream.next().await {
            if self.cancelled.load(Ordering::SeqCst) {
                return Err("request:下载已取消".into());
            }
            let chunk = chunk.map_err(|e| format!("request:{e}"))?;
            self.write(index, &chunk)?;
        }
        Ok(())
    }

    /// Fetches segment [index]; on failure resumes from the received position
    /// and rotates CDNs.
    async fn fetch_segment(&self, index: usize) -> Result<(), String> {
        let mut last = String::from("request:分段下载失败");
        for _ in 0..self.options.max_attempts_per_segment.max(1) {
            if self.cancelled.load(Ordering::SeqCst) {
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
            let url = self.next_url();
            let builder = match request(&self.options.proxy, &url, &self.options.headers, Some((start, Some(end)))) {
                Ok(b) => b,
                Err(e) => return Err(e),
            };
            match builder.send().await {
                Ok(response) if response.status().as_u16() == 206 => {
                    match self.consume(response, index).await {
                        Ok(()) => {
                            let segments = self.segments.lock().unwrap();
                            if segments.got[index] >= segments.len[index] {
                                return Ok(());
                            }
                            last = "request:分段响应提前结束".into();
                        }
                        Err(e) => last = e,
                    }
                }
                Ok(response) => last = format!("request:分段请求 HTTP {}", response.status().as_u16()),
                Err(e) => last = error_text(&e),
            }
        }
        Err(last)
    }
}

/// Downloads the whole file to [FileDownloadOptions::path]; reports the total
/// bytes on completion.
pub async fn download_to_file(options: FileDownloadOptions, emit: Emit) {
    if let Err(message) = run_file(options, emit.clone()).await {
        emit(DownloadEvent { kind: EVENT_ERROR, message, ..Default::default() });
    }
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

    let url = shared.next_url();
    let first = request(&shared.options.proxy, &url, &shared.options.headers, Some((0, Some(segment_bytes - 1))))?
        .send()
        .await
        .map_err(|e| error_text(&e))?;
    let status = first.status().as_u16();
    let version = format!("{:?}", first.version());
    if status == 200 {
        // No Range support: the whole file is written in order from this one
        // response
        let total = first.content_length().unwrap_or(0);
        *shared.segments.lock().unwrap() = Segments { got: vec![0], len: vec![u64::MAX], total };
        (shared.emit)(DownloadEvent { kind: EVENT_META, status, total, message: version, ..Default::default() });
        shared.consume(first, 0).await?;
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
            if shared.consume(first, 0).await.is_err() {
                return shared.fetch_segment(0).await;
            }
            let incomplete = {
                let s = shared.segments.lock().unwrap();
                s.got[0] < s.len[0]
            };
            if incomplete { shared.fetch_segment(0).await } else { Ok(()) }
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
            },
            emit,
        ));
        assert_eq!(std::fs::read(&path).unwrap(), data);
        std::fs::remove_file(&path).ok();
        assert_eq!(events.lock().unwrap().last().unwrap().kind, EVENT_DONE);
    }
}
