//! Dart API for the unified network config: once Dart has resolved the
//! system proxy / PAC / manual proxy / self-hosted gateway, it pushes the
//! result at startup and on change, and networking inside Rust (session token
//! renewal, AP persistent connections, etc.) routes by it (see
//! `crate::net_config`).

use crate::net_config::{self, GatewayConfig, NetConfig};

/// The resolved network config.
pub struct RustNetConfig {
    /// Proxy for Spotify hosts: `''` for direct, otherwise
    /// `http://[user:pass@]host:port` / `socks5h://host:port`.
    pub proxy: String,
    /// Self-hosted gateway prefix (a validated `https://host/prefix`); empty
    /// means the gateway is disabled.
    pub gateway_base: String,
    pub gateway_username: String,
    pub gateway_password: String,
    /// Proxy used to reach the gateway host (same format as [proxy]).
    pub gateway_proxy: String,
}

/// Replaces the current network config (also used as the default proxy for
/// Rust sessions).
#[flutter_rust_bridge::frb(sync)]
pub fn rust_net_configure(config: RustNetConfig) {
    let gateway = (!config.gateway_base.is_empty()).then(|| GatewayConfig {
        base: config.gateway_base,
        username: config.gateway_username,
        password: config.gateway_password,
        proxy: config.gateway_proxy,
    });
    net_config::set(NetConfig {
        proxy: config.proxy,
        gateway,
    });
}

