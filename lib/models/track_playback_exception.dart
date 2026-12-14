/// Categories of full-track load failures, so the player can decide between
/// "notify and skip" and "notify and retry".
enum TrackPlaybackFailure {
  /// Not logged in or the session expired: a new login is needed, and
  /// skipping is pointless.
  notSignedIn,

  /// Missing web login state (sp_dc): the real Widevine key for DRM full-track
  /// playback depends on the web token, so the user has to complete a web
  /// login once; skipping is pointless.
  webSignInRequired,

  /// The track cannot be played in the current region / account (no audio
  /// file, licensing restrictions, Premium-only quality, etc.): notify and
  /// skip.
  unavailable,

  /// Temporary network or server error: notify; can be retried.
  network,

  /// The current network egress is in mainland China: Spotify is not
  /// available there, so tell the user to switch nodes (see
  /// PlaybackRegionGate).
  /// Kept separate from [unavailable]: it is not a problem with this track,
  /// and skipping to the next one will not help.
  regionBlocked,
}

/// Full-track load failure. [message] is a Simplified Chinese description
/// that can be shown to the user directly.
class TrackPlaybackException implements Exception {
  final TrackPlaybackFailure kind;
  final String message;

  /// The original error, for log debugging only.
  final Object? cause;

  const TrackPlaybackException(this.kind, this.message, [this.cause]);

  /// "Unplayable" errors: the player should skip to the next track
  /// automatically.
  bool get shouldSkip => kind == TrackPlaybackFailure.unavailable;

  @override
  String toString() => cause == null ? message : '$message（$cause）';
}
