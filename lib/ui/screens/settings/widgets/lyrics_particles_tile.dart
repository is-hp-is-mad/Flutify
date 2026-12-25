import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/lyrics_particles.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../../theme/md3e_typography.dart';
import '../../../widgets/lyrics_particles/particle_sprites.dart';
import '../../../widgets/super_screen/super_line_text.dart';
import 'settings_section.dart';
import 'settings_slider_tile.dart';

/// How densely particles fill the words of word-by-word lyrics, and what they
/// look like. The lyrics screen, the super screen and the taskbar lyrics each
/// keep their own choice.
class LyricsParticlesTile extends StatelessWidget {
  final LyricsParticles selected;
  final ValueChanged<LyricsParticles> onChanged;

  /// How large the lyrics are where this applies.
  final double previewFontSize;

  const LyricsParticlesTile({
    super.key,
    required this.selected,
    required this.onChanged,
    this.previewFontSize = 38,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SettingsSliderTile(
          title: l10n.lyricsParticlesTitle,
          subtitle: l10n.lyricsParticlesSubtitle,
          value: selected.density.toDouble(),
          max: LyricsParticles.maxDensity.toDouble(),
          divisions: LyricsParticles.maxDensity,
          labelOf: (v) =>
              v.round() == 0 ? l10n.lyricsParticlesOff : '${v.round()}%',
          onChanged: (v) => onChanged(selected.copyWith(density: v.round())),
          thumbPreview: (context, v) => LyricsParticlesPreview(
            particles: selected.copyWith(density: v.round()),
            fontSize: previewFontSize,
          ),
          thumbPreviewTrigger: selected.kind,
        ),
        if (selected.visible)
          SettingsTile(
            title: l10n.lyricsParticlesKind,
            below: _KindPicker(
              selected: selected.kind,
              onChanged: (kind) => onChanged(selected.copyWith(kind: kind)),
            ),
          ),
      ],
    );
  }
}

class _KindPicker extends StatelessWidget {
  final LyricsParticleKind selected;
  final ValueChanged<LyricsParticleKind> onChanged;

  const _KindPicker({required this.selected, required this.onChanged});

  static const double _gap = 8;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = context.tokens.radius(12);
    const kinds = LyricsParticleKind.values;

    Widget choice(LyricsParticleKind kind) {
      final chosen = kind == selected;
      final color = chosen ? scheme.onPrimary : scheme.onSurfaceVariant;
      return Semantics(
        button: true,
        selected: chosen,
        child: Material(
          color: chosen ? scheme.primary : scheme.surfaceContainerHighest,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            mouseCursor: SystemMouseCursors.click,
            onTap: () => onChanged(kind),
            child: SizedBox(
              height: 40,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CustomPaint(
                    size: const Size.square(16),
                    painter: _KindIcon(kind, color),
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      switch (kind) {
                        LyricsParticleKind.specks => l10n.lyricsParticlesSpecks,
                        LyricsParticleKind.snow => l10n.lyricsParticlesSnow,
                        LyricsParticleKind.stars => l10n.lyricsParticlesStars,
                        LyricsParticleKind.petals => l10n.lyricsParticlesPetals,
                        LyricsParticleKind.bubbles =>
                          l10n.lyricsParticlesBubbles,
                        LyricsParticleKind.embers => l10n.lyricsParticlesEmbers,
                      },
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge?.copyWith(color: color),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    const perRow = 3;
    return Column(
      children: [
        for (var i = 0; i < kinds.length; i += perRow) ...[
          if (i > 0) const SizedBox(height: _gap),
          Row(
            children: [
              for (final (k, kind) in kinds.skip(i).take(perRow).indexed) ...[
                if (k > 0) const SizedBox(width: _gap),
                Expanded(child: choice(kind)),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

class _KindIcon extends CustomPainter {
  final LyricsParticleKind kind;
  final Color color;

  const _KindIcon(this.kind, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..translate(size.width / 2, size.height / 2)
      ..scale(size.shortestSide / 2);
    ParticleSprites.drawShape(canvas, kind, color);
  }

  @override
  bool shouldRepaint(_KindIcon oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}

/// A few words sung over and over the way the settings make them look.
class LyricsParticlesPreview extends StatefulWidget {
  final LyricsParticles particles;
  final double fontSize;

  const LyricsParticlesPreview({
    super.key,
    required this.particles,
    this.fontSize = 38,
  });

  static const Size size = Size(208, 92);

  @override
  State<LyricsParticlesPreview> createState() => _LyricsParticlesPreviewState();
}

class _LyricsParticlesPreviewState extends State<LyricsParticlesPreview>
    with SingleTickerProviderStateMixin {
  static const int _letterMs = 480;
  static const int _pauseMs = 700;
  static const int _fadeMs = 220;

  late final Ticker _ticker = createTicker(_onTick);
  final ValueNotifier<int> _ms = ValueNotifier(0);
  final ValueNotifier<double> _opacity = ValueNotifier(1);
  List<SuperWord> _words = const [];
  int _sungMs = 1;
  String _text = '';

  void _onTick(Duration elapsed) {
    final period = _sungMs + _pauseMs + _fadeMs;
    final ms = elapsed.inMilliseconds % period;
    _ms.value = ms;
    _opacity.value = ((period - ms) / _fadeMs).clamp(0.0, 1.0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final text = context.l10n.lyricsParticlesSample;
    if (text != _text) {
      _text = text;
      final letters = text.characters;
      _sungMs = letters.length * _letterMs;
      var at = 0;
      _words = [
        for (final (i, letter) in letters.indexed)
          SuperWord(
            start: at,
            end: at += letter.length,
            startMs: i * _letterMs,
            endMs: (i + 1) * _letterMs,
          ),
      ];
    }
    if (context.reduceMotion) {
      _ticker.stop();
      // Halfway, as finished words have no particles
      _ms.value = _sungMs * 5 ~/ 8;
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _ms.dispose();
    _opacity.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final radius = context.tokens.radius(20);
    // The finger or the bubble itself may cover the one in the row
    final density = widget.particles.density;
    return SizedBox.fromSize(
      size: LyricsParticlesPreview.size,
      child: DecoratedBox(
        decoration: BoxDecoration(
          // Like behind the lyrics, in light mode too
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF39405E), Color(0xFF1B1D2B)],
          ),
          borderRadius: radius,
          boxShadow: const [
            BoxShadow(
              color: Color(0x52000000),
              blurRadius: 18,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: ValueListenableBuilder(
                    valueListenable: _opacity,
                    builder: (context, opacity, child) =>
                        Opacity(opacity: opacity, child: child),
                    child: SuperLineText(
                      _text,
                      style: const TextStyle(
                        fontFamily: MD3ETypography.fontFamily,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                        height: 1.25,
                        leadingDistribution: TextLeadingDistribution.even,
                        decoration: TextDecoration.none,
                      ),
                      maxFontSize: widget.fontSize,
                      maxLines: 1,
                      words: _words,
                      positionMs: _ms,
                      particles: widget.particles,
                    ),
                  ),
                ),
              ),
              Text(
                density == 0 ? context.l10n.lyricsParticlesOff : '$density%',
                style: Theme.of(context).textTheme.labelMedium?.copyWith(
                  color: Colors.white70,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
