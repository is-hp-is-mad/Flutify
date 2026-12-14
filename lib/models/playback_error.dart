import 'track.dart';
import 'track_playback_exception.dart';

/// A record of one playback failure, for UI hints (SnackBar / in-player hint
/// bar).
///
/// [serial] increments on every failure: even if the same track fails twice
/// in a row, the UI can tell it is "a new one" and show the hint again.
class PlaybackError {
  final int serial;
  final SpotifyTrack track;
  final TrackPlaybackException exception;

  /// Whether the player has automatically skipped to the next track (only
  /// "unplayable" errors skip).
  final bool skipped;

  /// [consecutiveFailures] tracks in a row could not be played, so playback
  /// was paused automatically per settings (no more skipping).
  final bool autoPaused;

  /// Number of consecutive unplayable tracks so far (including this one).
  final int consecutiveFailures;

  /// The player is retrying the same track with backoff and has not given up
  /// on it yet.
  ///
  /// Such an error does not mean "this playback is over", only "this attempt
  /// did not load": subscribers to [playbackErrors] can use it to show the
  /// hint only once (or not at all), folding several network blips into one.
  final bool retryable;

  const PlaybackError({
    required this.serial,
    required this.track,
    required this.exception,
    required this.skipped,
    this.autoPaused = false,
    this.consecutiveFailures = 1,
    this.retryable = false,
  });

  TrackPlaybackFailure get kind => exception.kind;

  /// A Simplified Chinese description that can be shown to the user directly
  /// (without the track title).
  String get message => exception.message;

  /// The full hint including the track title, e.g.
  /// `Blinding Lights：这首歌暂时无法播放…`.
  String get messageWithTrack =>
      track.name.isEmpty ? message : '${track.name}：$message';
}
