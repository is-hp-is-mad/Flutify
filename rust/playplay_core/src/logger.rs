//! High-performance categorized multi-file diagnostic logger in pure Rust.
//!
//! Writes every line to the combined `flutify.log` and its dedicated category
//! file (`decrypt.log`, `network.log`, `render.log`, `playback.log`,
//! `other.log`) using buffered I/O (`BufWriter<File>`) with startup rotation
//! and per-file byte caps.

use std::fs::{self, File, OpenOptions};
use std::io::{BufWriter, Write};
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};
use std::time::{SystemTime, UNIX_EPOCH};

const MAX_ALL_BYTES: usize = 8 * 1024 * 1024;
const MAX_CAT_BYTES: usize = 4 * 1024 * 1024;

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
#[repr(i32)]
pub enum LogCat {
    All = 0,
    Decrypt = 1,
    Network = 2,
    Render = 3,
    Playback = 4,
    Other = 5,
}

impl LogCat {
    pub const ALL_CATS: [LogCat; 6] = [
        LogCat::All,
        LogCat::Decrypt,
        LogCat::Network,
        LogCat::Render,
        LogCat::Playback,
        LogCat::Other,
    ];

    pub const fn stem(self) -> &'static str {
        match self {
            LogCat::All => "flutify",
            LogCat::Decrypt => "decrypt",
            LogCat::Network => "network",
            LogCat::Render => "render",
            LogCat::Playback => "playback",
            LogCat::Other => "other",
        }
    }

    pub const fn file_name(self) -> &'static str {
        match self {
            LogCat::All => "flutify.log",
            LogCat::Decrypt => "decrypt.log",
            LogCat::Network => "network.log",
            LogCat::Render => "render.log",
            LogCat::Playback => "playback.log",
            LogCat::Other => "other.log",
        }
    }

    pub const fn prev_file_name(self) -> &'static str {
        match self {
            LogCat::All => "flutify.prev.log",
            LogCat::Decrypt => "decrypt.prev.log",
            LogCat::Network => "network.prev.log",
            LogCat::Render => "render.prev.log",
            LogCat::Playback => "playback.prev.log",
            LogCat::Other => "other.prev.log",
        }
    }

    const fn limit(self) -> usize {
        match self {
            LogCat::All => MAX_ALL_BYTES,
            _ => MAX_CAT_BYTES,
        }
    }

    const fn idx(self) -> usize {
        self as usize
    }
}

#[inline]
fn contains_ascii_icase(haystack: &[u8], needle_lower: &[u8]) -> bool {
    if needle_lower.is_empty() || haystack.len() < needle_lower.len() {
        return false;
    }
    haystack
        .windows(needle_lower.len())
        .any(|w| w.iter().zip(needle_lower).all(|(a, b)| a.to_ascii_lowercase() == *b))
}

/// Classifies a log entry into its diagnostic category without heap allocation.
pub fn classify(level: &str, message: &str) -> LogCat {
    if level == "FlutterError" {
        return LogCat::Render;
    }
    let b = message.as_bytes();

    const DECRYPT_KEYS: &[&[u8]] = &[
        b"[playplay",
        b"[eme",
        b"[drm",
        b"[widevine",
        b"[fairplay",
        b"[license",
        b"decrypt",
        b"widevine",
        b"playplay",
        b"key_exchange",
        b"cenc",
        b"cdm",
    ];
    if DECRYPT_KEYS.iter().any(|k| contains_ascii_icase(b, k)) {
        return LogCat::Decrypt;
    }

    const NETWORK_KEYS: &[&[u8]] = &[
        b"[http",
        b"[net",
        b"[proxy",
        b"[auth",
        b"[desktop-auth",
        b"[web-token",
        b"[connect",
        b"[gateway",
        b"[region",
        b"[api",
        b"[pathfinder",
        b"spclient",
        b"accounts.spotify.com",
        b"dpop",
        b"oauth",
    ];
    if NETWORK_KEYS.iter().any(|k| contains_ascii_icase(b, k)) {
        return LogCat::Network;
    }

    const RENDER_KEYS: &[&[u8]] = &[
        b"[frame",
        b"[render",
        b"[shader",
        b"[glass",
        b"[hyper_glass",
        b"[lyrics",
        b"[super",
        b"[taskbar",
        b"[canvas",
        b"[motion",
        b"[apple_music",
        b"renderflex",
        b"overflowed",
    ];
    if RENDER_KEYS.iter().any(|k| contains_ascii_icase(b, k)) {
        return LogCat::Render;
    }

    const PLAYBACK_KEYS: &[&[u8]] = &[
        b"[playback",
        b"[audio",
        b"[media",
        b"[prefetch",
    ];
    if PLAYBACK_KEYS.iter().any(|k| contains_ascii_icase(b, k))
        || message.contains("[\u{8d77}\u{64ad}]")
    {
        return LogCat::Playback;
    }

    LogCat::Other
}

struct LoggerState {
    dir: Option<PathBuf>,
    writers: [Option<BufWriter<File>>; 6],
    written: [usize; 6],
}

impl LoggerState {
    fn new() -> Self {
        Self {
            dir: None,
            writers: [None, None, None, None, None, None],
            written: [0; 6],
        }
    }

    fn flush_all(&mut self) {
        for w in self.writers.iter_mut().flatten() {
            let _ = w.flush();
        }
    }

    fn close_all(&mut self) {
        self.flush_all();
        for w in self.writers.iter_mut() {
            *w = None;
        }
    }

    fn open_dir(&mut self, dir: &Path, rotate: bool, append: bool) -> bool {
        if fs::create_dir_all(dir).is_err() {
            return false;
        }
        self.close_all();
        self.dir = Some(dir.to_path_buf());
        for cat in LogCat::ALL_CATS {
            let path = dir.join(cat.file_name());
            if rotate {
                if let Ok(meta) = fs::metadata(&path) {
                    if meta.len() > 0 {
                        let prev = dir.join(cat.prev_file_name());
                        let _ = fs::remove_file(&prev);
                        let _ = fs::rename(&path, &prev);
                    }
                }
            }
            let file_res = if append {
                OpenOptions::new().create(true).append(true).open(&path)
            } else {
                OpenOptions::new()
                    .create(true)
                    .write(true)
                    .truncate(true)
                    .open(&path)
            };
            if let Ok(f) = file_res {
                let initial_len = if append {
                    f.metadata().map(|m| m.len() as usize).unwrap_or(0)
                } else {
                    0
                };
                self.writers[cat.idx()] = Some(BufWriter::with_capacity(16 * 1024, f));
                self.written[cat.idx()] = initial_len;
            }
        }
        true
    }

    fn write_cat(&mut self, cat: LogCat, line: &[u8]) {
        let i = cat.idx();
        if self.written[i] > cat.limit() {
            return;
        }
        if let Some(w) = self.writers[i].as_mut() {
            if w.write_all(line).is_ok() {
                self.written[i] += line.len();
            } else {
                self.writers[i] = None;
            }
        }
    }
}

fn global_logger() -> &'static Mutex<LoggerState> {
    static INSTANCE: OnceLock<Mutex<LoggerState>> = OnceLock::new();
    INSTANCE.get_or_init(|| Mutex::new(LoggerState::new()))
}

fn iso_timestamp_utc() -> String {
    let dur = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default();
    let secs = dur.as_secs() as i64;
    let micros = dur.subsec_micros();
    // Civil date from Unix days (Howard Hinnant's algorithm)
    let days = secs.div_euclid(86400);
    let sod = secs.rem_euclid(86400);
    let z = days + 719468;
    let era = if z >= 0 { z } else { z - 146096 } / 146097;
    let doe = (z - era * 146097) as u64;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let y = (yoe as i64) + era * 400;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let d = doy - (153 * mp + 2) / 5 + 1;
    let m = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = y + if m <= 2 { 1 } else { 0 };
    let hour = sod / 3600;
    let min = (sod % 3600) / 60;
    let sec = sod % 60;
    format!("{year:04}-{m:02}-{d:02}T{hour:02}:{min:02}:{sec:02}.{micros:06}Z")
}

pub fn init_log_dir(dir: &Path) -> bool {
    let Ok(mut state) = global_logger().lock() else {
        return false;
    };
    state.open_dir(dir, true, false)
}

pub fn set_log_dir(next_dir: &Path) -> bool {
    let Ok(mut state) = global_logger().lock() else {
        return false;
    };
    if state.dir.as_deref() == Some(next_dir) {
        return true;
    }
    if fs::create_dir_all(next_dir).is_err() {
        return false;
    }
    let probe = next_dir.join(".flutify_log_probe");
    if fs::write(&probe, b"ok").is_err() {
        return false;
    }
    let _ = fs::remove_file(&probe);

    let old_dir = state.dir.clone();
    state.close_all();

    if let Some(old) = old_dir {
        for cat in LogCat::ALL_CATS {
            let old_file = old.join(cat.file_name());
            if let Ok(meta) = fs::metadata(&old_file) {
                if meta.len() > 0 {
                    let new_file = next_dir.join(cat.file_name());
                    if let Ok(nm) = fs::metadata(&new_file) {
                        if nm.len() > 0 {
                            let prev_file = next_dir.join(cat.prev_file_name());
                            let _ = fs::remove_file(&prev_file);
                            let _ = fs::rename(&new_file, &prev_file);
                        }
                    }
                    let _ = fs::copy(&old_file, &new_file);
                }
            }
        }
    }

    state.open_dir(next_dir, false, true)
}

pub fn write_log(level: &str, message: &str) {
    let Ok(mut state) = global_logger().lock() else {
        return;
    };
    let ts = iso_timestamp_utc();
    let line = format!("{ts} [{level}] {message}\n");
    let bytes = line.as_bytes();
    state.write_cat(LogCat::All, bytes);
    let cat = classify(level, message);
    if cat != LogCat::All {
        state.write_cat(cat, bytes);
    }
}

pub fn flush_logs() {
    if let Ok(mut state) = global_logger().lock() {
        state.flush_all();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn classifies_categories_accurately() {
        assert_eq!(classify("LOG", "[playplay-src] Fast-start"), LogCat::Decrypt);
        assert_eq!(classify("LOG", "[HTTP] spclient.wg.spotify.com h2"), LogCat::Network);
        assert_eq!(classify("FlutterError", "RenderFlex overflowed"), LogCat::Render);
        assert_eq!(classify("LOG", "[playback] track started"), LogCat::Playback);
        assert_eq!(classify("LOG", "[Startup] ready"), LogCat::Other);
    }
}
