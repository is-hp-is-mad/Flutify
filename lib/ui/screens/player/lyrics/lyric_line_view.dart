import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';

import '../../../../core/debug_toggles.dart';
import '../../../../models/lyrics.dart';
import '../../../../theme/flutify_tokens.dart';
import 'apple_music_motion.dart';

/// A single lyric line (Apple Music 7.0 `S0` line-by-line mode and the classic
/// blur mode).
///
/// In Apple Music 7.0 mode:
/// - Scale and alpha for activation / deactivation are fully decoupled
///   (strictly matching `S0.V` + `BR`);
/// - While browsing ([isBrowsing]), unfocused lines are raised to `0.45`
///   opacity and `0.98` scale, while the current line stays at `0.94` + `1.0`;
///   only unsynced lyrics ([unsynced]) use `0.94` + `1.0` for every line;
/// - Supports the left and right voices of a duet (`85%` max width; the right
///   voice is right-aligned and scales around the bottom-right pivot);
/// - Supports a pronunciation track, a collapsible background-vocals track
///   (`height = 0` → expands over `500ms`) and a jump-free translation track;
/// - Comes with a `16dp` rounded `#14FFFFFF` press ripple and a light hover
///   highlight on desktop.
class LyricLineView extends StatefulWidget {
  final String text;

  /// Translation (bilingual lyrics): when non-empty, shown in smaller text
  /// below the original.
  final String? translation;
  final double translationProgress;

  /// Pronunciation / romanization (Apple Music 7.0): when non-empty, sits right
  /// below the main lyric and highlights in sync with it.
  final String? pronunciation;
  final double pronunciationProgress;

  /// Background vocals as plain text (`x-bg` line-by-line fallback): collapsed
  /// to height `0` on non-current lines, smoothly expands over `500ms` when
  /// active.
  final String? backgroundText;
  final String? backgroundTranslation;
  final String? backgroundPronunciation;

  final int distance;

  /// Kept for older callers and tests: true while browsing manually or for
  /// unsynced lyrics.
  final bool focusAll;

  /// The user is manually dragging to browse (in Apple style, unfocused lines
  /// use `0.45` opacity + `0.98` scale).
  final bool isBrowsing;

  /// Unsynced plain-text lyrics (every line at `0.94` + `1.0`).
  final bool unsynced;

  /// Alignment of the duet voice.
  final LyricAlignment alignment;

  final VoidCallback? onTap;
  final VoidCallback? onBackgroundReflow;

  /// Mouse cursor shown when the line can be seeked to; immersive lyrics pass
  /// [MouseCursor.defer] so the outer layer controls hiding the cursor.
  final MouseCursor cursor;

  /// Font size; the line height scales proportionally with it.
  final double fontSize;

  /// When centered, the text is centered and scales around the center;
  /// left-aligned by default (Apple Music).
  final bool centered;

  final bool appleMusicStyle;

  const LyricLineView({
    super.key,
    required this.text,
    this.translation,
    this.translationProgress = 1,
    this.pronunciation,
    this.pronunciationProgress = 1,
    this.backgroundText,
    this.backgroundTranslation,
    this.backgroundPronunciation,
    required this.distance,
    this.focusAll = false,
    this.isBrowsing = false,
    this.unsynced = false,
    this.alignment = LyricAlignment.full,
    this.onTap,
    this.onBackgroundReflow,
    this.cursor = MouseCursor.defer,
    this.fontSize = 30,
    this.centered = false,
    this.appleMusicStyle = false,
  });

  @override
  State<LyricLineView> createState() => _LyricLineViewState();
}

class _LyricLineViewState extends State<LyricLineView>
    with TickerProviderStateMixin {
  static const double _maxBlur = 3.5;
  static const Duration _legacyDuration = Duration(milliseconds: 520);

  late final AnimationController _focusAnim = AnimationController(
    vsync: this,
    duration: AppleMusicMotion.activateDuration,
    value: 1,
  );
  late final AnimationController _browseAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
    value: 0,
  );
  late final AnimationController _bgExpand = AnimationController(
    vsync: this,
    duration: AppleMusicMotion.bgExpandDuration,
    value: 0,
  )..addListener(_onBgTick);
  late final AnimationController _pressAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 140),
    reverseDuration: const Duration(milliseconds: 220),
    value: 0,
  );

  bool _reduceMotion = false;
  bool _lineMotionOff = false;
  bool _hovered = false;

  bool _isActivating = false;
  double _scaleFrom = AppleMusicMotion.inactiveScale;
  double _scaleTo = AppleMusicMotion.inactiveScale;
  double _alphaFrom = AppleMusicMotion.inactiveAlpha;
  double _alphaTo = AppleMusicMotion.inactiveAlpha;

  bool get _isActive => widget.distance == 0;

  bool get _isAllFullFocus =>
      widget.unsynced || (widget.focusAll && !widget.isBrowsing);

  bool get _hasBg => (widget.backgroundText?.trim().isNotEmpty ?? false);

  bool get _shouldExpandBg =>
      _hasBg && (_isActive || widget.isBrowsing || _isAllFullFocus);

  double get _inactiveAlphaTarget => widget.isBrowsing
      ? AppleMusicMotion.browsingInactiveAlpha
      : AppleMusicMotion.inactiveAlpha;

  @override
  void initState() {
    super.initState();
    final fullFocus = _isActive || _isAllFullFocus;
    _isActivating = fullFocus;
    _scaleFrom = _scaleTo = fullFocus
        ? AppleMusicMotion.activeScale
        : AppleMusicMotion.inactiveScale;
    _alphaFrom = _alphaTo = fullFocus
        ? AppleMusicMotion.activeAlpha
        : _inactiveAlphaTarget;
    _browseAnim.value = widget.isBrowsing ? 1.0 : 0.0;
    _bgExpand.value = _shouldExpandBg ? 1.0 : 0.0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = context.reduceMotion;
    _lineMotionOff = DebugToggles.of(
      context,
    ).isOff(DebugToggle.lyricsLineMotion);
    if (_reduceMotion || _lineMotionOff) {
      _focusAnim.value = 1;
      _browseAnim.value = widget.isBrowsing ? 1.0 : 0.0;
      _bgExpand.value = _shouldExpandBg ? 1.0 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant LyricLineView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.appleMusicStyle) return;
    final instant = _reduceMotion || _lineMotionOff;
    final oldFullFocus =
        oldWidget.distance == 0 ||
        oldWidget.unsynced ||
        (oldWidget.focusAll && !oldWidget.isBrowsing);
    final newFullFocus = _isActive || _isAllFullFocus;

    if (oldFullFocus != newFullFocus) {
      final curScale = oldFullFocus
          ? AppleMusicMotion.activeScale
          : _appleScale;
      final curAlpha = oldFullFocus
          ? AppleMusicMotion.activeAlpha
          : _appleAlpha;
      _scaleFrom = curScale;
      _alphaFrom = curAlpha;
      if (newFullFocus) {
        _isActivating = true;
        _scaleTo = AppleMusicMotion.activeScale;
        _alphaTo = AppleMusicMotion.activeAlpha;
        _focusAnim.duration = AppleMusicMotion.activateDuration;
      } else {
        _isActivating = false;
        _scaleTo = AppleMusicMotion.inactiveScale;
        _alphaTo = _inactiveAlphaTarget;
        _focusAnim.duration = AppleMusicMotion.deactivateDuration;
      }
      if (instant) {
        _focusAnim.value = 1.0;
      } else {
        _focusAnim.forward(from: 0.0);
      }
    }

    if (oldWidget.isBrowsing != widget.isBrowsing) {
      final targetBrowse = widget.isBrowsing ? 1.0 : 0.0;
      if (!newFullFocus) {
        _alphaTo = _inactiveAlphaTarget;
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
      if (instant || !_hasBg) {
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
  }

  void _onBgTick() {
    if (!mounted) return;
    widget.onBackgroundReflow?.call();
    setState(() {});
  }

  double get _appleScale {
    if (_isAllFullFocus) return AppleMusicMotion.activeScale;
    final durMs = (_focusAnim.duration?.inMilliseconds ?? 650).toDouble();
    final elapsedMs = _focusAnim.value * durMs;
    final t = _isActivating
        ? AppleMusicMotion.activateScaleProgress(elapsedMs)
        : AppleMusicMotion.deactivateScaleProgress(elapsedMs);
    return lerpDouble(_scaleFrom, _scaleTo, t)!;
  }

  double get _appleAlpha {
    if (_isAllFullFocus) return AppleMusicMotion.activeAlpha;
    final inactiveTarget = lerpDouble(
      AppleMusicMotion.inactiveAlpha,
      AppleMusicMotion.browsingInactiveAlpha,
      AppleMusicMotion.focusCurve.transform(_browseAnim.value),
    )!;
    if (_focusAnim.value >= 1.0) {
      return _isActivating ? _alphaTo : inactiveTarget;
    }
    final durMs = (_focusAnim.duration?.inMilliseconds ?? 650).toDouble();
    final elapsedMs = _focusAnim.value * durMs;
    final t = _isActivating
        ? AppleMusicMotion.activateAlphaProgress(elapsedMs)
        : AppleMusicMotion.deactivateAlphaProgress(elapsedMs);
    final to = _isActivating ? _alphaTo : inactiveTarget;
    return lerpDouble(_alphaFrom, to, t)!;
  }

  @override
  void dispose() {
    _focusAnim.dispose();
    _browseAnim.dispose();
    _bgExpand.dispose();
    _pressAnim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.appleMusicStyle) return _buildAppleLine(context);
    return _buildLegacyLine(context);
  }

  Widget _buildAppleLine(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final isEndAligned =
        !widget.centered && widget.alignment == LyricAlignment.end;
    final isDuetConstrained =
        !widget.centered &&
        (widget.alignment == LyricAlignment.start ||
            widget.alignment == LyricAlignment.end);
    final scalePivot = widget.centered
        ? Alignment.center
        : isEndAligned
        ? (rtl ? Alignment.bottomLeft : Alignment.bottomRight)
        : (rtl ? Alignment.bottomRight : Alignment.bottomLeft);

    return MouseRegion(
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
        onTapDown: widget.onTap == null ? null : (_) => _pressAnim.forward(),
        onTapUp: widget.onTap == null ? null : (_) => _pressAnim.reverse(),
        onTapCancel: widget.onTap == null ? null : () => _pressAnim.reverse(),
        child: Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 30),
          child: AnimatedBuilder(
            animation: Listenable.merge([_focusAnim, _browseAnim, _pressAnim]),
            builder: (context, _) {
              final scale = _appleScale;
              final opacity = _appleAlpha;
              Widget body = _AppleLineText(
                text: widget.text,
                pronunciation: widget.pronunciation,
                pronunciationProgress: widget.pronunciationProgress,
                translation: widget.translation,
                translationProgress: widget.translationProgress,
                backgroundText: widget.backgroundText,
                backgroundPronunciation: widget.backgroundPronunciation,
                backgroundTranslation: widget.backgroundTranslation,
                bgExpandProgress: _bgExpand.value,
                opacity: opacity,
                fontSize: widget.fontSize,
                centered: widget.centered,
                isEndAligned: isEndAligned,
              );
              if (isDuetConstrained) {
                body = Align(
                  alignment: isEndAligned
                      ? AlignmentDirectional.centerEnd
                      : AlignmentDirectional.centerStart,
                  child: FractionallySizedBox(
                    widthFactor: AppleMusicMotion.duetMaxWidthFactor,
                    child: body,
                  ),
                );
              } else {
                body = SizedBox(width: double.infinity, child: body);
              }
              return CustomPaint(
                painter: _LineRipplePainter(
                  pressProgress: _pressAnim.value,
                  hovered: _hovered,
                ),
                child: Transform.scale(
                  scale: scale,
                  alignment: scalePivot,
                  child: body,
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildLegacyLine(BuildContext context) {
    final d = widget.distance.abs();
    final isActive = _isActive;
    final blur = widget.focusAll || isActive || context.tokens.powerSaving
        ? 0.0
        : d.toDouble().clamp(0.0, _maxBlur);
    final opacity = widget.focusAll
        ? (isActive ? 1.0 : 0.62)
        : isActive
        ? 1.0
        : (0.52 - d * 0.06).clamp(0.2, 0.46);
    final scale = isActive ? 1.0 : .965;

    return MouseRegion(
      cursor: widget.onTap == null ? MouseCursor.defer : widget.cursor,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Padding(
          padding: EdgeInsets.symmetric(vertical: widget.fontSize * 0.4),
          child: TweenAnimationBuilder<_LineVisual>(
            tween: _LineVisualTween(end: _LineVisual(blur, opacity, scale)),
            duration:
                DebugToggles.of(context).isOff(DebugToggle.lyricsLineMotion)
                ? Duration.zero
                : context.motion(_legacyDuration),
            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
            builder: (context, v, _) {
              final result = ImageFiltered(
                enabled: v.blur > 0.05,
                imageFilter: ImageFilter.blur(sigmaX: v.blur, sigmaY: v.blur),
                child: _LegacyLineText(
                  text: widget.text,
                  translation: widget.translation,
                  translationProgress: widget.translationProgress,
                  opacity: v.opacity,
                  fontSize: widget.fontSize,
                  centered: widget.centered,
                ),
              );
              return RepaintBoundary(
                child: Transform.scale(
                  scale: v.scale,
                  alignment: widget.centered
                      ? Alignment.center
                      : Alignment.centerLeft,
                  child: result,
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class _LineRipplePainter extends CustomPainter {
  final double pressProgress;
  final bool hovered;

  const _LineRipplePainter({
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
    final rect = Rect.fromLTRB(-12, -6, size.width + 12, size.height + 8);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(16)),
      Paint()..color = Colors.white.withValues(alpha: alpha),
    );
  }

  @override
  bool shouldRepaint(_LineRipplePainter oldDelegate) =>
      oldDelegate.pressProgress != pressProgress ||
      oldDelegate.hovered != hovered;
}

/// Apple Music 7.0 line-by-line layout: main lyric (bold, no upward offset) +
/// pronunciation track + collapsible background-vocals track + translation
/// track.
class _AppleLineText extends StatelessWidget {
  final String text;
  final String? pronunciation;
  final double pronunciationProgress;
  final String? translation;
  final double translationProgress;
  final String? backgroundText;
  final String? backgroundPronunciation;
  final String? backgroundTranslation;
  final double bgExpandProgress;
  final double opacity;
  final double fontSize;
  final bool centered;
  final bool isEndAligned;

  const _AppleLineText({
    required this.text,
    this.pronunciation,
    required this.pronunciationProgress,
    this.translation,
    required this.translationProgress,
    this.backgroundText,
    this.backgroundPronunciation,
    this.backgroundTranslation,
    required this.bgExpandProgress,
    required this.opacity,
    required this.fontSize,
    required this.centered,
    required this.isEndAligned,
  });

  static const Color _translationTint = Color(0xFFE6ECF5);

  @override
  Widget build(BuildContext context) {
    final isInterlude = text.trim().isEmpty || text.trim() == '♪';
    final pron = isInterlude ? null : pronunciation?.trim();
    final pronProg = pron == null || pron.isEmpty
        ? 0.0
        : pronunciationProgress.clamp(0.0, 1.0);
    final trans = isInterlude ? null : translation?.trim();
    final transProg = trans == null || trans.isEmpty
        ? 0.0
        : translationProgress.clamp(0.0, 1.0);
    final bg = isInterlude ? null : backgroundText?.trim();
    final showBg = bg != null && bg.isNotEmpty && bgExpandProgress > 0.0;

    final textAlign = centered
        ? TextAlign.center
        : isEndAligned
        ? TextAlign.end
        : TextAlign.start;
    final crossAxis = centered
        ? CrossAxisAlignment.center
        : isEndAligned
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start;
    final alignDir = centered
        ? Alignment.topCenter
        : isEndAligned
        ? AlignmentDirectional.topEnd
        : AlignmentDirectional.topStart;

    final focusRatio =
        ((opacity - AppleMusicMotion.inactiveAlpha) /
                (AppleMusicMotion.activeAlpha - AppleMusicMotion.inactiveAlpha))
            .clamp(0.0, 1.0);
    final bgAlpha = lerpDouble(
      AppleMusicMotion.inactiveAlpha,
      AppleMusicMotion.bgVocalActiveAlpha,
      focusRatio,
    )!;

    return Column(
      crossAxisAlignment: crossAxis,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          isInterlude ? '•  •  •' : text,
          textAlign: textAlign,
          style: TextStyle(
            fontSize: fontSize,
            fontWeight: FontWeight.w700,
            color: Colors.white.withValues(alpha: opacity),
            letterSpacing: fontSize >= 28 ? -0.35 : -0.2,
            height: 1.24,
            leadingDistribution: TextLeadingDistribution.even,
          ),
        ),
        if (pronProg > 0)
          Align(
            alignment: alignDir,
            heightFactor: pronProg,
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                pron!,
                textAlign: textAlign,
                style: TextStyle(
                  fontSize: fontSize * 0.59,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withValues(
                    alpha: opacity * 0.88 * pronProg,
                  ),
                  letterSpacing: 0.0,
                  height: 1.24,
                  leadingDistribution: TextLeadingDistribution.even,
                ),
              ),
            ),
          ),
        if (showBg)
          ClipRect(
            child: Align(
              alignment: alignDir,
              heightFactor: bgExpandProgress.clamp(0.0, 1.0),
              child: Padding(
                padding: EdgeInsets.only(top: fontSize * 0.65),
                child: Column(
                  crossAxisAlignment: crossAxis,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      bg,
                      textAlign: textAlign,
                      style: TextStyle(
                        fontSize: fontSize * 0.65,
                        fontWeight: FontWeight.w600,
                        color: Colors.white.withValues(alpha: bgAlpha),
                        letterSpacing: -0.15,
                        height: 1.25,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                    if (pronProg > 0 &&
                        (backgroundPronunciation?.trim().isNotEmpty ?? false))
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          backgroundPronunciation!.trim(),
                          textAlign: textAlign,
                          style: TextStyle(
                            fontSize: fontSize * 0.42,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(
                              alpha: bgAlpha * 0.85 * pronProg,
                            ),
                            height: 1.2,
                            leadingDistribution: TextLeadingDistribution.even,
                          ),
                        ),
                      ),
                    if (transProg > 0 &&
                        (backgroundTranslation?.trim().isNotEmpty ?? false))
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          backgroundTranslation!.trim(),
                          textAlign: textAlign,
                          style: TextStyle(
                            fontSize: fontSize * 0.42,
                            fontWeight: FontWeight.w600,
                            color: _translationTint.withValues(
                              alpha: bgAlpha * 0.72 * transProg,
                            ),
                            height: 1.2,
                            leadingDistribution: TextLeadingDistribution.even,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        if (transProg > 0)
          Align(
            alignment: alignDir,
            heightFactor: transProg,
            child: Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                trans!,
                textAlign: textAlign,
                style: TextStyle(
                  fontSize: fontSize * 0.59,
                  fontWeight: FontWeight.w600,
                  color: _translationTint.withValues(
                    alpha: lerpDouble(0.28, 0.62, focusRatio)! * transProg,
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
  }
}

/// Lyric text for the classic mode (`appleMusicStyle: false`), keeping the
/// existing bilingual shift animation and test contract intact.
class _LegacyLineText extends StatelessWidget {
  final String text;
  final String? translation;
  final double translationProgress;
  final double opacity;
  final double fontSize;
  final bool centered;

  const _LegacyLineText({
    required this.text,
    this.translation,
    required this.translationProgress,
    required this.opacity,
    required this.fontSize,
    required this.centered,
  });

  static const Color _translationGray = Color(0xFFC4CAD4);

  @override
  Widget build(BuildContext context) {
    final isInterlude = text.trim().isEmpty || text.trim() == '♪';
    final trans = isInterlude ? null : translation?.trim();
    final progress = trans == null || trans.isEmpty
        ? 0.0
        : translationProgress.clamp(0.0, 1.0);
    return Transform.translate(
      offset: Offset(0, -fontSize * 0.3 * progress),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          crossAxisAlignment: centered
              ? CrossAxisAlignment.center
              : CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              isInterlude ? '•  •  •' : text,
              textAlign: centered ? TextAlign.center : TextAlign.start,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w600,
                color: Colors.white.withValues(alpha: opacity),
                letterSpacing: -0.2,
                height: 1.3,
                leadingDistribution: TextLeadingDistribution.even,
              ),
            ),
            if (progress > 0)
              Align(
                alignment: centered ? Alignment.topCenter : Alignment.topLeft,
                heightFactor: progress,
                child: Padding(
                  padding: EdgeInsets.only(top: fontSize * 0.18),
                  child: Transform.translate(
                    offset: Offset(0, fontSize * 0.18 * (1 - progress)),
                    child: Text(
                      trans!,
                      textAlign: centered ? TextAlign.center : TextAlign.start,
                      style: TextStyle(
                        fontSize: fontSize * 0.56,
                        fontWeight: FontWeight.w600,
                        color: _translationGray.withValues(
                          alpha: opacity * 0.62 * progress,
                        ),
                        letterSpacing: -0.1,
                        height: 1.25,
                        leadingDistribution: TextLeadingDistribution.even,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The triple of values the animation interpolates (classic mode).
@immutable
class _LineVisual {
  final double blur;
  final double opacity;
  final double scale;

  const _LineVisual(this.blur, this.opacity, this.scale);

  @override
  bool operator ==(Object other) =>
      other is _LineVisual &&
      other.blur == blur &&
      other.opacity == opacity &&
      other.scale == scale;

  @override
  int get hashCode => Object.hash(blur, opacity, scale);
}

class _LineVisualTween extends Tween<_LineVisual> {
  _LineVisualTween({required _LineVisual end}) : super(begin: end, end: end);

  @override
  _LineVisual lerp(double t) {
    final a = begin!, b = end!;
    return _LineVisual(
      lerpDouble(a.blur, b.blur, t)!,
      lerpDouble(a.opacity, b.opacity, t)!,
      lerpDouble(a.scale, b.scale, t)!,
    );
  }
}
