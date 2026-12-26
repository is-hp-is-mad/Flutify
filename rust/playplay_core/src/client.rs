use std::collections::HashMap;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};

use reqwest::Client;
use serde::Deserialize;
use tokio::sync::RwLock;

use crate::crypto::{make_dpop_jwt, PortableCredentials};
use crate::lifted::extract_audio_key_cached;
use crate::proto::{
    encode_client_token_request, encode_extended_metadata_request, encode_playplay_request,
    extract_ogg_file_id_from_metadata, parse_playplay_response,
};
use crate::{PlayPlayError, Result, PLAYPLAY_TOKEN, PLAYPLAY_VERSION, SPOTIFY_CLIENT_ID};

const UA_DESKTOP: &str = "Spotify/130100234 Win32_x86_64/0 (PC laptop)";
const SPCLIENT_HOST: &str = "https://spclient.wg.spotify.com";

#[derive(Debug, Clone)]
pub struct ResolvedTrack {
    pub track_id: String,
    pub file_id: String,
    pub audio_key: [u8; 16],
    pub cdn_url: String,
    pub encrypted_len: u64,
}

struct TokenCache {
    access_token: String,
    access_exp: Instant,
    client_token: String,
    client_exp: Instant,
}

pub struct SpotifyPlayPlayClient {
    http: Client,
    creds: Option<PortableCredentials>,
    tokens: RwLock<TokenCache>,
    track_cache: RwLock<HashMap<String, (ResolvedTrack, Instant)>>,
}

impl SpotifyPlayPlayClient {
    pub fn new(creds: Option<PortableCredentials>, static_access_token: Option<String>) -> Result<Self> {
        let http = Client::builder()
            .http1_only()
            .timeout(Duration::from_secs(30))
            .build()?;
        let now = Instant::now();
        let (tok, exp) = match static_access_token {
            Some(t) => (t, now + Duration::from_secs(3600)),
            None => (String::new(), now),
        };
        Ok(Self {
            http,
            creds,
            tokens: RwLock::new(TokenCache {
                access_token: tok,
                access_exp: exp,
                client_token: String::new(),
                client_exp: now,
            }),
            track_cache: RwLock::new(HashMap::new()),
        })
    }

    pub fn http(&self) -> &Client {
        &self.http
    }

    pub async fn get_access_token(&self) -> Result<String> {
        {
            let guard = self.tokens.read().await;
            if !guard.access_token.is_empty() && Instant::now() < guard.access_exp {
                return Ok(guard.access_token.clone());
            }
        }
        let creds = self
            .creds
            .as_ref()
            .ok_or_else(|| PlayPlayError::Protocol("No credentials configured (pass --auth-json)".into()))?;

        let token_url = "https://accounts.spotify.com/api/token";
        let mut nonce: Option<String> = None;

        for attempt in 0..2 {
            let dpop = make_dpop_jwt(&creds.dpop_private_key_pem, "POST", token_url, nonce.as_deref())?;
            let resp = self
                .http
                .post(token_url)
                .header("DPoP", dpop)
                .header("User-Agent", UA_DESKTOP)
                .form(&[
                    ("grant_type", "refresh_token"),
                    ("refresh_token", creds.refresh_token.as_str()),
                    ("client_id", creds.client_id.as_str()),
                ])
                .send()
                .await?;

            if resp.status().is_success() {
                #[derive(Deserialize)]
                struct TokResp {
                    access_token: String,
                    expires_in: Option<u64>,
                }
                let data: TokResp = resp.json().await?;
                let ttl = data.expires_in.unwrap_or(3600).saturating_sub(120).max(60);
                let mut guard = self.tokens.write().await;
                guard.access_token = data.access_token.clone();
                guard.access_exp = Instant::now() + Duration::from_secs(ttl);
                return Ok(data.access_token);
            }

            if attempt == 0 {
                if let Some(n) = resp
                    .headers()
                    .get("dpop-nonce")
                    .and_then(|v| v.to_str().ok())
                {
                    nonce = Some(n.to_string());
                    continue;
                }
            }
            let status = resp.status();
            let text = resp.text().await.unwrap_or_default();
            return Err(PlayPlayError::Protocol(format!("DPoP refresh HTTP {status}: {text}")));
        }
        Err(PlayPlayError::Protocol("DPoP refresh exhausted retries".into()))
    }

    pub async fn get_client_token(&self) -> Result<String> {
        {
            let guard = self.tokens.read().await;
            if !guard.client_token.is_empty() && Instant::now() < guard.client_exp {
                return Ok(guard.client_token.clone());
            }
        }
        let now = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_nanos();
        let body = encode_client_token_request("1.3.1.234", SPOTIFY_CLIENT_ID, &format!("{now:032x}"));
        let resp = self
            .http
            .post("https://clienttoken.spotify.com/v1/clienttoken")
            .header("Content-Type", "application/x-protobuf")
            .header("Accept", "application/json")
            .header("User-Agent", UA_DESKTOP)
            .body(body)
            .send()
            .await?;
        let val: serde_json::Value = resp.json().await?;
        let tok = val["granted_token"]["token"]
            .as_str()
            .ok_or_else(|| PlayPlayError::Protocol(format!("client-token failed: {val}")))?
            .to_string();
        let mut guard = self.tokens.write().await;
        guard.client_token = tok.clone();
        guard.client_exp = Instant::now() + Duration::from_secs(3600);
        Ok(tok)
    }

    pub async fn resolve_track(&self, track_id: &str) -> Result<ResolvedTrack> {
        {
            let guard = self.track_cache.read().await;
            if let Some((t, exp)) = guard.get(track_id) {
                if Instant::now() < *exp {
                    return Ok(t.clone());
                }
            }
        }

        let access = self.get_access_token().await?;
        let client_tok = self.get_client_token().await?;

        // 1. extended-metadata -> file_id
        let meta_resp = self
            .http
            .post(format!("{SPCLIENT_HOST}/extended-metadata/v0/extended-metadata"))
            .header("Authorization", format!("Bearer {access}"))
            .header("client-token", &client_tok)
            .header("Content-Type", "application/x-protobuf")
            .header("Accept", "application/x-protobuf")
            .header("User-Agent", UA_DESKTOP)
            .body(encode_extended_metadata_request(track_id))
            .send()
            .await?;
        if !meta_resp.status().is_success() {
            return Err(PlayPlayError::Protocol(format!(
                "extended-metadata HTTP {}",
                meta_resp.status()
            )));
        }
        let file_id = extract_ogg_file_id_from_metadata(&meta_resp.bytes().await?)?;

        // 2. PlayPlay v5 key exchange -> 16B obfuscated_key -> 16B plaintext AES-128 K0
        let ts = SystemTime::now().duration_since(UNIX_EPOCH).unwrap_or_default().as_secs();
        let pp_resp = self
            .http
            .post(format!("{SPCLIENT_HOST}/playplay/v1/key/{file_id}"))
            .header("Authorization", format!("Bearer {access}"))
            .header("client-token", &client_tok)
            .header("Content-Type", "application/x-protobuf")
            .header("Accept", "application/x-protobuf")
            .header("User-Agent", "Spotify/1.3.1.234 Win32_x86_64/0")
            .body(encode_playplay_request(PLAYPLAY_VERSION, &PLAYPLAY_TOKEN, ts))
            .send()
            .await?;
        if !pp_resp.status().is_success() {
            return Err(PlayPlayError::Protocol(format!("playplay HTTP {}", pp_resp.status())));
        }
        let obf_key = parse_playplay_response(&pp_resp.bytes().await?)?;
        let audio_key = tokio::task::spawn_blocking(move || extract_audio_key_cached(&obf_key))
            .await
            .map_err(|e| PlayPlayError::Vm(format!("spawn_blocking error: {e}")))??;

        // 3. storage-resolve -> CDN URL + HEAD Content-Length
        let sr_url = format!(
            "{SPCLIENT_HOST}/storage-resolve/v2/files/audio/interactive/11/{file_id}?version=10000000&product=9&platform=39&alt=json"
        );
        let sr_resp = self
            .http
            .get(sr_url)
            .header("Authorization", format!("Bearer {access}"))
            .header("client-token", &client_tok)
            .header("Accept", "application/json")
            .header("User-Agent", UA_DESKTOP)
            .send()
            .await?;
        let sr_json: serde_json::Value = sr_resp.json().await?;
        let cdn_url = sr_json["cdnurl"][0]
            .as_str()
            .ok_or_else(|| PlayPlayError::Protocol(format!("storage-resolve missing cdnurl: {sr_json}")))?
            .to_string();

        let head = self.http.head(&cdn_url).send().await?;
        let encrypted_len = head
            .headers()
            .get(reqwest::header::CONTENT_LENGTH)
            .and_then(|v| v.to_str().ok())
            .and_then(|s| s.parse::<u64>().ok())
            .unwrap_or(0);

        let resolved = ResolvedTrack {
            track_id: track_id.to_string(),
            file_id,
            audio_key,
            cdn_url,
            encrypted_len,
        };
        self.track_cache
            .write()
            .await
            .insert(track_id.to_string(), (resolved.clone(), Instant::now() + Duration::from_secs(900)));
        Ok(resolved)
    }
}
