/// One visible retry, first while waiting and then while opening the source.
class PlaybackRetry {
  /// Maximum number of backoff retries within one load attempt.
  ///
  /// Backoff waits [delay] seconds on attempt number attempt, growing
  /// linearly: 3 retries means 1+2+3 = 6 seconds.
  /// Network failures also replay the whole track once (see
  /// PlaybackProvider._retryTrack), so in the worst case the user waits 12
  /// seconds before seeing an error.
  /// Any longer and the user would just be staring at "Retrying" instead of
  /// listening; the hint bar during the wait does have "Cancel", but the
  /// default path should not force anyone to tap it.
  static const int limit = 3;

  /// Maximum number of automatic reloads while Spotify rate-limits DRM
  /// license requests (HTTP 429).
  ///
  /// Nothing can be played until the limit lifts, and nobody can tell when
  /// that is, so the player keeps trying on its own for about eight minutes
  /// (see [throttleDelay]) instead of stopping at the first refusal.
  static const int throttleLimit = 10;

  /// Wait before automatic reload number [attempt] of a rate-limited track:
  /// 15, 30 and 45 seconds, then a minute each. Each reload sends one license
  /// request, so this is also how rarely Spotify hears from us meanwhile.
  static Duration throttleDelay(int attempt) =>
      Duration(seconds: attempt < 4 ? attempt * 15 : 60);

  final int attempt;
  final Duration delay;
  final bool waiting;

  /// The wait is for Spotify's license rate limit, not for the connection.
  final bool throttled;

  const PlaybackRetry(
    this.attempt,
    this.delay, {
    this.waiting = true,
    this.throttled = false,
  });
}
