import 'package:flutify_app/services/playback/early_end_guard.dart';
import 'package:flutter_test/flutter_test.dart';

/// A stopwatch that only moves when told to.
class _ManualWatch implements Stopwatch {
  Duration _elapsed = Duration.zero;

  void pass(Duration time) {
    if (isRunning) _elapsed += time;
  }

  @override
  bool isRunning = false;
  @override
  Duration get elapsed => _elapsed;
  @override
  int get elapsedMicroseconds => _elapsed.inMicroseconds;
  @override
  int get elapsedMilliseconds => _elapsed.inMilliseconds;
  @override
  int get elapsedTicks => _elapsed.inMicroseconds;
  @override
  int get frequency => Duration.microsecondsPerSecond;
  @override
  void reset() => _elapsed = Duration.zero;
  @override
  void start() => isRunning = true;
  @override
  void stop() => isRunning = false;
}

void main() {
  const length = Duration(minutes: 3);
  late _ManualWatch watch;
  late EarlyEndGuard guard;

  Duration s(num seconds) => Duration(milliseconds: (seconds * 1000).round());

  setUp(() {
    watch = _ManualWatch();
    guard = EarlyEndGuard(watch: watch)..startSong(picked: true);
  });

  void play(Duration time) {
    guard.setPlaying(true);
    watch.pass(time);
    guard.setPlaying(false);
  }

  test('an end after one second is too early, one near the end is not', () {
    play(s(1));
    expect(guard.endedTooEarly(length), isTrue);

    play(s(171));
    expect(guard.endedTooEarly(length), isFalse);
  });

  test('time spent paused does not count as played', () {
    play(s(1));
    watch.pass(length);

    expect(guard.furthest, s(1));
    expect(guard.endedTooEarly(length), isTrue);
  });

  test('a song started near its end may finish soon', () {
    guard
      ..playFrom(s(175))
      ..setPlaying(true);
    watch.pass(s(4));

    expect(guard.endedTooEarly(length), isFalse);
  });

  test('without a known length every end counts', () {
    expect(guard.endedTooEarly(Duration.zero), isFalse);
  });

  test('seek, reload, jump ahead, then give up', () {
    play(s(1));
    var next = guard.recover(s(0.9));
    expect(next.action, EarlyEndAction.seek);
    expect(next.position, s(0.9));

    play(s(0.2));
    next = guard.recover(s(1));
    expect(next.action, EarlyEndAction.reload);
    expect(next.position, s(1));

    next = guard.recover(s(1));
    expect(next.action, EarlyEndAction.seek);
    expect(next.position, s(1) + EarlyEndGuard.jump);

    next = guard.recover(s(1));
    expect(next.action, EarlyEndAction.giveUp);
    expect(guard.givenUp, 1);
  });

  test('a position further than the song can have got is not used', () {
    play(s(1));

    // What AVPlayer reports once it says "completed"
    expect(guard.recover(length).position, s(1));
  });

  test('playing on gives the attempts back', () {
    play(s(1));
    guard.recover(s(1));
    play(s(30));

    expect(guard.recover(s(30)).action, EarlyEndAction.seek);
  });

  test('songs given up on are counted until one plays or is picked', () {
    void giveUp() {
      while (guard.recover(Duration.zero).action != EarlyEndAction.giveUp) {}
    }

    giveUp();
    guard.startSong(picked: false);
    giveUp();
    expect(guard.givenUp, 2);

    guard.startSong(picked: false);
    play(s(20));
    guard.recover(s(20));
    expect(guard.givenUp, 0);

    giveUp();
    guard.startSong(picked: true);
    expect(guard.givenUp, 0);
  });
}
