//! Pure parsing API for Watch Feed responses (exposed to Dart via
//! flutter_rust_bridge).
//!
//! When the network request does not go through Rust (custom gateway, or
//! Pathfinder issued by Dart), Dart hands the response here for parsing, so
//! all Watch Feed data is parsed by Rust.

use crate::api::backend::{RustWatchFeedItemDto, RustWatchFeedPageDto, RustWatchFeedShelfDto};
use crate::watchfeed_backend;

/// One page of the desktop entity feed (Pathfinder `watchFeedEntity`).
pub struct RustWatchFeedEntityPageDto {
    pub items: Vec<RustWatchFeedItemDto>,
    pub total_count: i64,
    pub next_offset: Option<i64>,
}

/// `watch-feed-view/v1/feed` Protobuf response → one page.
pub fn rust_parse_watch_feed(bytes: Vec<u8>) -> RustWatchFeedPageDto {
    watchfeed_backend::parse_feed(&bytes).into()
}

/// `browsita/v1/browse` Protobuf response → the first WatchFeed section; None
/// if there is none.
pub fn rust_parse_watch_feed_browse_shelf(bytes: Vec<u8>) -> Option<RustWatchFeedShelfDto> {
    watchfeed_backend::parse_browse_shelf(&bytes).map(Into::into)
}

/// `watch-feed-entrypoints/v1/discovery-from-seed` Protobuf response → card
/// row; None when there is no content.
pub fn rust_parse_watch_feed_seed_shelf(bytes: Vec<u8>) -> Option<RustWatchFeedShelfDto> {
    watchfeed_backend::parse_seed_shelf(&bytes).map(Into::into)
}

/// The `data` object (JSON text) of a Pathfinder `watchFeedEntity` response
/// → one page.
pub fn rust_parse_watch_feed_entity(data_json: String) -> Result<RustWatchFeedEntityPageDto, String> {
    let data: serde_json::Value = serde_json::from_str(&data_json).map_err(|e| e.to_string())?;
    let page = watchfeed_backend::parse_entity_feed(&data);
    Ok(RustWatchFeedEntityPageDto {
        items: page.items.into_iter().map(Into::into).collect(),
        total_count: page.total_count,
        next_offset: page.next_offset,
    })
}

/// The `data` object (JSON text) of a Pathfinder `watchFeedView` response →
/// one page; [previous_items] are the item URIs seen on earlier pages
/// (written into the next page token).
pub fn rust_parse_watch_feed_discovery_view(
    data_json: String,
    previous_items: Vec<String>,
) -> Result<RustWatchFeedPageDto, String> {
    let data: serde_json::Value = serde_json::from_str(&data_json).map_err(|e| e.to_string())?;
    Ok(watchfeed_backend::parse_discovery_feed_view(&data, &previous_items).into())
}
