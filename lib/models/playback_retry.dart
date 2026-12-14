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
  final int attempt;
  final Duration delay;
  final bool waiting;

  const PlaybackRetry(this.attempt, this.delay, {this.waiting = true});
}
