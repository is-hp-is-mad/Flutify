import 'dart:math' as math;

/// How fast a line is sung, which keeps its particles close to the voice.
///
/// Particles come a moment before the voice and the text becomes solid a
/// moment after it. As plain amounts of time these would cover a whole line of
/// fast rap, so both are also limited in distance.
class ParticlePace {
  final List<({int startMs, int endMs, double width})> _words;

  /// [_words] follow one another in time; their widths are in em.
  ParticlePace(this._words);

  static const int _leadMs = 300;
  static const int _minLeadMs = 90;
  static const double _leadEm = .9;
  static const int _lagMs = 220;
  static const double _lagEm = .45;

  /// How long after its end a word is solid at the latest.
  static const int lagMs = _lagMs;

  /// When the voice is done with each of [words], which are in order.
  ///
  /// Some lyrics have words that go on after the next one has started; the
  /// voice has moved on by then. The last word of such a line can't be trusted
  /// either, and gets no longer than the longest one before it.
  static List<int> endsOf(List<({int startMs, int endMs})> words) {
    final ends = [for (final word in words) word.endMs];
    var overlaps = 0;
    var longest = 0;
    for (var i = 0; i + 1 < words.length; i++) {
      final (:startMs, :endMs) = words[i];
      final nextMs = words[i + 1].startMs;
      if (nextMs > startMs && nextMs < endMs) {
        ends[i] = nextMs;
        overlaps++;
      }
      longest = math.max(longest, ends[i] - startMs);
    }
    if (overlaps * 2 > words.length) {
      ends.last = math.min(ends.last, words.last.startMs + longest);
    }
    return ends;
  }

  /// How far the voice has come at [ms], in em.
  double _sungAt(double ms) {
    var sung = 0.0;
    for (final (:startMs, :endMs, :width) in _words) {
      if (ms <= startMs) break;
      sung += ms >= endMs ? width : width * (ms - startMs) / (endMs - startMs);
    }
    return sung;
  }

  /// When the voice was [em] behind where it is at [ms], but at most [limit]
  /// milliseconds before that.
  double _before(int ms, double em, double limit) {
    final target = _sungAt(ms.toDouble()) - em;
    var low = ms - limit;
    if (_sungAt(low) >= target) return low;
    var high = ms.toDouble();
    for (var i = 0; i < 9; i++) {
      final middle = (low + high) / 2;
      if (_sungAt(middle) < target) {
        low = middle;
      } else {
        high = middle;
      }
    }
    return high;
  }

  /// The time up to which the text is solid at [ms]. It catches up with the
  /// voice towards the end of the line, which is finished when the next one
  /// takes over.
  int textMs(int ms) {
    if (_words.isEmpty) return ms;
    final share = ((_words.last.endMs - ms) / (2 * _lagMs)).clamp(0.0, 1.0);
    return share <= 0
        ? ms
        : _before(ms, _lagEm * share, _lagMs * share).round();
  }

  /// How long before the voice is there, at [ms], particles start to gather.
  double leadMs(int ms) => (ms - _before(ms, _leadEm, _leadMs + .0)).clamp(
    _minLeadMs + .0,
    _leadMs + .0,
  );
}
