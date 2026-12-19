import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../models/playback_retry.dart';
import '../network/network_failure.dart';

/// Playback network retry budget and backoff state machine (split out of
/// `PlaybackProvider` to keep it cohesive).
///
/// Rules:
/// - one manual play attempt or one auto skip gets [PlaybackRetry.limit]
///   retries;
/// - network failures may refund the budget to replay once ([canReplayOnce] /
///   [runReplay]); if the replay fails too, it doesn't loop again;
/// - a track Spotify rate-limits (see [isLicenseThrottled]) has a budget of
///   its own, [PlaybackRetry.throttleLimit], with much longer waits.
class PlaybackRetryController {
  bool _retryingTrack = false;
  int _retriesUsed = 0;
  bool _transientRetried = false;
  int _throttleRetriesUsed = 0;
  Completer<void>? _retryWait;

  final ValueNotifier<PlaybackRetry?> notifier = ValueNotifier(null);

  bool get _budgetExhausted => _retriesUsed >= PlaybackRetry.limit;

  /// Whether the budget may be refunded to replay the same track once.
  bool get canReplayOnce => !_transientRetried && !_retryingTrack;

  /// After a new manual play attempt or a successful start: fully resets the
  /// retry state.
  void resetAll() {
    _retryingTrack = false;
    _retriesUsed = 0;
    _transientRetried = false;
  }

  /// A new play attempt the user (or the queue moving on) asked for: also
  /// gives back the retries kept for Spotify's license rate limit.
  ///
  /// [resetAll] must not do that: it also runs when a load succeeds, and a
  /// rate limit only shows after the source is in place, so the player would
  /// reload the track forever.
  void resetForNewAttempt() {
    resetAll();
    _throttleRetriesUsed = 0;
  }

  /// After auto skipping to the next track or giving up on a replay: resets the
  /// count and the replay flag.
  void resetBudget() {
    _retriesUsed = 0;
    _transientRetried = false;
  }

  /// Updates the budget when a track starts ([isRetry] true while not replaying
  /// the same track means an auto skip to the next track).
  void onStartTrack({required bool isRetry}) {
    if (!isRetry) {
      resetForNewAttempt();
    } else if (!_retryingTrack) {
      resetBudget();
    }
  }

  /// Cancels the backoff currently being waited on.
  void cancel() {
    final wait = _retryWait;
    _retryWait = null;
    if (wait != null && !wait.isCompleted) wait.complete();
    notifier.value = null;
  }

  /// Runs one same-track replay (resets the budget and raises the
  /// `_retryingTrack` gate so a failed replay doesn't loop again).
  Future<void> runReplay(Future<void> Function() action) async {
    _retriesUsed = 0;
    _transientRetried = true;
    _retryingTrack = true;
    try {
      await action();
    } finally {
      _retryingTrack = false;
    }
  }

  /// If [error] is a retryable network failure and budget remains, waits with
  /// an increasing backoff in seconds; returns true if retrying should
  /// continue. A rate-limited license request waits the same way, on its own
  /// budget and with [PlaybackRetry.throttleDelay].
  Future<bool> waitForRetry(
    Object error, {
    required bool Function() isCurrentGeneration,
  }) async {
    final throttled = isLicenseThrottled(error);
    if (throttled) {
      if (_throttleRetriesUsed >= PlaybackRetry.throttleLimit) return false;
    } else if (!isConnectionFailure(error) || _budgetExhausted) {
      return false;
    }
    final attempt = throttled ? ++_throttleRetriesUsed : ++_retriesUsed;
    final delay = throttled
        ? PlaybackRetry.throttleDelay(attempt)
        : Duration(seconds: attempt);
    final wait = Completer<void>();
    _retryWait = wait;
    notifier.value = PlaybackRetry(attempt, delay, throttled: throttled);
    final timer = Timer(delay, () {
      if (!wait.isCompleted) wait.complete();
    });
    await wait.future;
    timer.cancel();
    if (!identical(_retryWait, wait)) return false;
    _retryWait = null;
    if (!isCurrentGeneration()) return false;
    notifier.value = PlaybackRetry(
      attempt,
      delay,
      waiting: false,
      throttled: throttled,
    );
    return true;
  }

  void dispose() {
    cancel();
    notifier.dispose();
  }
}
