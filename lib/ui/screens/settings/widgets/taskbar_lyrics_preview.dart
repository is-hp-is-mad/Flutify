import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/lyrics_particles.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../widgets/super_screen/super_line_text.dart';

/// Live preview of taskbar lyrics: a section of a Windows 11 taskbar (weather
/// widget + lyrics + centered icons); the sample lyrics scroll up a line every
/// few seconds, matching the real taskbar's line-change animation, and color /
/// opacity changes show immediately.
///
/// [lightTaskbar] decides whether a light or dark taskbar is simulated (taken
/// from the app theme; automatic coloring also picks black / white from it).
/// When [karaoke] is true, the current line simulates a per-word sweep (sung
/// part fully lit, unsung part dimmed, advancing smoothly from left to right).
class TaskbarLyricsPreview extends StatefulWidget {
  final Color color;
  final double opacity;
  final bool lightTaskbar;

  /// Font size multiplier (1.0 = default), scaled in sync with the native
  /// taskbar lyrics.
  final double fontScale;

  /// Per-word sweep (when rich lyrics and the per-word karaoke sweep are both
  /// on, the real taskbar draws a sweep over word-synced lyrics).
  final bool karaoke;

  /// Particles at the sweep.
  final LyricsParticles particles;

  const TaskbarLyricsPreview({
    super.key,
    required this.color,
    required this.opacity,
    required this.lightTaskbar,
    this.fontScale = 1.0,
    this.karaoke = false,
    this.particles = LyricsParticles.off,
  });

  @override
  State<TaskbarLyricsPreview> createState() => _TaskbarLyricsPreviewState();
}

class _TaskbarLyricsPreviewState extends State<TaskbarLyricsPreview> {
  static const Duration _interval = Duration(milliseconds: 2600);

  Timer? _timer;
  int _index = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(_interval, (_) => setState(() => _index++));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  /// Feather width of the sweep edge as a fraction of the line width
  /// (comparable to the soft transition of about one character on the native
  /// side).
  static const double _feather = 0.08;

  /// Per-word sweep illustration: from the moment it comes in, each line is
  /// swept left to right over most of its display time, with a soft sweep edge;
  /// the unsung part is dimmed to about 55% brightness, as on the native side.
  Widget _sweep(BuildContext context, Text text) {
    if (!widget.karaoke) return text;
    if (widget.particles.visible &&
        !context.reduceMotion &&
        !context.tokens.powerSaving) {
      return _ParticleLine(
        key: ValueKey(_index),
        text: text.data!,
        style: DefaultTextStyle.of(context).style.merge(text.style),
        particles: widget.particles,
        duration: _interval * 0.8,
      );
    }
    return TweenAnimationBuilder<double>(
      key: ValueKey(_index),
      tween: Tween(begin: 0, end: 1),
      duration: context.motion(_interval * 0.8),
      builder: (context, progress, child) {
        // The gradient center sweeps from half a feather width before the start
        // of the line to half a feather width past its end
        final edge = (1 + _feather) * progress - _feather / 2;
        final a = (edge - _feather / 2).clamp(0.0, 1.0);
        final b = (edge + _feather / 2).clamp(a, 1.0);
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (bounds) => LinearGradient(
            colors: const [
              Color(0xFFFFFFFF),
              Color(0xFFFFFFFF),
              Color(0x8CFFFFFF),
              Color(0x8CFFFFFF),
            ],
            stops: [0, a, b, 1],
          ).createShader(bounds),
          child: child,
        );
      },
      child: text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final lines = [
      l10n.taskbarLyricsPreviewLine1,
      l10n.taskbarLyricsPreviewLine2,
      l10n.taskbarLyricsPreviewLine3,
    ];
    final current = lines[_index % lines.length];
    final next = lines[(_index + 1) % lines.length];
    final light = widget.lightTaskbar;
    final surface = light ? const Color(0xFFEEEEF0) : const Color(0xFF1F1F22);
    final chrome = light ? Colors.black : Colors.white;
    final ink = widget.color.withValues(alpha: widget.opacity);

    return ClipRRect(
      borderRadius: BorderRadius.circular(context.tokens.corner(16)),
      child: Container(
        height: 56,
        decoration: BoxDecoration(
          color: surface,
          border: Border(
            top: BorderSide(color: chrome.withValues(alpha: 0.08)),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Row(
          children: [
            // Weather widget
            Icon(
              Icons.wb_cloudy_rounded,
              size: 20,
              color: chrome.withValues(alpha: 0.75),
            ),
            const SizedBox(width: 6),
            Text(
              '23°',
              style: TextStyle(
                color: chrome.withValues(alpha: 0.8),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(width: 16),
            // Lyrics: current line (large / bright) + next line (small / dim),
            // switching by scrolling up together
            Expanded(
              child: AnimatedSwitcher(
                duration: context.motion(const Duration(milliseconds: 300)),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeOutCubic,
                transitionBuilder: (child, animation) {
                  final incoming = child.key == ValueKey(_index);
                  final offset = Tween<Offset>(
                    begin: incoming
                        ? const Offset(0, 0.5)
                        : const Offset(0, -0.5),
                    end: Offset.zero,
                  ).animate(animation);
                  return ClipRect(
                    child: SlideTransition(
                      position: offset,
                      child: FadeTransition(opacity: animation, child: child),
                    ),
                  );
                },
                layoutBuilder: (current, previous) => Stack(
                  alignment: Alignment.centerLeft,
                  children: [...previous, ?current],
                ),
                child: Column(
                  key: ValueKey(_index),
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _sweep(
                      context,
                      Text(
                        current,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: ink,
                          fontSize: 14 * widget.fontScale,
                          fontWeight: FontWeight.w600,
                          height: 1.2,
                        ),
                      ),
                    ),
                    Text(
                      next,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: ink.withValues(alpha: ink.a * 0.55),
                        fontSize: 10.5 * widget.fontScale,
                        fontWeight: FontWeight.w600,
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 16),
            // Centered taskbar icons (illustrative)
            for (var i = 0; i < 4; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: chrome.withValues(alpha: i == 1 ? 0.22 : 0.1),
                  borderRadius: BorderRadius.circular(6),
                ),
              ),
            ],
            const Spacer(),
          ],
        ),
      ),
    );
  }
}

/// One line sung letter by letter over [duration], with particles.
class _ParticleLine extends StatefulWidget {
  final String text;
  final TextStyle style;
  final LyricsParticles particles;
  final Duration duration;

  const _ParticleLine({
    super.key,
    required this.text,
    required this.style,
    required this.particles,
    required this.duration,
  });

  @override
  State<_ParticleLine> createState() => _ParticleLineState();
}

class _ParticleLineState extends State<_ParticleLine>
    with SingleTickerProviderStateMixin {
  final ValueNotifier<int> _ms = ValueNotifier(0);
  late final Ticker _ticker = createTicker((elapsed) {
    _ms.value = elapsed.inMilliseconds;
    if (elapsed > widget.duration) _ticker.stop();
  });
  late final List<SuperWord> _words = () {
    final letters = widget.text.characters;
    final each = widget.duration.inMilliseconds / letters.length;
    var at = 0;
    return [
      for (final (i, letter) in letters.indexed)
        SuperWord(
          start: at,
          end: at += letter.length,
          startMs: (i * each).round(),
          endMs: ((i + 1) * each).round(),
        ),
    ];
  }();

  @override
  void initState() {
    super.initState();
    _ticker.start();
  }

  @override
  void dispose() {
    _ticker.dispose();
    _ms.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.style.fontSize ?? 14;
    final color = widget.style.color ?? Colors.white;
    return SizedBox(
      height: size * (widget.style.height ?? 1.2),
      child: Align(
        alignment: Alignment.centerLeft,
        child: SuperLineText(
          widget.text,
          style: widget.style,
          maxFontSize: size,
          align: TextAlign.left,
          maxLines: 1,
          words: _words,
          // As dim as on the native side
          dimColor: color.withValues(alpha: color.a * .55),
          positionMs: _ms,
          particles: widget.particles,
        ),
      ),
    );
  }
}
