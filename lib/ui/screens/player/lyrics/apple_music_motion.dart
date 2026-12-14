import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/animation.dart';

/// Measured Apple Music 7.0 Android (`S0`, `C4011x`, `p244lc.y`) lyrics
/// choreography constants, decoupled focus curves, and breathing-dots math.
abstract final class AppleMusicMotion {
  /// Default line-synced cascade move duration (`750ms`).
  static const moveDuration = Duration(milliseconds: 750);

  /// Max cascade start delay (`delayMs(4) == 63ms`).
  static const int maxCascadeDelayMs = 63;

  /// Cascade & scale motion curve (`PathInterpolator(0.4, 0.1, 0.0, 1.0)`).
  static const moveCurve = Cubic(.4, .1, 0, 1);

  /// Focus alpha transition curve (`Cubic(0.39, 0.575, 0.565, 1.0)`).
  static const focusCurve = Cubic(.39, .575, .565, 1);

  /// Emphasis glow swell/decay curve (`PathInterpolator(0.25, 0.1, 0.25, 1.0)`).
  static const emphasisCurve = Cubic(.25, .1, .25, 1);

  /// Minimum silent gap to show instrumental breathing dots (`7000ms`).
  static const int minimumGapMs = 7000;

  /// Syllable/word sweep lookahead (`suggestWordOffset(-100)`).
  static const int wordLeadMs = 100;

  /// Default line-synced lookahead (`suggestLineOffset(-500)`).
  static const int lineLeadDefaultMs = 500;

  /// Gap-exit line lookahead (`suggestLineOffset(-1300)`).
  static const int lineLeadGapExitMs = 1300;

  /// Luminance & scale constants from Apple Music 7.0 `player_vibrant_*`.
  static const double activeAlpha = 0.94;
  static const double inactiveAlpha = 0.18;
  static const double browsingInactiveAlpha = 0.45;
  static const double bgVocalActiveAlpha = 0.35;
  static const double activeScale = 1.0;
  static const double inactiveScale = 0.98;

  /// Karaoke horizontal feather width (`30dp`).
  static const double featherWidthDp = 30.0;

  /// Karaoke per-word upward float target (`-2.0dp`).
  static const double syllableLiftDp = -2.0;

  /// Minimum duration of the per-word rise: from the moment it starts being
  /// sung, each word drifts up to the top over `max(1000ms, word duration)`, so
  /// long notes rise slowly along with them and short words don't pop up all at
  /// once.
  static const int floatMinDurationMs = 1000;

  /// Rise curve: ease-out (`cubic-bezier(0, 0, 0.58, 1)`), moving right away
  /// and slowing down as it nears the top.
  static const floatCurve = Cubic(0, 0, .58, 1);

  /// How long risen words take to settle back after the line loses focus
  /// (finishes together with the `600ms` deactivation).
  static const int floatSettleDurationMs = 600;

  /// Settle curve: reuses the line movement curve [moveCurve], with a gentle
  /// start and a soft landing.
  static const floatSettleCurve = moveCurve;

  /// When the logical size per device pixel is above the reciprocal of this
  /// threshold (i.e. a device scale `< 2.5`), rising words are drawn with
  /// sub-pixel translation: text rasterization snaps vertically to whole
  /// pixels, so a 2dp rise on 1x / 1.5x / 2x screens has only 2 to 4 steps and
  /// visibly jumps one step at a time.
  static const double smoothFloatMaxDeviceScale = 2.5;

  /// Rise progress of a word at [tMs] (`0..1`, with [floatCurve] applied).
  static double floatProgress(int tMs, int startMs, int durationMs) {
    if (tMs <= startMs) return 0;
    final dur = math.max(floatMinDurationMs, durationMs);
    return floatCurve.transform(((tMs - startMs) / dur).clamp(0.0, 1.0));
  }

  /// Max width ratio for solo duet vocal rows (`v1`/`v2`).
  static const double duetMaxWidthFactor = 0.85;

  /// Background vocal expand/collapse duration (`500ms`).
  static const Duration bgExpandDuration = Duration(milliseconds: 500);

  /// End-of-run trailing feather clearance duration (`500ms`).
  static const int endRunClearanceMs = 500;

  /// Line-exit rapid catch-up sweep duration (`250ms`).
  static const int exitCatchUpMs = 250;

  /// Sustained-word per-letter glow thresholds & peaks.
  static const int emphasisMinDurationMs = 1000;
  static const int emphasisMaxChars = 7;
  static const double emphasisMaxScale = 1.14;
  static const double emphasisShadowRadiusDp = 5.0;
  static const double emphasisShadowMaxAlpha = 0.50;

  /// Decoupled Activate timeline (`S0.V` + `BR`):
  /// - Scale: `0.98 -> 1.00`, delay `150ms`, duration `500ms`, [moveCurve]
  /// - Alpha: `0.18 -> 0.94`, delay `250ms`, duration `250ms`, [focusCurve]
  static const int activateScaleDelayMs = 150;
  static const int activateScaleDurationMs = 500;
  static const int activateAlphaDelayMs = 250;
  static const int activateAlphaDurationMs = 250;
  static const Duration activateDuration = Duration(milliseconds: 650);

  /// Decoupled Deactivate timeline (`S0.V` + `BR`):
  /// - Scale: `1.00 -> 0.98`, delay `50ms`, duration `350ms`, [moveCurve]
  /// - Alpha: `0.94 -> 0.18`, delay `250ms`, duration `350ms`, [focusCurve]
  static const int deactivateScaleDelayMs = 50;
  static const int deactivateScaleDurationMs = 350;
  static const int deactivateAlphaDelayMs = 250;
  static const int deactivateAlphaDurationMs = 350;
  static const Duration deactivateDuration = Duration(milliseconds: 600);

  static int delayMs(int distance) =>
      const [0, 25, 44, 56, 63][distance.clamp(0, 4)];

  static double remainingMove(
    int distance,
    double elapsedMs, {
    int moveDurationMs = 750,
  }) =>
      1 -
      moveCurve.transform(
        ((elapsedMs - delayMs(distance)) / math.max(1, moveDurationMs)).clamp(
          0,
          1,
        ),
      );

  /// Dynamic syllable transition duration & line lookahead (`480..750ms`)
  /// mapped linearly from `silentGapMs` clamped to `[200, 750]ms`.
  static int dynamicSyllableDurationMs(int silentGapMs) =>
      (480 + 270 * (silentGapMs.clamp(200, 750) - 200) / 550).round();

  static int leadMs({int? silentGapMs}) => silentGapMs == null
      ? lineLeadDefaultMs
      : dynamicSyllableDurationMs(silentGapMs);

  /// Unified line lookahead (`suggestLineOffset` magnitude) for both
  /// line-synced (`500ms` / `1300ms` on gap exit) and syllable-synced
  /// (`480..750ms` from `next.startTimeMs - curr.endTimeMs`) modes.
  static int lineLeadMs({
    int? silentGapMs,
    bool isSyllable = false,
    bool exitingGap = false,
  }) {
    if (exitingGap) return lineLeadGapExitMs;
    if (silentGapMs != null) return dynamicSyllableDurationMs(silentGapMs);
    return isSyllable ? lineLeadDefaultMs : lineLeadDefaultMs;
  }

  /// Normalized `[0, 1]` scale progress during Activate at [elapsedMs].
  static double activateScaleProgress(double elapsedMs) => moveCurve.transform(
    ((elapsedMs - activateScaleDelayMs) / activateScaleDurationMs).clamp(
      0.0,
      1.0,
    ),
  );

  /// Normalized `[0, 1]` alpha progress during Activate at [elapsedMs].
  static double activateAlphaProgress(double elapsedMs) => focusCurve.transform(
    ((elapsedMs - activateAlphaDelayMs) / activateAlphaDurationMs).clamp(
      0.0,
      1.0,
    ),
  );

  /// Scale value (`0.98 -> 1.00`) during Activate at [elapsedMs].
  static double activateScale(double elapsedMs) =>
      lerpDouble(inactiveScale, activeScale, activateScaleProgress(elapsedMs))!;

  /// Alpha value (`0.18 -> 0.94`) during Activate at [elapsedMs].
  static double activateAlpha(double elapsedMs) =>
      lerpDouble(inactiveAlpha, activeAlpha, activateAlphaProgress(elapsedMs))!;

  /// Normalized `[0, 1]` scale progress during Deactivate at [elapsedMs].
  static double deactivateScaleProgress(double elapsedMs) =>
      moveCurve.transform(
        ((elapsedMs - deactivateScaleDelayMs) / deactivateScaleDurationMs)
            .clamp(0.0, 1.0),
      );

  /// Normalized `[0, 1]` alpha progress during Deactivate at [elapsedMs].
  static double deactivateAlphaProgress(double elapsedMs) =>
      focusCurve.transform(
        ((elapsedMs - deactivateAlphaDelayMs) / deactivateAlphaDurationMs)
            .clamp(0.0, 1.0),
      );

  /// Scale value (`1.00 -> 0.98`) during Deactivate at [elapsedMs].
  static double deactivateScale(double elapsedMs) => lerpDouble(
    activeScale,
    inactiveScale,
    deactivateScaleProgress(elapsedMs),
  )!;

  /// Alpha value (`0.94 -> 0.18`) during Deactivate at [elapsedMs].
  static double deactivateAlpha(double elapsedMs) => lerpDouble(
    activeAlpha,
    inactiveAlpha,
    deactivateAlphaProgress(elapsedMs),
  )!;

  static ({List<double> opacity, double scale, double fade}) dots(
    int elapsedMs,
    int gapMs, {
    bool reduceMotion = false,
  }) {
    final elapsed = elapsedMs.clamp(0, math.max(1, gapMs)).toInt();
    final e = math.max(1, gapMs - 800);
    final segment = ((e + 750) / 3).round();
    final exitStart = math.max(0, gapMs - 1300);
    const fillCurve = Cubic(0, .25, 1, .58);
    double fill(int i, int time) => fillCurve.transform(
      ((time - segment * i) / math.max(1, i == 2 ? e - segment * 2 : segment))
          .clamp(0, 1),
    );
    final opacity = [
      for (var i = 0; i < 3; i++)
        lerpDouble(
              inactiveAlpha,
              activeAlpha,
              i == 2 && elapsed >= exitStart
                  ? lerpDouble(
                      fill(i, exitStart),
                      1,
                      ((elapsed - exitStart) / 750).clamp(0, 1),
                    )!
                  : fill(i, elapsed),
            )! *
            (reduceMotion
                ? 1
                : math.pow(((elapsed - i * 50) / 750).clamp(0, 1), 2)),
    ];
    if (reduceMotion) return (opacity: opacity, scale: 1, fade: 1);
    final cycles = math.max(1, e ~/ 4000);
    double breathe(int time) {
      final phase = (time / (e / cycles)) % 1;
      final triangle = 1 - (2 * phase - 1).abs();
      return 1 + .2 * triangle * triangle * (3 - 2 * triangle);
    }

    var scale = breathe(elapsed);
    var fade = 1.0;
    if (elapsed >= exitStart) {
      final exit = elapsed - exitStart;
      if (exit < 750) {
        scale = lerpDouble(
          breathe(exitStart),
          1.2,
          emphasisCurve.transform(exit / 750),
        )!;
      } else {
        final t = const Cubic(
          .25,
          0,
          1,
          .2,
        ).transform(((exit - 750) / 250).clamp(0, 1));
        scale = lerpDouble(1.2, .5, t)!;
        fade = 1 - t;
      }
    }
    return (opacity: opacity, scale: scale, fade: fade);
  }
}
