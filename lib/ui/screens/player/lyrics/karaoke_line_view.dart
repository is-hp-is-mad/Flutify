import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../../../../core/debug_toggles.dart';
import '../../../../core/theme/flutify_tokens.dart';
import '../../../../models/lyrics.dart';
import 'apple_music_motion.dart';

/// Apple Music 7.0 (`C4011x` & `FullWidthAlphaGradientFlexboxLayout`)
/// high-performance syllable/word karaoke lyric row.
///
/// Key rendering & performance guarantees:
/// - **Single offscreen `saveLayer` per active line ONLY** (zero per-word
///   `ShaderMask`; inactive & browsing lines paint directly with ZERO
///   `saveLayer`!).
/// - **Zero relayout per frame**: `30dp` feathered `dstIn` horizontal sweep,
///   `-2.0dp` `SpringSimulation(m:1, k:25, c:9.3)` upward float (with CJK
///   per-char stagger), and sustained-word (`>=1000ms & <=7 chars`) baseline
///   glow + symmetric kerning all happen in `RenderBox.paint`.
/// - **Duet alignment (`85%` width)** & **collapsible background vocals
///   (`x-bg`, `height = 0` when inactive)** with reflow callback to keep
///   `LyricsView`'s scroll anchor rock-solid.
class KaraokeLineView extends StatefulWidget {
  final LyricLine line;
  final ValueListenable<Duration> position;
  final int leadMs;

  /// Optional shared high-resolution playback clock (in track ms + leadMs)
  /// owned by [LyricsView] so newly activated lines start in exact 0ms
  /// lockstep with line scroll deadlines between periodic position ticks.
  final int Function()? clockMs;
  final bool isPlaying;
  final bool isActive;
  final bool isBrowsing;
  final bool unsynced;
  final double fontSize;
  final bool centered;
  final String? translation;
  final double translationProgress;
  final bool showPronunciation;
  final double pronunciationProgress;
  final VoidCallback? onTap;
  final MouseCursor cursor;
  final VoidCallback? onBackgroundReflow;

  const KaraokeLineView({
    super.key,
    required this.line,
    required this.position,
    this.leadMs = 0,
    this.clockMs,
    required this.isPlaying,
    required this.isActive,
    this.isBrowsing = false,
    this.unsynced = false,
    this.fontSize = 30,
    this.centered = false,
    this.translation,
    this.translationProgress = 1,
    this.showPronunciation = false,
    this.pronunciationProgress = 1,
    this.onTap,
    this.cursor = MouseCursor.defer,
    this.onBackgroundReflow,
  });

  /// 测试用：强调字光晕段落累计重排次数（见 `_RenderKaraokeWrap._glowLevels`）。
  @visibleForTesting
  static int get debugGlowLayoutCount =>
      _RenderKaraokeWrap.debugGlowLayoutCount;

  @override
  State<KaraokeLineView> createState() => _KaraokeLineViewState();
}

class _KaraokeLineViewState extends State<KaraokeLineView>
    with TickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_onTick);
  late final AnimationController _focusAnim = AnimationController(
    vsync: this,
    duration: AppleMusicMotion.activateDuration,
    value: 1,
  )..addListener(_onAnimChanged);
  late final AnimationController _browseAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 0,
  )..addListener(_onAnimChanged);
  late final AnimationController _bgExpand = AnimationController(
    vsync: this,
    duration: AppleMusicMotion.bgExpandDuration,
    value: 0,
  )..addListener(_onBgExpandTick);
  late final AnimationController _pressAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
    reverseDuration: const Duration(milliseconds: 220),
    value: 0,
  );

  final ValueNotifier<int> _paintEpoch = ValueNotifier<int>(0);
  final _KaraokePhysicsState _mainPhysics = _KaraokePhysicsState();
  final _KaraokePhysicsState _bgPhysics = _KaraokePhysicsState();

  bool _reduceMotion = false;
  bool _powerSaving = false;
  bool _tickerEnabled = true;
  bool _lineMotionOff = false;
  bool _hovered = false;

  // Focus scale & alpha transition state.
  bool _isActivating = false;
  double _scaleFrom = AppleMusicMotion.inactiveScale;
  double _scaleTo = AppleMusicMotion.inactiveScale;
  double _alphaFrom = AppleMusicMotion.inactiveAlpha;
  double _alphaTo = AppleMusicMotion.inactiveAlpha;

  // Smooth extrapolated clock for 60/120Hz karaoke sweep.
  int _anchorMs = 0;
  int _sinceAnchorUs = 0;
  int _leadHoldUs = 0;
  Duration _lastTickElapsed = Duration.zero;
  double _clockSec = 0;

  bool get _shouldExpandBg =>
      widget.line.hasBackgroundVocals &&
      (widget.isActive || widget.isBrowsing || widget.unsynced);

  int get _rawPositionMs =>
      widget.position.value.inMilliseconds + widget.leadMs;

  int get _syncedPositionMs => widget.clockMs?.call() ?? _rawPositionMs;

  int get _nowMs => _anchorMs + ((_sinceAnchorUs + _leadHoldUs) ~/ 1000);

  int get _effectiveEndMs {
    var end = widget.line.endTimeMs ?? widget.line.startTimeMs;
    for (final w in widget.line.wordTimings) {
      if (w.endTimeMs > end) end = w.endTimeMs;
    }
    for (final w in widget.line.backgroundWords) {
      if (w.endTimeMs > end) end = w.endTimeMs;
    }
    return end;
  }

  @override
  void initState() {
    super.initState();
    _anchorMs = _syncedPositionMs;
    _isActivating = widget.isActive;
    final initScale = widget.isActive || widget.unsynced
        ? AppleMusicMotion.activeScale
        : AppleMusicMotion.inactiveScale;
    final initAlpha = widget.isActive || widget.unsynced
        ? AppleMusicMotion.activeAlpha
        : widget.isBrowsing
        ? AppleMusicMotion.browsingInactiveAlpha
        : AppleMusicMotion.inactiveAlpha;
    _scaleFrom = _scaleTo = initScale;
    _alphaFrom = _alphaTo = initAlpha;
    _browseAnim.value = widget.isBrowsing ? 1.0 : 0.0;
    _bgExpand.value = _shouldExpandBg ? 1.0 : 0.0;
    widget.position.addListener(_onPosition);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = context.reduceMotion;
    _powerSaving = context.tokens.powerSaving;
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _lineMotionOff = DebugToggles.of(
      context,
    ).isOff(DebugToggle.lyricsLineMotion);
    if (_reduceMotion || _lineMotionOff) {
      _focusAnim.value = 1;
      _browseAnim.value = widget.isBrowsing ? 1.0 : 0.0;
      _bgExpand.value = _shouldExpandBg ? 1.0 : 0.0;
      _mainPhysics.snapToRest();
      _bgPhysics.snapToRest();
    }
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant KaraokeLineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.position != widget.position) {
      oldWidget.position.removeListener(_onPosition);
      widget.position.addListener(_onPosition);
      _anchorMs = _syncedPositionMs;
      _sinceAnchorUs = 0;
      _leadHoldUs = 0;
    }
    if (oldWidget.line != widget.line) {
      _mainPhysics.reset();
      _bgPhysics.reset();
    }
    if (oldWidget.isPlaying != widget.isPlaying) {
      _anchorMs = widget.isPlaying ? _syncedPositionMs : _nowMs;
      _sinceAnchorUs = 0;
      _leadHoldUs = 0;
    }

    final instant = _reduceMotion || _lineMotionOff;
    if (oldWidget.isActive != widget.isActive ||
        oldWidget.unsynced != widget.unsynced) {
      if (widget.isActive && widget.isPlaying && widget.clockMs != null) {
        _anchorMs = widget.clockMs!();
        _sinceAnchorUs = 0;
        _leadHoldUs = 0;
      }
      final curScale = oldWidget.unsynced
          ? AppleMusicMotion.activeScale
          : _currentScale;
      final curAlpha = oldWidget.unsynced
          ? AppleMusicMotion.activeAlpha
          : _currentLineAlpha;
      _scaleFrom = curScale;
      _alphaFrom = curAlpha;
      if (widget.isActive || widget.unsynced) {
        _isActivating = true;
        _scaleTo = AppleMusicMotion.activeScale;
        _alphaTo = AppleMusicMotion.activeAlpha;
        _focusAnim.duration = AppleMusicMotion.activateDuration;
      } else {
        _isActivating = false;
        _scaleTo = AppleMusicMotion.inactiveScale;
        _alphaTo = _inactiveTargetAlpha;
        _focusAnim.duration = AppleMusicMotion.deactivateDuration;
      }
      if (instant) {
        _focusAnim.value = 1.0;
        _mainPhysics.snapToRest();
        _bgPhysics.snapToRest();
      } else {
        _focusAnim.forward(from: 0.0);
      }
    }

    if (oldWidget.isBrowsing != widget.isBrowsing) {
      final targetBrowse = widget.isBrowsing ? 1.0 : 0.0;
      if (!widget.isActive && !widget.unsynced) {
        _alphaTo = _inactiveTargetAlpha;
      }
      if (instant) {
        _browseAnim.value = targetBrowse;
      } else {
        _browseAnim.animateTo(
          targetBrowse,
          duration: const Duration(milliseconds: 260),
          curve: AppleMusicMotion.focusCurve,
        );
      }
    }

    final targetBg = _shouldExpandBg ? 1.0 : 0.0;
    if ((_bgExpand.value - targetBg).abs() > 0.001 ||
        (_bgExpand.isAnimating &&
            ((targetBg == 1.0 && _bgExpand.status == AnimationStatus.reverse) ||
                (targetBg == 0.0 &&
                    _bgExpand.status == AnimationStatus.forward)))) {
      if (instant) {
        _bgExpand.value = targetBg;
        widget.onBackgroundReflow?.call();
      } else {
        _bgExpand.animateTo(
          targetBg,
          duration: AppleMusicMotion.bgExpandDuration,
          curve: AppleMusicMotion.moveCurve,
        );
      }
    }

    _syncTicker();
    _paintEpoch.value++;
  }

  double get _inactiveTargetAlpha => widget.isBrowsing
      ? AppleMusicMotion.browsingInactiveAlpha
      : AppleMusicMotion.inactiveAlpha;

  double get _currentScale {
    if (widget.unsynced) return AppleMusicMotion.activeScale;
    final durMs = (_focusAnim.duration?.inMilliseconds ?? 650).toDouble();
    final elapsedMs = _focusAnim.value * durMs;
    final t = _isActivating
        ? AppleMusicMotion.activateScaleProgress(elapsedMs)
        : AppleMusicMotion.deactivateScaleProgress(elapsedMs);
    return ui.lerpDouble(_scaleFrom, _scaleTo, t)!;
  }

  double get _currentLineAlpha {
    if (widget.unsynced) return AppleMusicMotion.activeAlpha;
    final durMs = (_focusAnim.duration?.inMilliseconds ?? 650).toDouble();
    final elapsedMs = _focusAnim.value * durMs;
    final inactiveTarget = ui.lerpDouble(
      AppleMusicMotion.inactiveAlpha,
      AppleMusicMotion.browsingInactiveAlpha,
      AppleMusicMotion.focusCurve.transform(_browseAnim.value),
    )!;
    if (_focusAnim.value >= 1.0) {
      return _isActivating ? _alphaTo : inactiveTarget;
    }
    final t = _isActivating
        ? AppleMusicMotion.activateAlphaProgress(elapsedMs)
        : AppleMusicMotion.deactivateAlphaProgress(elapsedMs);
    final to = _isActivating ? _alphaTo : inactiveTarget;
    return ui.lerpDouble(_alphaFrom, to, t)!;
  }

  /// Normalized `[0, 1]` exit catch-up progress over `250ms` after leaving
  /// active state so any trailing unswept letters swiftly finish sweeping
  /// right as the deactivate alpha fade begins (`delay 250ms`).
  double get _exitCatchUpProgress {
    if (_isActivating || widget.unsynced || !_focusAnim.isAnimating) return 0;
    final elapsedMs =
        _focusAnim.value * AppleMusicMotion.deactivateDuration.inMilliseconds;
    return (elapsedMs / AppleMusicMotion.exitCatchUpMs).clamp(0.0, 1.0);
  }

  bool get _needsSweepLayer {
    if (widget.unsynced || _reduceMotion) return false;
    if (widget.isActive) return true;
    // Keep sweep layer alive while fading out during deactivate window.
    return !_isActivating && _focusAnim.isAnimating;
  }

  bool get _needsTicker {
    if (!_tickerEnabled || _reduceMotion || widget.unsynced) return false;
    if (widget.isActive && widget.isPlaying) {
      // Stop ticking automatically once well past the line's final word +
      // clearance & spring settle window so idle/test states settle cleanly.
      final pastTail = _nowMs > _effectiveEndMs + 1600;
      if (!pastTail) return true;
    }
    if (_focusAnim.isAnimating && !_isActivating) return true;
    if (_mainPhysics.hasActiveMotion || _bgPhysics.hasActiveMotion) return true;
    return false;
  }

  void _syncTicker() {
    if (_needsTicker) {
      if (_ticker.isActive) return;
      _lastTickElapsed = Duration.zero;
      _ticker.start();
    } else {
      _ticker.stop();
    }
  }

  void _onPosition() {
    final posMs = _rawPositionMs;
    if (widget.isPlaying) {
      final extrapolated = _nowMs;
      final drift = posMs - extrapolated;
      // Snap on seek (> 220ms). For small negative drift where frame
      // extrapolation ran slightly ahead of audio, absorb the lead smoothly at
      // 0.5x rate instead of ignoring it forever (which caused highlights to
      // finish early) or visibly snapping backward.
      if (drift < -220 || drift > 220) {
        _anchorMs = posMs;
        _sinceAnchorUs = 0;
        _leadHoldUs = 0;
        if (drift < -220) {
          _mainPhysics.snapToRest();
          _bgPhysics.snapToRest();
        }
      } else if (drift >= 0) {
        _anchorMs = posMs;
        _sinceAnchorUs = 0;
        _leadHoldUs = 0;
      } else {
        _anchorMs = posMs;
        _sinceAnchorUs = 0;
        _leadHoldUs = math.min(-drift * 1000, 120000);
      }
    } else {
      _anchorMs = posMs;
      _sinceAnchorUs = 0;
      _leadHoldUs = 0;
    }
    _syncTicker();
    // 只有带扫光层的行（激活中 / 刚退出激活的收尾）按播放位置作画；其余行的平铺绘制
    // 与播放位置无关（弹簧动画由自身 ticker 驱动），位置更新时不必重绘，
    // 否则每次位置回调都会让屏幕上所有可见行重绘一遍。
    if (_needsSweepLayer) _paintEpoch.value++;
  }

  void _onTick(Duration elapsed) {
    final delta = elapsed - _lastTickElapsed;
    _lastTickElapsed = elapsed;
    final deltaUs = delta.inMicroseconds;
    final dtSec = deltaUs / 1e6;
    _clockSec += dtSec;
    if (widget.isPlaying) {
      _sinceAnchorUs += deltaUs;
      if (_leadHoldUs > 0) {
        _leadHoldUs = math.max(0, _leadHoldUs - (deltaUs >> 1));
      }
    }
    _paintEpoch.value++;
    if (!_needsTicker) {
      _ticker.stop();
    }
  }

  void _onAnimChanged() {
    if (!mounted) return;
    _paintEpoch.value++;
    setState(() {});
    _syncTicker();
  }

  void _onBgExpandTick() {
    if (!mounted) return;
    widget.onBackgroundReflow?.call();
    setState(() {});
  }

  @override
  void dispose() {
    widget.position.removeListener(_onPosition);
    _ticker.dispose();
    _focusAnim.dispose();
    _browseAnim.dispose();
    _bgExpand.dispose();
    _pressAnim.dispose();
    _paintEpoch.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final line = widget.line;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final isEndAligned = !widget.centered && line.alignment == LyricAlignment.end;
    final isDuetConstrained =
        !widget.centered &&
        (line.alignment == LyricAlignment.start ||
            line.alignment == LyricAlignment.end);
    final textAlign = widget.centered
        ? TextAlign.center
        : isEndAligned
        ? TextAlign.end
        : TextAlign.start;
    final crossAxis = widget.centered
        ? CrossAxisAlignment.center
        : isEndAligned
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    final scalePivot = widget.centered
        ? Alignment.center
        : isEndAligned
        ? (rtl ? Alignment.bottomLeft : Alignment.bottomRight)
        : (rtl ? Alignment.bottomRight : Alignment.bottomLeft);

    final baseTextStyle = DefaultTextStyle.of(context).style;
    final mainStyle = baseTextStyle.copyWith(
      fontSize: widget.fontSize,
      fontWeight: FontWeight.w700,
      color: Colors.white,
      letterSpacing: widget.fontSize >= 28 ? -0.35 : -0.2,
      height: 1.24,
      leadingDistribution: TextLeadingDistribution.even,
    );
    final rubyStyle = baseTextStyle.copyWith(
      fontSize: widget.fontSize * 0.52,
      fontWeight: FontWeight.w600,
      color: Colors.white,
      letterSpacing: 0.05,
      height: 1.18,
      leadingDistribution: TextLeadingDistribution.even,
    );

    final hasWordRuby = line.wordTimings.any(
      (w) => w.pronunciation.trim().isNotEmpty,
    );
    final linePron = (!hasWordRuby && widget.showPronunciation)
        ? line.pronunciation.trim()
        : '';
    final pronProg = linePron.isNotEmpty
        ? widget.pronunciationProgress.clamp(0.0, 1.0)
        : 0.0;

    final trans = widget.translation?.trim() ?? '';
    final transProg = trans.isNotEmpty
        ? widget.translationProgress.clamp(0.0, 1.0)
        : 0.0;

    final lineAlpha = _currentLineAlpha;
    final inactiveAlpha = ui.lerpDouble(
      AppleMusicMotion.inactiveAlpha,
      AppleMusicMotion.browsingInactiveAlpha,
      AppleMusicMotion.focusCurve.transform(_browseAnim.value),
    )!;
    final activePeakAlpha = widget.isActive
        ? AppleMusicMotion.activeAlpha
        : lineAlpha;
    final bgPeakAlpha = widget.isActive
        ? AppleMusicMotion.bgVocalActiveAlpha
        : ui.lerpDouble(
            AppleMusicMotion.inactiveAlpha,
            AppleMusicMotion.bgVocalActiveAlpha,
            ((lineAlpha - AppleMusicMotion.inactiveAlpha) /
                    (AppleMusicMotion.activeAlpha -
                        AppleMusicMotion.inactiveAlpha))
                .clamp(0.0, 1.0),
          )!;

    final allowEmphasis =
        !_powerSaving && !_reduceMotion && widget.fontSize >= 26.0;

    Widget buildBgVocals() {
      final bgFontSize = widget.fontSize * 0.65;
      final bgStyle = baseTextStyle.copyWith(
        fontSize: bgFontSize,
        fontWeight: FontWeight.w600,
        color: Colors.white,
        letterSpacing: -0.15,
        height: 1.25,
        leadingDistribution: TextLeadingDistribution.even,
      );
      final bgRubyStyle = baseTextStyle.copyWith(
        fontSize: bgFontSize * 0.62,
        fontWeight: FontWeight.w600,
        color: Colors.white,
        height: 1.18,
        leadingDistribution: TextLeadingDistribution.even,
      );
      final bgHasWordTimings = line.backgroundWords.isNotEmpty;
      final bgPron =
          (widget.showPronunciation &&
              !line.backgroundWords.any(
                (w) => w.pronunciation.trim().isNotEmpty,
              ))
          ? line.backgroundPronunciation.trim()
          : '';
      final bgTrans = (transProg > 0 && line.backgroundTranslation.trim().isNotEmpty)
          ? line.backgroundTranslation.trim()
          : '';

      return Padding(
        padding: EdgeInsets.only(top: widget.fontSize * 0.65),
        child: Column(
          crossAxisAlignment: crossAxis,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (bgHasWordTimings)
              _KaraokeWrap(
                words: line.backgroundWords,
                textStyle: bgStyle,
                rubyStyle: bgRubyStyle,
                textAlign: textAlign,
                showRuby:
                    widget.showPronunciation ||
                    widget.pronunciationProgress > 0.0,
                rubyProgress: widget.pronunciationProgress,
                useSweepLayer: _needsSweepLayer,
                isActive: widget.isActive,
                isBackground: true,
                allowEmphasis: false,
                reduceMotion: _reduceMotion,
                flatAlpha: widget.isActive || widget.isBrowsing || widget.unsynced
                    ? AppleMusicMotion.bgVocalActiveAlpha
                    : AppleMusicMotion.inactiveAlpha,
                peakAlpha: bgPeakAlpha,
                unsungAlpha: widget.isActive
                    ? AppleMusicMotion.inactiveAlpha
                    : inactiveAlpha.clamp(
                        AppleMusicMotion.inactiveAlpha,
                        AppleMusicMotion.bgVocalActiveAlpha,
                      ),
                exitCatchUp: _exitCatchUpProgress,
                nowMsGetter: () => _nowMs,
                clockSecGetter: () => _clockSec,
                physics: _bgPhysics,
                repaint: _paintEpoch,
              )
            else
              Text(
                line.backgroundText.trim(),
                textAlign: textAlign,
                style: bgStyle.copyWith(
                  color: Colors.white.withValues(alpha: bgPeakAlpha),
                ),
              ),
            if (bgPron.isNotEmpty && widget.pronunciationProgress > 0)
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: Text(
                  bgPron,
                  textAlign: textAlign,
                  style: bgRubyStyle.copyWith(
                    color: Colors.white.withValues(
                      alpha: bgPeakAlpha * 0.85 * widget.pronunciationProgress,
                    ),
                  ),
                ),
              ),
            if (bgTrans.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  bgTrans,
                  textAlign: textAlign,
                  style: bgRubyStyle.copyWith(
                    color: Colors.white.withValues(
                      alpha: bgPeakAlpha * 0.72 * transProg,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    Widget content = Column(
      crossAxisAlignment: crossAxis,
      mainAxisSize: MainAxisSize.min,
      children: [
        _KaraokeWrap(
          words: line.wordTimings,
          textStyle: mainStyle,
          rubyStyle: rubyStyle,
          textAlign: textAlign,
          showRuby:
              hasWordRuby &&
              (widget.showPronunciation || widget.pronunciationProgress > 0.0),
          rubyProgress: widget.pronunciationProgress,
          useSweepLayer: _needsSweepLayer,
          isActive: widget.isActive,
          isBackground: false,
          allowEmphasis: allowEmphasis,
          reduceMotion: _reduceMotion,
          flatAlpha: lineAlpha,
          peakAlpha: activePeakAlpha,
          unsungAlpha: widget.isActive
              ? AppleMusicMotion.inactiveAlpha
              : inactiveAlpha,
          exitCatchUp: _exitCatchUpProgress,
          nowMsGetter: () => _nowMs,
          clockSecGetter: () => _clockSec,
          physics: _mainPhysics,
          repaint: _paintEpoch,
        ),
        if (pronProg > 0)
          Align(
            alignment: widget.centered
                ? Alignment.topCenter
                : isEndAligned
                ? AlignmentDirectional.topEnd
                : AlignmentDirectional.topStart,
            heightFactor: pronProg,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                linePron,
                textAlign: textAlign,
                style: TextStyle(
                  fontSize: widget.fontSize * 0.59,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(
                    alpha: lineAlpha * 0.88 * pronProg,
                  ),
                  letterSpacing: 0.0,
                  height: 1.24,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
          ),
        if (line.hasBackgroundVocals && _bgExpand.value > 0)
          ClipRect(
            child: Align(
              alignment: widget.centered
                  ? Alignment.topCenter
                  : isEndAligned
                  ? AlignmentDirectional.topEnd
                  : AlignmentDirectional.topStart,
              heightFactor: _bgExpand.value.clamp(0.0, 1.0),
              child: buildBgVocals(),
            ),
          ),
        if (transProg > 0)
          Align(
            alignment: widget.centered
                ? Alignment.topCenter
                : isEndAligned
                ? AlignmentDirectional.topEnd
                : AlignmentDirectional.topStart,
            heightFactor: transProg,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                trans,
                textAlign: textAlign,
                style: TextStyle(
                  fontSize: widget.fontSize * 0.59,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFE6ECF5).withValues(
                    alpha:
                        ui.lerpDouble(
                          0.28,
                          0.62,
                          ((lineAlpha - AppleMusicMotion.inactiveAlpha) /
                                  (AppleMusicMotion.activeAlpha -
                                      AppleMusicMotion.inactiveAlpha))
                              .clamp(0.0, 1.0),
                        )! *
                        transProg,
                  ),
                  letterSpacing: -0.1,
                  height: 1.26,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
          ),
      ],
    );

    if (isDuetConstrained) {
      content = Align(
        alignment: isEndAligned
            ? AlignmentDirectional.centerEnd
            : AlignmentDirectional.centerStart,
        child: FractionallySizedBox(
          widthFactor: AppleMusicMotion.duetMaxWidthFactor,
          child: content,
        ),
      );
    } else {
      content = SizedBox(width: double.infinity, child: content);
    }

    return Semantics(
      label: line.words,
      container: true,
      child: MouseRegion(
        cursor: widget.onTap == null ? MouseCursor.defer : widget.cursor,
        onEnter: widget.onTap == null
            ? null
            : (_) => setState(() => _hovered = true),
        onExit: widget.onTap == null
            ? null
            : (_) => setState(() => _hovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          onTapDown: widget.onTap == null
              ? null
              : (_) => _pressAnim.forward(),
          onTapUp: widget.onTap == null ? null : (_) => _pressAnim.reverse(),
          onTapCancel: widget.onTap == null ? null : () => _pressAnim.reverse(),
          child: Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 30),
            child: AnimatedBuilder(
              animation: _pressAnim,
              builder: (context, child) => CustomPaint(
                painter: _LyricRipplePainter(
                  pressProgress: _pressAnim.value,
                  hovered: _hovered,
                ),
                child: child,
              ),
              child: Transform.scale(
                scale: _currentScale,
                alignment: scalePivot,
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Rounded `16dp` `#14FFFFFF` press/tap highlight outset comfortably around the
/// line's text bounds so glyphs never touch the highlight edges while keeping
/// the line's anchor geometry unchanged.
class _LyricRipplePainter extends CustomPainter {
  final double pressProgress;
  final bool hovered;

  const _LyricRipplePainter({
    required this.pressProgress,
    required this.hovered,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final alpha = math.max(
      pressProgress * (0x14 / 255.0),
      hovered ? 0.04 : 0.0,
    );
    if (alpha <= 0.001 || size.isEmpty) return;
    final rect = Rect.fromLTRB(
      -12,
      -6,
      size.width + 12,
      size.height + 8,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(16)),
      Paint()..color = Colors.white.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_LyricRipplePainter oldDelegate) =>
      oldDelegate.pressProgress != pressProgress ||
      oldDelegate.hovered != hovered;
}

/// Persistent per-line spring simulation state kept across rebuilds so lift
/// springs never reset mid-flight when parent widgets rebuild.
class _KaraokePhysicsState {
  final List<_LiftSpring> _springs = [];
  bool _hasActiveMotion = false;

  bool get hasActiveMotion => _hasActiveMotion;

  void ensureCount(int count) {
    while (_springs.length < count) {
      _springs.add(_LiftSpring());
    }
    if (_springs.length > count) {
      _springs.length = count;
    }
  }

  double sampleLift(
    int index, {
    required bool shouldLift,
    required double clockSec,
    required bool reduceMotion,
  }) {
    final s = _springs[index];
    if (reduceMotion) {
      s.currentY = 0;
      s.velocity = 0;
      s.targetY = 0;
      s.sim = null;
      s.settled = true;
      return 0;
    }
    final desired = shouldLift ? AppleMusicMotion.syllableLiftDp : 0.0;
    if (desired != s.targetY) {
      s.targetY = desired;
      s.startClockSec = clockSec;
      s.sim = SpringSimulation(
        AppleMusicMotion.syllableSpring,
        s.currentY,
        desired,
        s.velocity,
      );
      s.settled = false;
    }
    if (!s.settled && s.sim != null) {
      final dt = (clockSec - s.startClockSec).clamp(0.0, 10.0);
      s.currentY = s.sim!.x(dt);
      s.velocity = s.sim!.dx(dt);
      if (s.sim!.isDone(dt) ||
          ((s.currentY - s.targetY).abs() < 0.01 && s.velocity.abs() < 0.05)) {
        s.currentY = s.targetY;
        s.velocity = 0;
        s.sim = null;
        s.settled = true;
      }
    }
    return s.currentY;
  }

  void markFrameMotion(bool active) {
    _hasActiveMotion = active;
  }

  void snapToRest() {
    for (final s in _springs) {
      s.currentY = 0;
      s.velocity = 0;
      s.targetY = 0;
      s.sim = null;
      s.settled = true;
    }
    _hasActiveMotion = false;
  }

  void reset() {
    _springs.clear();
    _hasActiveMotion = false;
  }
}

class _LiftSpring {
  double currentY = 0;
  double velocity = 0;
  double targetY = 0;
  double startClockSec = 0;
  SpringSimulation? sim;
  bool settled = true;
}

class _KaraokeWrap extends LeafRenderObjectWidget {
  final List<LyricWord> words;
  final TextStyle textStyle;
  final TextStyle rubyStyle;
  final TextAlign textAlign;
  final bool showRuby;
  final double rubyProgress;
  final bool useSweepLayer;
  final bool isActive;
  final bool isBackground;
  final bool allowEmphasis;
  final bool reduceMotion;
  final double flatAlpha;
  final double peakAlpha;
  final double unsungAlpha;
  final double exitCatchUp;
  final int Function() nowMsGetter;
  final double Function() clockSecGetter;
  final _KaraokePhysicsState physics;
  final Listenable repaint;

  const _KaraokeWrap({
    required this.words,
    required this.textStyle,
    required this.rubyStyle,
    required this.textAlign,
    required this.showRuby,
    required this.rubyProgress,
    required this.useSweepLayer,
    required this.isActive,
    required this.isBackground,
    required this.allowEmphasis,
    required this.reduceMotion,
    required this.flatAlpha,
    required this.peakAlpha,
    required this.unsungAlpha,
    required this.exitCatchUp,
    required this.nowMsGetter,
    required this.clockSecGetter,
    required this.physics,
    required this.repaint,
  });

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderKaraokeWrap(
    words: words,
    textStyle: textStyle,
    rubyStyle: rubyStyle,
    textAlign: textAlign,
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    showRuby: showRuby,
    rubyProgress: rubyProgress,
    useSweepLayer: useSweepLayer,
    isActive: isActive,
    isBackground: isBackground,
    allowEmphasis: allowEmphasis,
    reduceMotion: reduceMotion,
    flatAlpha: flatAlpha,
    peakAlpha: peakAlpha,
    unsungAlpha: unsungAlpha,
    exitCatchUp: exitCatchUp,
    nowMsGetter: nowMsGetter,
    clockSecGetter: clockSecGetter,
    physics: physics,
    repaint: repaint,
  );

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderKaraokeWrap renderObject,
  ) {
    renderObject
      ..words = words
      ..textStyle = textStyle
      ..rubyStyle = rubyStyle
      ..textAlign = textAlign
      ..textDirection = Directionality.of(context)
      ..textScaler = MediaQuery.textScalerOf(context)
      ..showRuby = showRuby
      ..rubyProgress = rubyProgress
      ..useSweepLayer = useSweepLayer
      ..isActive = isActive
      ..isBackground = isBackground
      ..allowEmphasis = allowEmphasis
      ..reduceMotion = reduceMotion
      ..flatAlpha = flatAlpha
      ..peakAlpha = peakAlpha
      ..unsungAlpha = unsungAlpha
      ..exitCatchUp = exitCatchUp
      ..nowMsGetter = nowMsGetter
      ..clockSecGetter = clockSecGetter
      ..physics = physics
      ..repaint = repaint;
  }
}

/// Unicode script classification matching Apple Music 7.0 `C4011x` static sets:
/// - `f47085j0`: CJK Unified Ideographs, Hiragana, Katakana
/// - `f47086k0`: CJK + Hiragana + Katakana + Hangul + Thai + Arabic + Devanagari
///   (staggered per-char lift; excluded from Latin sustained-word glow)
/// - `f47087l0`: Arabic + Devanagari (connected shaping scripts; skip lift)
/// 扫光前沿越过词尾的提前量（按行宽归一化的 [feather] 比例）。
///
/// 30dp 羽化区是渐变：前沿正好停在词尾时，词的最后 30dp 还没全亮。QQ 音乐 / 网易云的
/// 日文、中文是一字一个时间轴，字宽约等于羽化宽度；CJK 若不加提前量，每个字要等下一个字
/// 唱完才全亮，行尾最后一个字还要再等 [AppleMusicMotion.endRunClearanceMs] 的收尾清扫，
/// 下一句滚上来时上一句高光还没走完。因此 CJK 与拉丁文用同一规则。
@visibleForTesting
double karaokeOverhangFraction({
  required int charCount,
  required bool isLastInRun,
  required double feather,
}) {
  if (isLastInRun) return feather;
  if (charCount <= 2) return feather * 0.5;
  return feather * 0.25;
}

abstract final class _KaraokeScripts {
  static bool isCjkKanaCodeUnit(int c) =>
      (c >= 0x4E00 && c <= 0x9FFF) ||
      (c >= 0x3400 && c <= 0x4DBF) ||
      (c >= 0x3040 && c <= 0x309F) ||
      (c >= 0x30A0 && c <= 0x30FF);

  static bool isHangulCodeUnit(int c) =>
      (c >= 0xAC00 && c <= 0xD7AF) ||
      (c >= 0x1100 && c <= 0x11FF) ||
      (c >= 0x3130 && c <= 0x318F);

  static bool isThaiCodeUnit(int c) => c >= 0x0E00 && c <= 0x0E7F;

  static bool isNoLiftCodeUnit(int c) =>
      (c >= 0x0600 && c <= 0x06FF) ||
      (c >= 0x0750 && c <= 0x077F) ||
      (c >= 0x08A0 && c <= 0x08FF) ||
      (c >= 0xFB50 && c <= 0xFDFF) ||
      (c >= 0xFE70 && c <= 0xFEFF) ||
      (c >= 0x0900 && c <= 0x097F);

  static bool isRtlCodeUnit(int c) =>
      (c >= 0x0590 && c <= 0x08FF) ||
      (c >= 0xFB1D && c <= 0xFDFF) ||
      (c >= 0xFE70 && c <= 0xFEFF);

  static bool hasSplitLiftScript(String s) {
    for (final c in s.runes) {
      if (isCjkKanaCodeUnit(c) ||
          isHangulCodeUnit(c) ||
          isThaiCodeUnit(c) ||
          isNoLiftCodeUnit(c)) {
        return true;
      }
    }
    return false;
  }

  static bool hasNoLiftScript(String s) {
    for (final c in s.runes) {
      if (isNoLiftCodeUnit(c)) return true;
    }
    return false;
  }

  static bool isLineRtl(List<LyricWord> words, TextDirection fallback) {
    for (final w in words) {
      for (final c in w.text.runes) {
        if (c <= 0x20) continue;
        if (isRtlCodeUnit(c)) return true;
        if ((c >= 0x41 && c <= 0x5A) ||
            (c >= 0x61 && c <= 0x7A) ||
            isCjkKanaCodeUnit(c) ||
            isHangulCodeUnit(c)) {
          return false;
        }
      }
    }
    return fallback == TextDirection.rtl;
  }
}

class _CharGlyph {
  final String ch;
  final TextPainter whitePainter;
  final TextPainter glowPainter;

  /// [glowPainter] 当前排版对应的光晕档位（-1 表示尚未排版）；档位不变时直接复用，
  /// 不必每帧重新 `layout()`。
  int glowLevel = -1;
  final double localX;
  final double width;
  final double baselineY;
  final int springIndex;
  final int startMs;

  _CharGlyph({
    required this.ch,
    required this.whitePainter,
    required this.glowPainter,
    required this.localX,
    required this.width,
    required this.baselineY,
    required this.springIndex,
    required this.startMs,
  });
}

class _PlacedWord {
  final LyricWord word;
  final TextPainter mainWhitePainter;
  final TextPainter mainFlatPainter;
  final TextPainter? rubyWhitePainter;
  final TextPainter? rubyFlatPainter;
  final List<_CharGlyph> chars;
  final bool isSplitLift;
  final bool isNoLift;
  final bool isEmphasisEligible;
  final int springIndex;
  double slotWidth;
  final double mainWidth;
  final double mainHeight;
  final double rubyWidth;
  final double rubyHeight;
  double slotX = 0;
  double mainX = 0;
  double rubyX = 0;

  _PlacedWord({
    required this.word,
    required this.mainWhitePainter,
    required this.mainFlatPainter,
    required this.rubyWhitePainter,
    required this.rubyFlatPainter,
    required this.chars,
    required this.isSplitLift,
    required this.isNoLift,
    required this.isEmphasisEligible,
    required this.springIndex,
    required this.slotWidth,
    required this.mainWidth,
    required this.mainHeight,
    required this.rubyWidth,
    required this.rubyHeight,
  });

  bool get isWhitespace => word.isWhitespace || word.text.trim().isEmpty;
  bool get hasRuby => rubyWhitePainter != null;
}

class _VisualRun {
  final List<_PlacedWord> items = [];
  double mainTop = 0;
  double mainBottom = 0;
  double rubyTop = 0;
  double rubyBottom = 0;
  double contentWidth = 0;
  bool hasRuby = false;

  double get top => mainTop;
  double get bottom => hasRuby ? rubyBottom : mainBottom;
}

class _RenderKaraokeWrap extends RenderBox {
  /// Generous paint overhang covering `-2dp` spring lift, `1.14x` baseline
  /// scale, `5dp` (`3σ = 15dp`) blur bloom, and outward edge-letter kerning.
  static const double _glowMargin = 32.0;

  _RenderKaraokeWrap({
    required this._words,
    required this._textStyle,
    required this._rubyStyle,
    required this._textAlign,
    required this._textDirection,
    required this._textScaler,
    required this._showRuby,
    required this._rubyProgress,
    required this._useSweepLayer,
    required this._isActive,
    required this._isBackground,
    required this._allowEmphasis,
    required this._reduceMotion,
    required this._flatAlpha,
    required this._peakAlpha,
    required this._unsungAlpha,
    required this._exitCatchUp,
    required this._nowMsGetter,
    required this._clockSecGetter,
    required this._physics,
    required this._repaint,
  });

  List<LyricWord> _words;
  set words(List<LyricWord> v) {
    if (listEquals(_words, v)) return;
    _words = v;
    _tokensDirty = true;
    markNeedsLayout();
  }

  TextStyle _textStyle;
  set textStyle(TextStyle v) {
    if (_textStyle == v) return;
    _textStyle = v;
    _tokensDirty = true;
    markNeedsLayout();
  }

  TextStyle _rubyStyle;
  set rubyStyle(TextStyle v) {
    if (_rubyStyle == v) return;
    _rubyStyle = v;
    _tokensDirty = true;
    markNeedsLayout();
  }

  TextAlign _textAlign;
  set textAlign(TextAlign v) {
    if (_textAlign == v) return;
    _textAlign = v;
    markNeedsLayout();
  }

  TextDirection _textDirection;
  set textDirection(TextDirection v) {
    if (_textDirection == v) return;
    _textDirection = v;
    _tokensDirty = true;
    markNeedsLayout();
  }

  TextScaler _textScaler;
  set textScaler(TextScaler v) {
    if (_textScaler == v) return;
    _textScaler = v;
    _tokensDirty = true;
    markNeedsLayout();
  }

  bool _showRuby;
  set showRuby(bool v) {
    if (_showRuby == v) return;
    _showRuby = v;
    _tokensDirty = true;
    markNeedsLayout();
  }

  double _rubyProgress;
  set rubyProgress(double v) {
    if (_rubyProgress == v) return;
    _rubyProgress = v;
    markNeedsLayout();
  }

  bool _useSweepLayer;
  set useSweepLayer(bool v) {
    if (_useSweepLayer == v) return;
    _useSweepLayer = v;
    markNeedsPaint();
  }

  bool _isActive;
  set isActive(bool v) {
    if (_isActive == v) return;
    _isActive = v;
    markNeedsPaint();
  }

  bool _isBackground;
  set isBackground(bool v) {
    if (_isBackground == v) return;
    _isBackground = v;
    markNeedsPaint();
  }

  bool _allowEmphasis;
  set allowEmphasis(bool v) {
    if (_allowEmphasis == v) return;
    _allowEmphasis = v;
    markNeedsPaint();
  }

  bool _reduceMotion;
  set reduceMotion(bool v) {
    if (_reduceMotion == v) return;
    _reduceMotion = v;
    markNeedsPaint();
  }

  double _flatAlpha;
  set flatAlpha(double v) {
    if ((_flatAlpha - v).abs() < 1e-4) return;
    _flatAlpha = v;
    markNeedsPaint();
  }

  double _peakAlpha;
  set peakAlpha(double v) {
    if ((_peakAlpha - v).abs() < 1e-4) return;
    _peakAlpha = v;
    markNeedsPaint();
  }

  double _unsungAlpha;
  set unsungAlpha(double v) {
    if ((_unsungAlpha - v).abs() < 1e-4) return;
    _unsungAlpha = v;
    markNeedsPaint();
  }

  double _exitCatchUp;
  set exitCatchUp(double v) {
    if ((_exitCatchUp - v).abs() < 1e-4) return;
    _exitCatchUp = v;
    markNeedsPaint();
  }

  int Function() _nowMsGetter;
  set nowMsGetter(int Function() v) => _nowMsGetter = v;

  double Function() _clockSecGetter;
  set clockSecGetter(double Function() v) => _clockSecGetter = v;

  _KaraokePhysicsState _physics;
  set physics(_KaraokePhysicsState v) => _physics = v;

  Listenable _repaint;
  set repaint(Listenable v) {
    if (_repaint == v) return;
    if (attached) {
      _repaint.removeListener(markNeedsPaint);
      v.addListener(markNeedsPaint);
    }
    _repaint = v;
  }

  bool _tokensDirty = true;
  bool _lineIsRtl = false;
  int _springCount = 0;
  double? _cachedFlatAlpha;
  double? _cachedFlatRubyProgress;
  final List<_PlacedWord> _tokens = [];
  final List<_VisualRun> _runs = [];

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint.removeListener(markNeedsPaint);
    super.detach();
  }

  void _disposeTokens() {
    for (final t in _tokens) {
      t.mainWhitePainter.dispose();
      t.mainFlatPainter.dispose();
      t.rubyWhitePainter?.dispose();
      t.rubyFlatPainter?.dispose();
      for (final c in t.chars) {
        c.whitePainter.dispose();
        c.glowPainter.dispose();
      }
    }
    _tokens.clear();
    _cachedFlatAlpha = null;
    _cachedFlatRubyProgress = null;
  }

  @override
  void dispose() {
    _disposeTokens();
    super.dispose();
  }

  void _rebuildTokens() {
    _disposeTokens();
    _tokensDirty = false;
    _lineIsRtl = _KaraokeScripts.isLineRtl(_words, _textDirection);
    final dir = _lineIsRtl ? TextDirection.rtl : TextDirection.ltr;

    // Expand multi-character CJK/Hangul/Thai words without per-word ruby into
    // single-character tokens so wrapping at viewport edges AND staggered lift
    // both behave identically to Apple Music 7.0.
    final expanded = <LyricWord>[];
    for (final w in _words) {
      final hasWordRuby = _showRuby && w.pronunciation.trim().isNotEmpty;
      final chars = w.text.characters.toList();
      if (!w.isWhitespace &&
          !hasWordRuby &&
          chars.length > 1 &&
          _KaraokeScripts.hasSplitLiftScript(w.text) &&
          !_KaraokeScripts.hasNoLiftScript(w.text)) {
        final dur = w.durationMs;
        for (var i = 0; i < chars.length; i++) {
          final s = w.startTimeMs + (dur * i ~/ chars.length);
          final e = w.startTimeMs + (dur * (i + 1) ~/ chars.length);
          expanded.add(
            LyricWord(
              startTimeMs: s,
              endTimeMs: e < s ? s : e,
              text: chars[i],
              isWhitespace: chars[i].trim().isEmpty,
            ),
          );
        }
      } else {
        expanded.add(w);
      }
    }

    var nextSpring = 0;
    for (final w in expanded) {
      final mainPainter = TextPainter(
        text: TextSpan(text: w.text, style: _textStyle),
        textDirection: dir,
        textScaler: _textScaler,
      )..layout();
      final mainFlatPainter = TextPainter(
        textDirection: dir,
        textScaler: _textScaler,
      );

      TextPainter? rubyPainter;
      TextPainter? rubyFlatPainter;
      if (_showRuby && w.pronunciation.trim().isNotEmpty) {
        rubyPainter = TextPainter(
          text: TextSpan(text: w.pronunciation.trim(), style: _rubyStyle),
          textDirection: dir,
          textScaler: _textScaler,
        )..layout();
        rubyFlatPainter = TextPainter(
          textDirection: dir,
          textScaler: _textScaler,
        );
      }

      final isNoLift = _KaraokeScripts.hasNoLiftScript(w.text);
      final isSplitLift = !isNoLift && _KaraokeScripts.hasSplitLiftScript(w.text);
      final trimmed = w.text.trim();
      final graphemeChars = trimmed.characters.toList();
      final isEmphasisEligible =
          !w.isWhitespace &&
          trimmed.isNotEmpty &&
          !isSplitLift &&
          !isNoLift &&
          w.durationMs >= AppleMusicMotion.emphasisMinDurationMs &&
          graphemeChars.length <= AppleMusicMotion.emphasisMaxChars;

      final wordSpring = nextSpring++;
      final charGlyphs = <_CharGlyph>[];

      // Build per-character painters either for sustained-word glow/kerning OR
      // for multi-char CJK words kept grouped under a ruby annotation.
      final needsPerChar =
          (isEmphasisEligible && graphemeChars.isNotEmpty) ||
          (isSplitLift && !isNoLift && w.text.characters.length > 1);
      if (needsPerChar) {
        final list = isEmphasisEligible ? graphemeChars : w.text.characters.toList();
        var cursorX = 0.0;
        final dur = w.durationMs;
        for (var i = 0; i < list.length; i++) {
          final ch = list[i];
          final cp = TextPainter(
            text: TextSpan(text: ch, style: _textStyle),
            textDirection: dir,
            textScaler: _textScaler,
          )..layout();
          final gp = TextPainter(
            textDirection: dir,
            textScaler: _textScaler,
          );
          final baseline = cp.computeDistanceToActualBaseline(
            TextBaseline.alphabetic,
          );
          final chSpring = isEmphasisEligible
              ? wordSpring
              : (i == 0 ? wordSpring : nextSpring++);
          final chStart = w.startTimeMs + (dur * i ~/ math.max(1, list.length));
          charGlyphs.add(
            _CharGlyph(
              ch: ch,
              whitePainter: cp,
              glowPainter: gp,
              localX: cursorX,
              width: cp.width,
              baselineY: baseline,
              springIndex: chSpring,
              startMs: chStart,
            ),
          );
          cursorX += cp.width;
        }
      }

      final mainW = mainPainter.width;
      final rubyW = rubyPainter?.width ?? 0.0;
      final slotW = math.max(mainW, rubyW);

      _tokens.add(
        _PlacedWord(
          word: w,
          mainWhitePainter: mainPainter,
          mainFlatPainter: mainFlatPainter,
          rubyWhitePainter: rubyPainter,
          rubyFlatPainter: rubyFlatPainter,
          chars: charGlyphs,
          isSplitLift: isSplitLift,
          isNoLift: isNoLift,
          isEmphasisEligible: isEmphasisEligible,
          springIndex: wordSpring,
          slotWidth: slotW,
          mainWidth: mainW,
          mainHeight: mainPainter.height,
          rubyWidth: rubyW,
          rubyHeight: rubyPainter?.height ?? 0.0,
        ),
      );
    }
    _springCount = nextSpring;
  }

  void _syncFlatPainters() {
    final rubyProg = _rubyProgress.clamp(0.0, 1.0);
    if (_cachedFlatAlpha != null &&
        (_cachedFlatAlpha! - _flatAlpha).abs() < 1e-4 &&
        _cachedFlatRubyProgress != null &&
        (_cachedFlatRubyProgress! - rubyProg).abs() < 1e-4) {
      return;
    }
    _cachedFlatAlpha = _flatAlpha;
    _cachedFlatRubyProgress = rubyProg;
    final flatStyle = _textStyle.copyWith(
      color: Colors.white.withValues(alpha: _flatAlpha),
    );
    final flatRubyStyle = _rubyStyle.copyWith(
      color: Colors.white.withValues(alpha: _flatAlpha * 0.9 * rubyProg),
    );
    for (final item in _tokens) {
      if (!item.isWhitespace) {
        item.mainFlatPainter
          ..text = TextSpan(text: item.word.text, style: flatStyle)
          ..layout();
      }
      if (item.rubyFlatPainter != null && rubyProg > 0.01) {
        item.rubyFlatPainter!
          ..text = TextSpan(
            text: item.word.pronunciation.trim(),
            style: flatRubyStyle,
          )
          ..layout();
      }
    }
  }

  @override
  void performLayout() {
    if (_tokensDirty) _rebuildTokens();
    final maxWidth = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : 10000.0;

    final rubyProg = _rubyProgress.clamp(0.0, 1.0);
    final baseFont = _textStyle.fontSize ?? 30.0;
    final minRubyGap = (baseFont * 0.22 * rubyProg).clamp(0.0, 8.0);
    final isLeftAligned =
        _textAlign == TextAlign.left ||
        (!_lineIsRtl &&
            (_textAlign == TextAlign.start || _textAlign == TextAlign.justify));

    // Smoothly interpolate horizontal ruby slot expansion with rubyProgress so
    // toggling pronunciation never snaps horizontally when showRuby flips.
    for (final token in _tokens) {
      if (token.hasRuby) {
        token.slotWidth = ui.lerpDouble(
          token.mainWidth,
          math.max(token.mainWidth, token.rubyWidth),
          rubyProg,
        )!;
      } else {
        token.slotWidth = token.mainWidth;
      }
    }

    _runs.clear();
    var current = _VisualRun();
    var cursorX = 0.0;

    for (var i = 0; i < _tokens.length; i++) {
      final token = _tokens[i];
      // Collapse leading whitespace on a fresh wrapped run.
      if (current.items.isEmpty && token.isWhitespace) {
        continue;
      }
      // Only add horizontal spacing between adjacent ruby words when their
      // natural kanji-width clearance would let adjacent rubies crowd/touch.
      var interRubyGap = 0.0;
      if (current.items.isNotEmpty &&
          current.items.last.hasRuby &&
          token.hasRuby &&
          !token.isWhitespace &&
          minRubyGap > 0) {
        final prev = current.items.last;
        final prevIsFlushLeft =
            isLeftAligned &&
            current.items.length == 1 &&
            prev.rubyWidth > prev.mainWidth;
        final prevTrailingClear = prevIsFlushLeft
            ? math.max(0.0, prev.slotWidth - prev.rubyWidth)
            : math.max(0.0, (prev.slotWidth - prev.rubyWidth) * 0.5);
        final currLeadingClear = math.max(
          0.0,
          (token.slotWidth - token.rubyWidth) * 0.5,
        );
        final naturalClear = prevTrailingClear + currLeadingClear;
        interRubyGap = math.max(0.0, minRubyGap - naturalClear);
      }
      // Wrap to a new visual run if adding a non-whitespace token overflows.
      if (!token.isWhitespace &&
          current.items.isNotEmpty &&
          cursorX + interRubyGap + token.slotWidth > maxWidth + 0.5) {
        _finalizeRun(current, maxWidth);
        _runs.add(current);
        current = _VisualRun();
        cursorX = 0.0;
      } else {
        cursorX += interRubyGap;
      }
      token.slotX = cursorX;
      current.items.add(token);
      if (token.hasRuby) current.hasRuby = true;
      cursorX += token.slotWidth;
    }
    if (current.items.isNotEmpty) {
      _finalizeRun(current, maxWidth);
      _runs.add(current);
    }

    final rubyGap = (baseFont * 0.08).clamp(2.0, 4.0);
    final normalRunSpacing = baseFont * 0.14;
    final rubyRunSpacing = baseFont * 0.26;

    var y = 0.0;
    for (var i = 0; i < _runs.length; i++) {
      final run = _runs[i];
      if (i > 0) {
        y += _runs[i - 1].hasRuby
            ? ui.lerpDouble(normalRunSpacing, rubyRunSpacing, rubyProg)!
            : normalRunSpacing;
      }
      var maxMainH = 0.0;
      var maxRubyH = 0.0;
      for (final item in run.items) {
        if (item.mainHeight > maxMainH) maxMainH = item.mainHeight;
        if (item.rubyHeight > maxRubyH) maxRubyH = item.rubyHeight;
      }
      run.mainTop = y;
      run.mainBottom = y + maxMainH;
      if (run.hasRuby) {
        final scaledGap = rubyGap * rubyProg;
        final scaledRubyH = (rubyGap + maxRubyH) * rubyProg;
        run.rubyTop = run.mainBottom + scaledGap;
        run.rubyBottom = run.mainBottom + scaledRubyH;
        y = run.rubyBottom;
      } else {
        run.rubyTop = run.mainBottom;
        run.rubyBottom = run.mainBottom;
        y = run.mainBottom;
      }
    }

    final totalWidth = constraints.maxWidth.isFinite
        ? constraints.maxWidth
        : _runs.fold<double>(0.0, (m, r) => math.max(m, r.contentWidth));
    size = constraints.constrain(Size(totalWidth, y));
  }

  void _finalizeRun(_VisualRun run, double maxWidth) {
    // Trim trailing pure-whitespace widths from alignment measurement.
    var firstNonWs = 0;
    while (firstNonWs < run.items.length && run.items[firstNonWs].isWhitespace) {
      firstNonWs++;
    }
    var lastNonWs = run.items.length - 1;
    while (lastNonWs >= 0 && run.items[lastNonWs].isWhitespace) {
      lastNonWs--;
    }
    final contentWidth = lastNonWs >= 0
        ? run.items[lastNonWs].slotX + run.items[lastNonWs].slotWidth
        : 0.0;
    run.contentWidth = contentWidth;

    final effectiveWidth = maxWidth.isFinite ? maxWidth : contentWidth;
    final double alignDx;
    switch (_textAlign) {
      case TextAlign.center:
        alignDx = math.max(0.0, (effectiveWidth - contentWidth) * 0.5);
      case TextAlign.end:
        alignDx = _lineIsRtl
            ? 0.0
            : math.max(0.0, effectiveWidth - contentWidth);
      case TextAlign.right:
        alignDx = math.max(0.0, effectiveWidth - contentWidth);
      case TextAlign.left:
        alignDx = 0.0;
      case TextAlign.start:
      case TextAlign.justify:
        alignDx = _lineIsRtl
            ? math.max(0.0, effectiveWidth - contentWidth)
            : 0.0;
    }

    final flushLeftFirst =
        _textAlign == TextAlign.left ||
        (!_lineIsRtl &&
            (_textAlign == TextAlign.start || _textAlign == TextAlign.justify));
    final flushRightLast =
        _textAlign == TextAlign.right ||
        (!_lineIsRtl && _textAlign == TextAlign.end) ||
        (_lineIsRtl && _textAlign == TextAlign.start);

    if (_lineIsRtl) {
      // Mirror slot order inside RTL lines so reading progresses right-to-left.
      for (var i = 0; i < run.items.length; i++) {
        final item = run.items[i];
        final mirroredX = contentWidth - (item.slotX + item.slotWidth);
        item.slotX = alignDx + mirroredX;
        if (flushRightLast &&
            i == firstNonWs &&
            item.hasRuby &&
            item.rubyWidth > item.mainWidth) {
          item.mainX = item.slotX + item.slotWidth - item.mainWidth;
          item.rubyX = item.slotX + item.slotWidth - item.rubyWidth;
        } else {
          item.mainX = item.slotX + (item.slotWidth - item.mainWidth) * 0.5;
          item.rubyX = item.slotX + (item.slotWidth - item.rubyWidth) * 0.5;
        }
      }
    } else {
      for (var i = 0; i < run.items.length; i++) {
        final item = run.items[i];
        item.slotX += alignDx;
        if (flushLeftFirst &&
            i == firstNonWs &&
            item.hasRuby &&
            item.rubyWidth > item.mainWidth) {
          item.mainX = item.slotX;
          item.rubyX = item.slotX;
        } else if (flushRightLast &&
            i == lastNonWs &&
            item.hasRuby &&
            item.rubyWidth > item.mainWidth) {
          item.mainX = item.slotX + item.slotWidth - item.mainWidth;
          item.rubyX = item.slotX + item.slotWidth - item.rubyWidth;
        } else {
          item.mainX = item.slotX + (item.slotWidth - item.mainWidth) * 0.5;
          item.rubyX = item.slotX + (item.slotWidth - item.rubyWidth) * 0.5;
        }
      }
    }
  }

  /// Compute Apple Music 7.0 (`C4011x.d0`) feather overhang fraction for a word
  /// inside its visual run.
  /// Compute normalized horizontal sweep front `pos` (`0.0 .. 1.0 + feather`)
  /// for [run] at effective word time [tMs].
  double _computeRunSweepPos(
    _VisualRun run, {
    required int tMs,
    required double runWidth,
    required double feather,
    required bool isRubyPass,
  }) {
    if (run.items.isEmpty || runWidth <= 0) return 0.0;

    // Collect non-whitespace items in logical timing order.
    final spoken = <_PlacedWord>[
      for (final item in run.items)
        if (!item.isWhitespace) item,
    ];
    if (spoken.isEmpty) return 0.0;

    final firstStart = spoken.first.word.startTimeMs;
    if (tMs < firstStart) {
      return _exitCatchUp > 0 ? _exitCatchUp * (1.0 + feather) : 0.0;
    }

    double basePos = 0.0;
    for (var i = 0; i < spoken.length; i++) {
      final item = spoken[i];
      final isLast = i == spoken.length - 1;
      final itemLeft = isRubyPass ? item.rubyX : item.mainX;
      final itemWidth = isRubyPass ? item.rubyWidth : item.mainWidth;
      final startFrac = _lineIsRtl
          ? (runWidth - (itemLeft + itemWidth)) / runWidth
          : itemLeft / runWidth;
      final widthFrac = itemWidth / runWidth;
      final d0 = karaokeOverhangFraction(
        charCount: item.word.text.trim().characters.length,
        isLastInRun: isLast,
        feather: feather,
      );
      final targetEnd = startFrac + widthFrac + d0;

      if (tMs < item.word.startTimeMs) {
        break;
      }
      final dur = math.max(1, item.word.durationMs);
      if (tMs <= item.word.endTimeMs) {
        final frac = ((tMs - item.word.startTimeMs) / dur).clamp(0.0, 1.0);
        final segStart = math.max(basePos, startFrac);
        final segEnd = math.max(segStart, targetEnd);
        basePos = segStart + (segEnd - segStart) * frac;
        break;
      }
      basePos = math.max(basePos, targetEnd);
      if (isLast) {
        // 500ms end-of-run trailing feather clearance so the rightmost 30dp
        // feather fully clears to peak alpha on both CJK and Latin lines.
        final clearT =
            ((tMs - item.word.endTimeMs) / AppleMusicMotion.endRunClearanceMs)
                .clamp(0.0, 1.0);
        final clearTarget = 1.0 + feather;
        if (basePos < clearTarget) {
          basePos = basePos + (clearTarget - basePos) * clearT;
        }
      }
    }

    if (_exitCatchUp > 0 && basePos < 1.0 + feather) {
      basePos = ui.lerpDouble(basePos, 1.0 + feather, _exitCatchUp)!;
    }
    return basePos;
  }

  /// 光晕强度量化档位数：半径 5dp、最大透明度 0.5 时每档约 0.3dp / 0.03，肉眼看不出台阶。
  static const int _glowLevels = 16;

  /// 测试用：累计的光晕段落重排次数。
  static int _debugGlowLayouts = 0;

  @visibleForTesting
  static int get debugGlowLayoutCount => _debugGlowLayouts;

  void _paintEmphasisWord(
    Canvas canvas,
    Offset origin,
    _PlacedWord item,
    double runMainTop,
    double liftY,
    int tMs,
  ) {
    final chars = item.chars;
    final n = chars.length;
    if (n == 0) return;
    final durMs = item.word.durationMs;
    final durSec = (durMs / 1000.0).clamp(1.0, 2.0);
    final peakScale = ui.lerpDouble(
      1.0,
      AppleMusicMotion.emphasisMaxScale,
      durSec - 1.0,
    )!;
    final animDurMs = math.min(durMs, 3000).toDouble();
    final staggerMs = math.min(400.0, (0.4 * durMs) / n);
    final decayOffsetMs = math.min(
      durMs * 0.72,
      durMs / math.max(1.0, n / 2.0),
    );
    final elapsed = (tMs - item.word.startTimeMs).toDouble();

    final scales = List<double>.filled(n, 1.0);
    final glows = List<double>.filled(n, 0.0);
    final extraW = List<double>.filled(n, 0.0);
    final exitDamp = _isActive ? 1.0 : (1.0 - _exitCatchUp).clamp(0.0, 1.0);

    for (var k = 0; k < n; k++) {
      final riseStart = k * staggerMs;
      final decayStart = riseStart + decayOffsetMs;
      final riseT = ((elapsed - riseStart) / animDurMs).clamp(0.0, 1.0);
      final decayT = ((elapsed - decayStart) / animDurMs).clamp(0.0, 1.0);
      final rise = AppleMusicMotion.emphasisCurve.transform(riseT);
      final decay = AppleMusicMotion.emphasisCurve.transform(decayT);
      final intensity = (rise * (1.0 - decay) * exitDamp).clamp(0.0, 1.0);
      scales[k] = 1.0 + (peakScale - 1.0) * intensity;
      glows[k] = intensity;
      extraW[k] = chars[k].width * (scales[k] - 1.0);
    }

    // Symmetric outward kerning compensation from word center (C4011x.java).
    final dx = List<double>.filled(n, 0.0);
    final mid = (n - 1) / 2.0;
    var leftAccum = (n.isOdd) ? extraW[n ~/ 2] * 0.5 : 0.0;
    for (var k = mid.floor(); k >= 0; k--) {
      if (k == mid) continue;
      dx[k] = -(leftAccum + extraW[k] * 0.5);
      leftAccum += extraW[k];
    }
    var rightAccum = (n.isOdd) ? extraW[n ~/ 2] * 0.5 : 0.0;
    for (var k = mid.ceil(); k < n; k++) {
      if (k == mid) continue;
      dx[k] = rightAccum + extraW[k] * 0.5;
      rightAccum += extraW[k];
    }

    for (var k = 0; k < n; k++) {
      final ch = chars[k];
      final scale = scales[k];
      final glow = glows[k];
      final drawX = origin.dx + item.mainX + ch.localX + dx[k];
      final drawY = origin.dy + runMainTop + liftY;
      final pivotX = drawX + ch.width * 0.5;
      final pivotY = drawY + ch.baselineY;

      canvas.save();
      if ((scale - 1.0).abs() > 0.0005) {
        canvas.translate(pivotX, pivotY);
        canvas.scale(scale, scale);
        canvas.translate(-pivotX, -pivotY);
      }
      if (glow > 0.01) {
        // 光晕的模糊半径与透明度烘焙在段落里，改一次就得重新排版：按档位量化，
        // 只在档位变化时重排（单个字的强调过程最多重排约 2×档位数次，而不是每帧一次）。
        final level = math.max(1, (glow * _glowLevels).round());
        if (ch.glowLevel != level) {
          final g = level / _glowLevels;
          final glowPaint = Paint()
            ..color = Colors.white.withValues(
              alpha: AppleMusicMotion.emphasisShadowMaxAlpha * g,
            )
            ..maskFilter = MaskFilter.blur(
              BlurStyle.normal,
              AppleMusicMotion.emphasisShadowRadiusDp * g,
            );
          ch.glowPainter
            ..text = TextSpan(
              text: ch.ch,
              style: _textStyle.copyWith(color: null, foreground: glowPaint),
            )
            ..layout();
          ch.glowLevel = level;
          _debugGlowLayouts++;
        }
        ch.glowPainter.paint(canvas, Offset(drawX, drawY));
      }
      ch.whitePainter.paint(canvas, Offset(drawX, drawY));
      canvas.restore();
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_runs.isEmpty || size.isEmpty) return;
    final canvas = context.canvas;

    // O(1) offscreen row cull so 120Hz active ticks skip painting offscreen
    // rows when additive BlendMode.plus disables per-row RepaintBoundary.
    final clipBounds = canvas.getLocalClipBounds();
    if (!clipBounds.inflate(_glowMargin).overlaps(offset & size)) {
      if (!_useSweepLayer && _physics.hasActiveMotion) {
        _physics.snapToRest();
      }
      return;
    }

    final rubyProg = _rubyProgress.clamp(0.0, 1.0);

    // Fast path: inactive / browsing / unsynced lines paint directly with ZERO
    // offscreen saveLayer and cached TextPainters!
    if (!_useSweepLayer) {
      _physics.ensureCount(_springCount);
      _syncFlatPainters();
      final clockSec = _clockSecGetter();
      var anyMoving = false;
      for (final run in _runs) {
        final paintRubyInRun =
            run.hasRuby &&
            rubyProg > 0.01 &&
            run.rubyBottom > run.mainBottom + 0.5;
        for (final item in run.items) {
          final liftY = _physics.sampleLift(
            item.springIndex,
            shouldLift: false,
            clockSec: clockSec,
            reduceMotion: _reduceMotion,
          );
          if (liftY.abs() > 0.01) anyMoving = true;
          if (!item.isWhitespace) {
            item.mainFlatPainter.paint(
              canvas,
              Offset(offset.dx + item.mainX, offset.dy + run.mainTop + liftY),
            );
          }
          if (paintRubyInRun && item.rubyFlatPainter != null) {
            canvas.save();
            canvas.clipRect(
              Rect.fromLTRB(
                offset.dx - _glowMargin,
                offset.dy + run.mainBottom,
                offset.dx + size.width + _glowMargin,
                offset.dy + run.rubyBottom + 2,
              ),
            );
            item.rubyFlatPainter!.paint(
              canvas,
              Offset(
                offset.dx + item.rubyX,
                offset.dy + run.rubyTop + liftY * 0.5,
              ),
            );
            canvas.restore();
          }
        }
      }
      _physics.markFrameMotion(anyMoving);
      return;
    }

    // Active karaoke path: SINGLE offscreen saveLayer for the entire line!
    _physics.ensureCount(_springCount);
    final tMs = _nowMsGetter() + AppleMusicMotion.wordLeadMs;
    final clockSec = _clockSecGetter();
    var anyMoving = false;

    final layerBounds = Rect.fromLTRB(
      offset.dx - _glowMargin,
      offset.dy - _glowMargin,
      offset.dx + size.width + _glowMargin,
      offset.dy + size.height + _glowMargin,
    );
    canvas.saveLayer(layerBounds, Paint());

    // Pass 1: draw crisp #FFFFFFFF words with spring lift & optional emphasis.
    for (final run in _runs) {
      final paintRubyInRun =
          run.hasRuby &&
          rubyProg > 0.01 &&
          run.rubyBottom > run.mainBottom + 0.5;
      for (final item in run.items) {
        if (item.isWhitespace) continue;
        final shouldLiftWord =
            _isActive && !item.isNoLift && tMs >= item.word.startTimeMs;
        final wordLiftY = _physics.sampleLift(
          item.springIndex,
          shouldLift: shouldLiftWord,
          clockSec: clockSec,
          reduceMotion: _reduceMotion,
        );
        if (!_physics._springs[item.springIndex].settled) anyMoving = true;

        final runEmphasis =
            _allowEmphasis &&
            !_isBackground &&
            item.isEmphasisEligible &&
            item.chars.isNotEmpty &&
            tMs >= item.word.startTimeMs &&
            tMs <= item.word.endTimeMs + 3200;

        if (runEmphasis) {
          _paintEmphasisWord(canvas, offset, item, run.mainTop, wordLiftY, tMs);
        } else if (item.isSplitLift && item.chars.length > 1) {
          // Staggered per-character spring lift inside ruby-grouped CJK word.
          for (final ch in item.chars) {
            final chShouldLift =
                _isActive && !item.isNoLift && tMs >= ch.startMs;
            final chLift = _physics.sampleLift(
              ch.springIndex,
              shouldLift: chShouldLift,
              clockSec: clockSec,
              reduceMotion: _reduceMotion,
            );
            if (!_physics._springs[ch.springIndex].settled) anyMoving = true;
            ch.whitePainter.paint(
              canvas,
              Offset(
                offset.dx + item.mainX + ch.localX,
                offset.dy + run.mainTop + chLift,
              ),
            );
          }
        } else {
          item.mainWhitePainter.paint(
            canvas,
            Offset(offset.dx + item.mainX, offset.dy + run.mainTop + wordLiftY),
          );
        }

        if (paintRubyInRun && item.hasRuby) {
          canvas.save();
          canvas.clipRect(
            Rect.fromLTRB(
              offset.dx - _glowMargin,
              offset.dy + run.mainBottom,
              offset.dx + size.width + _glowMargin,
              offset.dy + run.rubyBottom + 2,
            ),
          );
          item.rubyWhitePainter!.paint(
            canvas,
            Offset(
              offset.dx + item.rubyX,
              offset.dy + run.rubyTop + wordLiftY * 0.5,
            ),
          );
          canvas.restore();
        }
      }
    }

    // Pass 2: apply ONE horizontal 30dp-feathered BlendMode.dstIn strip per
    // visual run (and a synced bottom strip when word-level ruby is shown).
    final runWidth = math.max(1.0, size.width);
    final feather = (AppleMusicMotion.featherWidthDp / runWidth).clamp(
      0.01,
      0.5,
    );
    final peakColor = Colors.white.withValues(alpha: _peakAlpha);
    final unsungColor = Colors.white.withValues(alpha: _unsungAlpha);
    final rubyPeakColor = Colors.white.withValues(
      alpha: _peakAlpha * 0.9 * rubyProg,
    );
    final rubyUnsungColor = Colors.white.withValues(
      alpha: _unsungAlpha * 0.9 * rubyProg,
    );

    void paintSweepStrip({
      required double stripTop,
      required double stripBottom,
      required double pos,
      required Color hi,
      required Color lo,
    }) {
      if (stripBottom <= stripTop) return;
      final stripRect = Rect.fromLTRB(
        offset.dx - _glowMargin,
        offset.dy + stripTop,
        offset.dx + size.width + _glowMargin,
        offset.dy + stripBottom,
      );
      final List<Color> colors;
      final List<double> stops;
      if (_lineIsRtl) {
        colors = [lo, lo, hi, hi];
        stops = [
          0.0,
          (1.0 - pos).clamp(0.0, 1.0),
          (1.0 - pos + feather).clamp(0.0, 1.0),
          1.0,
        ];
      } else {
        colors = [hi, hi, lo, lo];
        stops = [
          0.0,
          (pos - feather).clamp(0.0, 1.0),
          pos.clamp(0.0, 1.0),
          1.0,
        ];
      }
      final shaderRect = Rect.fromLTRB(
        offset.dx,
        offset.dy + stripTop,
        offset.dx + size.width,
        offset.dy + stripBottom,
      );
      final maskPaint = Paint()
        ..blendMode = BlendMode.dstIn
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: colors,
          stops: stops,
        ).createShader(shaderRect);
      canvas.drawRect(stripRect, maskPaint);
    }

    // Partition vertical space cleanly across visual runs with ZERO overlap so
    // adjacent dstIn strips never double-attenuate ascenders or descenders.
    for (var i = 0; i < _runs.length; i++) {
      final run = _runs[i];
      final stripTop = i == 0
          ? run.mainTop - _glowMargin
          : (_runs[i - 1].bottom + run.top) * 0.5;
      final stripBottom = i == _runs.length - 1
          ? run.bottom + _glowMargin
          : (run.bottom + _runs[i + 1].top) * 0.5;
      final mainPos = _computeRunSweepPos(
        run,
        tMs: tMs,
        runWidth: runWidth,
        feather: feather,
        isRubyPass: false,
      );
      if (run.hasRuby && rubyProg > 0.01 && run.rubyBottom > run.mainBottom + 0.5) {
        final splitY = ((run.mainBottom + run.rubyTop) * 0.5).clamp(
          stripTop,
          stripBottom,
        );
        paintSweepStrip(
          stripTop: stripTop,
          stripBottom: splitY,
          pos: mainPos,
          hi: peakColor,
          lo: unsungColor,
        );
        final rubyPos = _computeRunSweepPos(
          run,
          tMs: tMs,
          runWidth: runWidth,
          feather: feather,
          isRubyPass: true,
        );
        paintSweepStrip(
          stripTop: splitY,
          stripBottom: stripBottom,
          pos: rubyPos,
          hi: rubyPeakColor,
          lo: rubyUnsungColor,
        );
      } else {
        paintSweepStrip(
          stripTop: stripTop,
          stripBottom: stripBottom,
          pos: mainPos,
          hi: peakColor,
          lo: unsungColor,
        );
      }
    }

    canvas.restore();
    _physics.markFrameMotion(anyMoving);
  }
}
