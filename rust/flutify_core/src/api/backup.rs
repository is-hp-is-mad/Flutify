//! Dart API for multi-account playlist backup: fetches the unique
//! identifier, liked songs and saved playlists using the backup account's own
//! session (see `crate::backup_backend`).
//! Serialization and writing to disk are still done in Dart
//! (`BackupAccount.toJson` + [`super::backend::rust_write_backup_file_atomic`]).

use crate::api::backend::{RustPlaylistDto, RustTrackDto};
use crate::backup_backend::{self, BackupFetchInput};
use crate::http_client;

/// Fetch request: the backup account's session credentials, known profile
/// and API parameters.
pub struct RustBackupFetchRequest {
    pub sp_dc: String,
    pub access_token: String,
    pub client_token: String,
    pub user_id: String,
    pub email: String,
    pub display_name: String,
    pub avatar_url: String,
    pub spclient_base: String,
    pub web_api_base: String,
    pub profile_attributes_hash: String,
    pub decorate_hash: String,
    pub library_tracks_hash: String,
    /// When the main session (the account signed in on this device) is
    /// available, use it to fill in track details and to fetch playlists the
    /// backup account cannot read.
    pub use_main_session: bool,
    pub proxy: String,
}

pub struct RustBackupSnapshotDto {
    pub id: String,
    pub email: String,
    pub display_name: String,
    pub avatar_url: String,
    pub liked_tracks: Vec<RustTrackDto>,
    pub playlists: Vec<RustPlaylistDto>,
}

/// Fetches a snapshot with the backup account's session. Errors:
/// `backup:missing credentials`, `backup:token:…` (token exchange failed),
/// `backup:no_user_id` (unique identifier unreadable).
pub async fn rust_backup_fetch_snapshot(
    request: RustBackupFetchRequest,
) -> Result<RustBackupSnapshotDto, String> {
    let input = BackupFetchInput {
        sp_dc: request.sp_dc,
        access_token: request.access_token,
        client_token: request.client_token,
        user_id: request.user_id,
        email: request.email,
        display_name: request.display_name,
        avatar_url: request.avatar_url,
        spclient_base: request.spclient_base,
        web_api_base: request.web_api_base,
        profile_attributes_hash: request.profile_attributes_hash,
        decorate_hash: request.decorate_hash,
        library_tracks_hash: request.library_tracks_hash,
        use_main_session: request.use_main_session,
        proxy: request.proxy,
    };
    let snapshot = http_client::runtime()
        .spawn(backup_backend::fetch_snapshot(input))
        .await
        .map_err(|e| format!("join:{e}"))??;
    Ok(RustBackupSnapshotDto {
        id: snapshot.id,
        email: snapshot.email,
        display_name: snapshot.display_name,
        avatar_url: snapshot.avatar_url,
        liked_tracks: snapshot.liked_tracks.into_iter().map(Into::into).collect(),
        playlists: snapshot.playlists.into_iter().map(Into::into).collect(),
    })
}
