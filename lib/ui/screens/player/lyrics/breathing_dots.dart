import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../../theme/flutify_tokens.dart';
import 'apple_music_motion.dart';

/// Three breathing dots for instrumental sections (intro / interlude), Apple
/// Music style.
///
/// - The three dots slowly grow and shrink in sync, as if breathing;
/// - They start semi-transparent and turn solid white one by one from left to
///   right as the section progresses;
/// - At the very end of the section they grow, then shrink until they vanish,
///   just as the next lyric line comes in.
///
/// The position stream ticks about every 200ms, so this extrapolates per frame
/// between ticks to keep the animation smooth; when the position hasn't
/// advanced for more than [_staleAfter] (paused / buffering) the dots hold
/// still and stop breathing.
class BreathingDots extends StatefulWidget {
  /// Playback position.
  final ValueListenable<Duration> position;
  final bool isPlaying;

  /// Lead time added to the position (same as for lyric line changes), so the
  /// dots line up exactly with the next line's entrance.
  final int leadMs;

  /// Start and end of the section (milliseconds).
  final int startMs;
  final int endMs;

  /// Diameter of a single dot.
  final double dotSize;

  /// Scales from the center when the lyrics are centered, otherwise from the
  /// leading edge (same as lyric lines).
  final bool centered;

  /// When the next line is the right-hand voice of a duet
  /// (`LyricAlignment.end`), the dots align to and scale from the trailing
  /// edge.
  final bool alignEnd;
  final bool appleMusicStyle;

  const BreathingDots({
    super.key,
    required this.position,
    required this.isPlaying,
    required this.startMs,
    required this.endMs,
    required this.dotSize,
    this.leadMs = 0,
    this.centered = false,
    this.alignEnd = false,
    this.appleMusicStyle = false,
  });

  @override
  State<BreathingDots> createState() => _BreathingDotsState();
}

class _BreathingDotsState extends State<BreathingDots>
    with SingleTickerProviderStateMixin {
  /// Period of one breath (grow + shrink).
  static const double _breathPeriod = 2.8;

  /// Maximum duration of the closing "grow, then shrink and vanish".
  static const int _finaleMs = 900;

  late final Ticker _ticker = createTicker(_onTick);
  int _anchorMs = 0;
  Duration _sincePosition = Duration.zero;
  bool _reduceMotion = false;
  bool _tickerEnabled = false;

  /// Breath phase (seconds); only advances while playing, so it doesn't jump
  /// when resuming from pause.
  double _breath = 0;
  Duration _lastTick = Duration.zero;

  @override
  void initState() {
    super.initState();
    _anchorMs = _positionMs;
    widget.position.addListener(_onPosition);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = context.reduceMotion;
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant BreathingDots oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) {
      oldWidget.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
    }
    if (oldWidget.position != widget.position ||
        oldWidget.leadMs != widget.leadMs ||
        oldWidget.startMs != widget.startMs ||
        oldWidget.endMs != widget.endMs ||
        oldWidget.isPlaying != widget.isPlaying) {
      final pausing =
          widget.appleMusicStyle && oldWidget.isPlaying && !widget.isPlaying;
      _anchorMs = pausing ? _nowMs : _positionMs;
      _sincePosition = Duration.zero;
    }
    _syncTicker();
  }

  int get _positionMs => widget.position.value.inMilliseconds + widget.leadMs;

  void _onPosition() {
    setState(() {
      _anchorMs = _positionMs;
      _sincePosition = Duration.zero;
    });
  }

  void _syncTicker() {
    if (widget.isPlaying && !_reduceMotion && _tickerEnabled) {
      if (_ticker.isActive) return;
      _lastTick = Duration.zero;
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  void _onTick(Duration elapsed) {
    final delta = elapsed - _lastTick;
    _lastTick = elapsed;
    setState(() {
      _sincePosition += delta;
      _breath += delta.inMicroseconds / 1e6;
    });
  }

  int get _nowMs => _anchorMs + _sincePosition.inMilliseconds;

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = context.reduceMotion;
    if (widget.appleMusicStyle) return _appleDots(reduceMotion);
    final start = widget.startMs;
    final end = math.max(widget.endMs, start + 1);
    final now = _nowMs.clamp(start, end);
    final finale = math
        .min(_finaleMs, ((end - start) * 0.3).round())
        .clamp(1, _finaleMs);
    final fillEnd = end - finale;

    // Light up in turn: split the total progress into thirds, and each dot goes
    // from semi-transparent to solid white within its own third
    final fill = fillEnd <= start
        ? 1.0
        : ((now - start) / (fillEnd - start)).clamp(0.0, 1.0);

    // Breathing: rises and falls slowly between 0.82 and 1.0 (cosine, starting
    // at the minimum so the first frame doesn't jump)
    final breathe = reduceMotion
        ? 1.0
        : 0.91 - 0.09 * math.cos(2 * math.pi * _breath / _breathPeriod);

    var scale = breathe;
    var fade = 1.0;
    if (!reduceMotion && now > fillEnd) {
      // Finale: grow to 1.3 over the first 40%, then shrink to 0 and fade out
      // over the remaining 60%
      final k = (now - fillEnd) / finale;
      if (k < 0.4) {
        scale = lerpDouble(
          breathe,
          1.3,
          Curves.easeOutCubic.transform(k / 0.4),
        )!;
      } else {
        final out = Curves.easeInCubic.transform(
          ((k - 0.4) / 0.6).clamp(0.0, 1.0),
        );
        scale = 1.3 * (1 - out);
        fade = 1 - out;
      }
    }

    final d = widget.dotSize;
    return SizedBox(
      // Leave room to grow to 1.3x, so the finale doesn't push into neighboring
      // content
      height: d * 1.4,
      child: Transform.scale(
        scale: scale,
        alignment: widget.centered
            ? Alignment.center
            : widget.alignEnd
            ? Alignment.centerRight
            : Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) SizedBox(width: d * 0.62),
              Container(
                width: d,
                height: d,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: const Color(0xFFFFFFFF).withValues(
                    alpha:
                        lerpDouble(0.32, 1.0, (fill * 3 - i).clamp(0.0, 1.0))! *
                        fade,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _appleDots(bool reduceMotion) {
    final frame = AppleMusicMotion.dots(
      _nowMs - widget.startMs,
      widget.endMs - widget.startMs,
      reduceMotion: reduceMotion,
    );
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final alignRight = widget.alignEnd ? !rtl : rtl;
    return Semantics(
      label: '•••',
      child: SizedBox(
        height: 14,
        child: Transform.scale(
          scale: frame.scale,
          alignment: widget.centered
              ? Alignment.center
              : alignRight
              ? Alignment.centerRight
              : Alignment.centerLeft,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < 3; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(
                      0xFFFFFFFF,
                    ).withValues(alpha: frame.opacity[i] * frame.fade),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
