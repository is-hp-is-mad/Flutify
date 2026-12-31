/// What to do about a song that the player ended too early.
enum EarlyEndAction {
  /// Seek the same player to where the sound stopped.
  seek,

  /// Load the song again, from where the sound stopped.
  reload,

  /// The song can't be kept playing: report it like any unplayable one.
  giveUp,
}

/// Tells a song that really finished from one the player only says has.
///
/// HarmonyOS's AVPlayer also reports `completed` when its source runs dry or
/// fails, and moves its own position to the end of the song as it does, so
/// neither can be trusted. Taken at face value, a song that stops after one
/// second starts over (repeat) or is followed by the next one right away.
///
/// What can be trusted is the time the player has been playing: a song can't
/// have got further than that from where it started. [endedTooEarly] compares
/// this upper bound with the length Spotify gives, so a stall or a late event
/// can only make an end look more genuine, never less.
class EarlyEndGuard {
  EarlyEndGuard({Stopwatch? watch}) : _watch = watch ?? Stopwatch();

  /// Files are a little longer or shorter than Spotify's metadata says.
  static const Duration tolerance = Duration(seconds: 10);

  /// Playing on for this long counts as recovered.
  static const Duration recovered = Duration(seconds: 10);

  /// How far the last seek jumps ahead, over a spot that can't be played.
  static const Duration jump = Duration(seconds: 3);

  final Stopwatch _watch;
  Duration _from = Duration.zero;
  int _attempts = 0;
  int _givenUp = 0;

  /// The furthest the current song can have got by now.
  Duration get furthest => _from + _watch.elapsed;

  /// Songs in a row, this one included, that [recover] gave up on.
  int get givenUp => _givenUp;

  /// A new song starts. [picked] is false when it follows one that was
  /// skipped as unplayable.
  void startSong({required bool picked}) {
    _attempts = 0;
    if (picked) _givenUp = 0;
    playFrom(Duration.zero);
  }

  /// The user moved to [position]: a new start, with all attempts back.
  void userSeek(Duration position) {
    _attempts = 0;
    playFrom(position);
  }

  /// Playback goes on from [position].
  void playFrom(Duration position) {
    _from = position;
    _watch.reset();
  }

  void setPlaying(bool playing) => playing ? _watch.start() : _watch.stop();

  /// Whether a song of [length] can't have finished yet.
  bool endedTooEarly(Duration length) =>
      length > Duration.zero && length - furthest > tolerance;

  /// The next thing to try after an early end, and from where. [heard] is the
  /// last position seen while playing, used when it is plausible.
  ///
  /// Attempts run out unless the song gets on in between, and never go back
  /// before the previous one, so this can't loop.
  ({EarlyEndAction action, Duration position}) recover(Duration heard) {
    if (_watch.elapsed >= recovered) {
      _attempts = 0;
      _givenUp = 0;
    }
    final position = heard > _from && heard < furthest ? heard : furthest;
    final next = switch (++_attempts) {
      1 => (action: EarlyEndAction.seek, position: position),
      2 => (action: EarlyEndAction.reload, position: position),
      3 => (action: EarlyEndAction.seek, position: position + jump),
      _ => (action: EarlyEndAction.giveUp, position: position),
    };
    if (next.action == EarlyEndAction.giveUp) {
      _attempts = 0;
      _givenUp++;
    }
    playFrom(next.position);
    return next;
  }
}
