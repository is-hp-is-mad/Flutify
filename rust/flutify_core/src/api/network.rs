//! Dart API for audio downloads and WebSocket (events are pushed via
//! StreamSink; cancelling the Dart subscription stops them).
//! The `proxy` of each function: empty = direct, otherwise the proxy address
//! chosen on the Dart side (see http_client::client_for).

use std::sync::Arc;

use crate::api::protocol::HttpHeaderEntry;
use crate::downloads::{self, DownloadEvent, Emit, FileDownloadOptions};
use crate::frb_generated::StreamSink;
use crate::http_client;
use crate::ws::{self, WsEmit, WsEvent};

/// Download event: `kind` 0 metadata / 1 data chunk / 2 progress / 3 done /
/// 4 failed (a `message` starting with `connect:` means not a single byte was
/// received).
pub struct AudioDownloadEvent {
    pub kind: u8,
    pub status: u16,
    pub total: i64,
    pub bytes: i64,
    pub data: Vec<u8>,
    pub message: String,
}

impl From<DownloadEvent> for AudioDownloadEvent {
    fn from(e: DownloadEvent) -> Self {
        Self {
            kind: e.kind,
            status: e.status,
            total: e.total as i64,
            bytes: e.bytes as i64,
            data: e.data,
            message: e.message,
        }
    }
}

fn pairs(headers: Vec<HttpHeaderEntry>) -> Vec<(String, String)> {
    headers.into_iter().map(|h| (h.name, h.value)).collect()
}

fn download_emit(sink: StreamSink<AudioDownloadEvent>) -> Emit {
    Arc::new(move |event: DownloadEvent| sink.add(event.into()).is_ok())
}

/// EME path: multi-connection segmented download written to [path], pushing
/// progress as "contiguous bytes available from 0".
#[allow(clippy::too_many_arguments)] // FFI entry; params map 1:1 to the Dart call
pub fn audio_download_to_file(
    sink: StreamSink<AudioDownloadEvent>,
    proxy: String,
    urls: Vec<String>,
    headers: Vec<HttpHeaderEntry>,
    path: String,
    segment_bytes: i64,
    connections: u32,
    max_attempts_per_segment: u32,
) {
    let emit = download_emit(sink);
    http_client::runtime().spawn(downloads::download_to_file(
        FileDownloadOptions {
            proxy,
            urls,
            headers: pairs(headers),
            path,
            segment_bytes: segment_bytes.max(1) as u64,
            connections,
            max_attempts_per_segment,
            patience: Default::default(),
        },
        emit,
    ));
}

/// WebSocket event: `kind` 0 connected / 1 text frame / 2 closed (`code`,
/// `text` is the reason) / 3 error (starting with `connect:` means the
/// handshake failed).
pub struct WebSocketEvent {
    pub kind: u8,
    pub text: String,
    pub code: u16,
}

impl From<WsEvent> for WebSocketEvent {
    fn from(e: WsEvent) -> Self {
        Self { kind: e.kind, text: e.text, code: e.code }
    }
}

/// Opens a WebSocket connection ([id] assigned by Dart); events keep coming
/// until the connection closes.
pub fn websocket_connect(
    sink: StreamSink<WebSocketEvent>,
    id: i64,
    proxy: String,
    url: String,
    headers: Vec<HttpHeaderEntry>,
) {
    let emit: WsEmit = Arc::new(move |event: WsEvent| sink.add(event.into()).is_ok());
    http_client::runtime().spawn(ws::connect(id as u64, proxy, url, pairs(headers), emit));
}

/// Sends a text frame; errors if the connection is already closed.
#[flutter_rust_bridge::frb(sync)]
pub fn websocket_send(id: i64, text: String) -> Result<(), String> {
    ws::send(id as u64, text)
}

/// Closes the connection actively.
#[flutter_rust_bridge::frb(sync)]
pub fn websocket_close(id: i64) {
    ws::close(id as u64)
}
