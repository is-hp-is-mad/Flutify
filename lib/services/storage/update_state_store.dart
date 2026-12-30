import 'key_value_store.dart';

/// Persists the in-app update policy and ignored-version state.
class UpdateStateStore {
  final KeyValueStore _prefs;

  UpdateStateStore(this._prefs);

  String get updateMode => _prefs.getString('update_mode') ?? 'manual';
  Future<bool> setUpdateMode(String value) =>
      _prefs.setString('update_mode', value);

  String get updateChannel => _prefs.getString('update_channel') ?? '';
  Future<bool> setUpdateChannel(String value) =>
      _prefs.setString('update_channel', value);

  String get skippedUpdate => _prefs.getString('update_skipped') ?? '';
  Future<bool> setSkippedUpdate(String value) =>
      _prefs.setString('update_skipped', value);

  String get lastUpdateCheck => _prefs.getString('update_last_check') ?? '';
  Future<bool> setLastUpdateCheck(String value) =>
      _prefs.setString('update_last_check', value);

  /// "Resume after update" marker: if something was playing when Install was
  /// tapped, records the time (millisecond timestamp) and the version at that
  /// moment; consumed once at startup.
  int? get resumeAfterUpdateAt => _prefs.getInt('update_resume_at');
  String get resumeAfterUpdateFrom =>
      _prefs.getString('update_resume_from') ?? '';
  Future<void> setResumeAfterUpdate(int atMs, String fromVersion) async {
    await _prefs.setInt('update_resume_at', atMs);
    await _prefs.setString('update_resume_from', fromVersion);
  }

  /// Which version already showed the "playlists not synced to Spotify"
  /// prompt (shown at most once per version).
  String get playlistSyncPromptedVersion =>
      _prefs.getString('playlist_sync_prompted_version') ?? '';
  Future<bool> setPlaylistSyncPromptedVersion(String value) =>
      _prefs.setString('playlist_sync_prompted_version', value);

  /// Whether the "next stage" announcement of the self-test builds was shown.
  bool get nextStageNoticeShown =>
      _prefs.getBool('next_stage_notice_shown') ?? false;
  Future<bool> setNextStageNoticeShown() =>
      _prefs.setBool('next_stage_notice_shown', true);

  Future<void> clearResumeAfterUpdate() async {
    await _prefs.remove('update_resume_at');
    await _prefs.remove('update_resume_from');
  }
}
