import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../../../models/lyrics_particles.dart';
import '../../../models/super_screen_settings.dart';
import '../../../services/super_screen/super_screen_state.dart';
import '../../../theme/md3e_typography.dart';
import 'super_line_text.dart';

/// The super screen: the current lyric line as large as the screen allows,
/// with the previous and next line, translation, cover, title, progress and
/// clock around it as chosen in the settings.
///
/// Shows [state] and nothing else: no providers and no plugins, because the
/// same widget also runs in the bare engine behind another display. The host
/// passes the flowing cover as [backdrop], drawn when the settings ask for it.
class SuperScreenView extends StatefulWidget {
  final SuperScreenState state;
  final Widget backdrop;

  /// Text shown while nothing plays.
  final String idleText;

  const SuperScreenView({
    super.key,
    required this.state,
    required this.backdrop,
    required this.idleText,
  });

  @override
  State<SuperScreenView> createState() => _SuperScreenViewState();
}

class _SuperScreenViewState extends State<SuperScreenView>
    with SingleTickerProviderStateMixin {
  /// How often the position is looked at while no word sweep needs every
  /// frame. A ticker would make the engine draw the whole window each time.
  static const Duration _interval = Duration(milliseconds: 80);

  late final Ticker _ticker = createTicker((_) => _update());
  Timer? _timer;

  /// Position for the word sweep.
  final ValueNotifier<int> _lyricsMs = ValueNotifier(0);

  /// Share of the track played so far.
  final ValueNotifier<double> _progress = ValueNotifier(0);
  int _index = -1;
  String _clock = '';

  SuperScreenState get _state => widget.state;

  @override
  void initState() {
    super.initState();
    _state.addListener(_onState);
    _read();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _schedule();
  }

  @override
  void didUpdateWidget(SuperScreenView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.state != widget.state) {
      oldWidget.state.removeListener(_onState);
      _state.addListener(_onState);
      _read();
      _schedule();
    }
  }

  @override
  void dispose() {
    _state.removeListener(_onState);
    _timer?.cancel();
    _ticker.dispose();
    _lyricsMs.dispose();
    _progress.dispose();
    super.dispose();
  }

  void _onState() {
    if (!mounted) return;
    setState(_read);
    _schedule();
  }

  /// Reads the position; returns whether something other than the sweep and
  /// the progress bar changed.
  bool _read() {
    final ms = _state.lyricsMs;
    _lyricsMs.value = ms;
    final duration = _state.track?.durationMs ?? 0;
    _progress.value = duration <= 0
        ? 0
        : (_state.positionMs / duration).clamp(0.0, 1.0);
    final index = _state.lineAt(ms);
    final now = TimeOfDay.now();
    final clock = '${now.hour}:${now.minute.toString().padLeft(2, '0')}';
    if (index == _index && clock == _clock) return false;
    _index = index;
    _clock = clock;
    return true;
  }

  void _update() {
    if (_read()) {
      setState(() {});
      _schedule();
    }
  }

  bool get _sweeps =>
      _state.karaoke &&
      _state.playing &&
      _index >= 0 &&
      _index < _state.lines.length &&
      _state.lines[_index].hasWordTimings;

  void _schedule() {
    final visible = TickerMode.valuesOf(context).enabled;
    if (visible && _sweeps) {
      _timer?.cancel();
      _timer = null;
      if (!_ticker.isActive) unawaited(_ticker.start());
      return;
    }
    _ticker.stop();
    final needed = visible && (_state.playing || _state.settings.clockVisible);
    if (!needed) {
      _timer?.cancel();
      _timer = null;
    } else {
      _timer ??= Timer.periodic(_interval, (_) => _update());
    }
  }

  /// The cover's color, made light enough to read as text.
  static Color _readable(int argb) {
    final hsl = HSLColor.fromColor(Color(argb));
    return hsl.withLightness(math.max(hsl.lightness, 0.8)).toColor();
  }

  Color _textColor(SuperScreenSettings settings) {
    final cover = _state.coverColor;
    return switch (settings.textColor) {
      SuperScreenTextColor.white => Colors.white,
      SuperScreenTextColor.cover =>
        cover == null ? Colors.white : _readable(cover),
      SuperScreenTextColor.accent => Color(_state.accent),
    };
  }

  Widget _background(SuperScreenSettings settings) {
    final cover = _state.coverColor;
    return switch (settings.background) {
      SuperScreenBackground.flow when _state.track != null => widget.backdrop,
      SuperScreenBackground.color when cover != null => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [
              Color(cover),
              Color.lerp(Color(cover), Colors.black, 0.6)!,
            ],
          ),
        ),
      ),
      _ => const ColoredBox(color: Colors.black),
    };
  }

  @override
  Widget build(BuildContext context) {
    final settings = _state.settings;
    final color = _textColor(settings);
    return Stack(
      fit: StackFit.expand,
      children: [
        _background(settings),
        if (settings.background != SuperScreenBackground.black)
          ColoredBox(color: Colors.black.withValues(alpha: settings.dim / 100)),
        LayoutBuilder(
          builder: (context, constraints) => Padding(
            padding: _padding(context, constraints.biggest),
            child: _content(settings, color),
          ),
        ),
      ],
    );
  }

  /// The margin setting on top of what the system keeps free, and on a rear
  /// display at least the part that the cameras cover.
  EdgeInsets _padding(BuildContext context, Size size) {
    final settings = _state.settings;
    final margin = size.shortestSide * settings.margin / 100;
    final padding = MediaQuery.paddingOf(context) + EdgeInsets.all(margin);
    if (!_state.rear || size.width <= size.height) return padding;
    return padding.copyWith(
      left: math.max(padding.left, size.width * settings.rearInset / 100),
    );
  }

  Widget _content(SuperScreenSettings settings, Color color) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final track = _state.track;
        final bar = math.max(24.0, height * 0.12);
        final hasBar =
            settings.clockVisible ||
            (track != null &&
                (settings.titleVisible ||
                    (settings.coverVisible && _state.art != null)));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (hasBar)
              SizedBox(
                height: bar,
                child: _InfoBar(
                  state: _state,
                  clock: _clock,
                  color: color,
                  height: bar,
                ),
              ),
            Expanded(child: _lyrics(settings, color)),
            if (settings.progressVisible && track != null)
              Padding(
                padding: EdgeInsets.only(top: height * 0.02),
                child: SizedBox(
                  height: math.max(3, height * 0.008),
                  child: CustomPaint(
                    painter: _ProgressPainter(_progress, color),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _lyrics(SuperScreenSettings settings, Color color) {
    final lines = _state.lines;
    final track = _state.track;
    String at(int i) => i >= 0 && i < lines.length ? lines[i].words.trim() : '';
    final _Block block;
    if (track == null) {
      block = _Block(id: 'idle', text: widget.idleText);
    } else if (_index < 0 || _index >= lines.length) {
      // Before the first line, or no synced lyrics at all: the track itself.
      block = _Block(
        id: 'track:${track.title}',
        text: track.title,
        translation: track.artist,
        next: settings.nextVisible ? at(0) : '',
      );
    } else {
      final line = lines[_index];
      final words = _state.karaoke ? SuperWord.of(line) : const <SuperWord>[];
      block = _Block(
        id: 'line:$_index:${line.startTimeMs}',
        text: line.words.trim().isEmpty ? '♪' : line.words,
        translation: settings.translationVisible ? line.translation : '',
        previous: settings.previousVisible ? at(_index - 1) : '',
        // It would give away words that haven't been sung.
        next:
            settings.nextVisible && !(settings.revealWords && words.isNotEmpty)
            ? at(_index + 1)
            : '',
        words: words,
      );
    }
    final animation = _state.reduceMotion
        ? SuperScreenAnimation.none
        : settings.animation;
    return AnimatedSwitcher(
      duration: animation == SuperScreenAnimation.none
          ? Duration.zero
          : const Duration(milliseconds: 420),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, t) => _transition(animation, child, t),
      layoutBuilder: (current, previous) =>
          Stack(fit: StackFit.expand, children: [...previous, ?current]),
      child: _BlockView(
        key: ValueKey(block.id),
        block: block,
        settings: settings,
        color: color,
        positionMs: _lyricsMs,
        particles: _state.reduceMotion
            ? LyricsParticles.off
            : settings.particles,
      ),
    );
  }

  static Widget _transition(
    SuperScreenAnimation animation,
    Widget child,
    Animation<double> t,
  ) {
    final faded = FadeTransition(opacity: t, child: child);
    return switch (animation) {
      SuperScreenAnimation.none => child,
      SuperScreenAnimation.fade => faded,
      SuperScreenAnimation.scale => ScaleTransition(
        scale: Tween(begin: 0.86, end: 1.0).animate(t),
        child: faded,
      ),
      // The old line leaves upwards while the new one follows from below: the
      // switcher runs the same animation backwards for the old one.
      SuperScreenAnimation.slide => AnimatedBuilder(
        animation: t,
        child: faded,
        builder: (context, child) {
          final leaving =
              t.status == AnimationStatus.reverse ||
              t.status == AnimationStatus.dismissed;
          return FractionalTranslation(
            translation: Offset(0, (1 - t.value) * (leaving ? -0.22 : 0.22)),
            child: child,
          );
        },
      ),
    };
  }
}

/// What the lyrics area shows at one moment.
class _Block {
  final String id;
  final String text;
  final String translation;
  final String previous;
  final String next;
  final List<SuperWord> words;

  const _Block({
    required this.id,
    required this.text,
    this.translation = '',
    this.previous = '',
    this.next = '',
    this.words = const [],
  });
}

class _BlockView extends StatelessWidget {
  final _Block block;
  final SuperScreenSettings settings;
  final Color color;
  final ValueNotifier<int> positionMs;
  final LyricsParticles particles;

  const _BlockView({
    super.key,
    required this.block,
    required this.settings,
    required this.color,
    required this.positionMs,
    required this.particles,
  });

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontFamily: MD3ETypography.fontFamily,
      fontWeight: switch (settings.weight) {
        SuperScreenWeight.regular => FontWeight.w500,
        SuperScreenWeight.bold => FontWeight.w700,
      },
      color: color,
      height: 1.25,
      leadingDistribution: TextLeadingDistribution.even,
      decoration: TextDecoration.none,
    );
    final soft = style.copyWith(
      color: color.withValues(alpha: 0.5),
      fontWeight: FontWeight.w500,
    );
    final (alignment, textAlign) = switch (settings.align) {
      SuperScreenAlign.left => (Alignment.centerLeft, TextAlign.left),
      SuperScreenAlign.center => (Alignment.center, TextAlign.center),
      SuperScreenAlign.right => (Alignment.centerRight, TextAlign.right),
    };
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final scale = settings.fontScale / 100;
        // Room for the lines around it comes first, the current line gets the
        // rest; enlarging the text never pushes the others off the screen.
        final side = math.min(height * 0.11 * scale, height * 0.16);
        final sideBox = side * 1.7;
        var free = height;
        if (block.previous.isNotEmpty) free -= sideBox;
        if (block.next.isNotEmpty) free -= sideBox;
        final translated = block.translation.trim().isNotEmpty;
        final translationBox = translated
            ? math.min(free * 0.32, side * 2.6)
            : 0.0;
        final main = math.max(0.0, free - translationBox);

        Widget line(
          String text,
          double box, {
          required TextStyle style,
          required double max,
          int? maxLines,
          List<SuperWord> words = const [],
        }) => ConstrainedBox(
          constraints: BoxConstraints(maxHeight: box),
          child: Align(
            alignment: alignment,
            heightFactor: 1,
            child: SuperLineText(
              text,
              style: style,
              maxFontSize: max,
              align: textAlign,
              maxLines: maxLines,
              words: words,
              dimColor: color.withValues(alpha: 0.38),
              positionMs: positionMs,
              particles: particles,
              reveal: settings.revealWords,
            ),
          ),
        );

        return Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (block.previous.isNotEmpty)
              SizedBox(
                height: sideBox,
                child: line(
                  block.previous,
                  sideBox,
                  style: soft,
                  max: side,
                  maxLines: 1,
                ),
              ),
            line(
              block.text,
              main,
              style: style,
              max: height * 0.34 * scale,
              words: block.words,
            ),
            if (translated)
              Padding(
                padding: EdgeInsets.only(top: translationBox * 0.08),
                child: line(
                  block.translation.trim(),
                  translationBox * 0.92,
                  style: soft.copyWith(color: color.withValues(alpha: 0.75)),
                  max: side * 1.05,
                  maxLines: 2,
                ),
              ),
            if (block.next.isNotEmpty)
              SizedBox(
                height: sideBox,
                child: line(
                  block.next,
                  sideBox,
                  style: soft,
                  max: side,
                  maxLines: 1,
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Cover, title and artist on one side, the clock on the other.
class _InfoBar extends StatelessWidget {
  final SuperScreenState state;
  final String clock;
  final Color color;
  final double height;

  const _InfoBar({
    required this.state,
    required this.clock,
    required this.color,
    required this.height,
  });

  @override
  Widget build(BuildContext context) {
    final settings = state.settings;
    final track = state.track;
    final art = state.art;
    final style = TextStyle(
      fontFamily: MD3ETypography.fontFamily,
      color: color.withValues(alpha: 0.85),
      fontSize: height * 0.36,
      fontWeight: FontWeight.w600,
      height: 1.25,
      leadingDistribution: TextLeadingDistribution.even,
      decoration: TextDecoration.none,
    );
    return Row(
      children: [
        if (settings.coverVisible && track != null && art != null) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(height * 0.16),
            child: Image.memory(
              art,
              width: height,
              height: height,
              cacheWidth: (height * MediaQuery.devicePixelRatioOf(context))
                  .round()
                  .clamp(1, 640),
              fit: BoxFit.cover,
              gaplessPlayback: true,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ),
          SizedBox(width: height * 0.24),
        ],
        Expanded(
          child: settings.titleVisible && track != null
              ? Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      track.title,
                      style: style,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                    ),
                    if (track.artist.isNotEmpty)
                      Text(
                        track.artist,
                        style: style.copyWith(
                          fontSize: height * 0.29,
                          fontWeight: FontWeight.w500,
                          color: color.withValues(alpha: 0.6),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textScaler: TextScaler.noScaling,
                      ),
                  ],
                )
              : const SizedBox.shrink(),
        ),
        if (settings.clockVisible)
          Text(
            clock,
            style: style.copyWith(
              fontSize: height * 0.5,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            textScaler: TextScaler.noScaling,
          ),
      ],
    );
  }
}

class _ProgressPainter extends CustomPainter {
  final ValueNotifier<double> progress;
  final Color color;

  _ProgressPainter(this.progress, this.color) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final radius = Radius.circular(size.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, radius),
      Paint()..color = color.withValues(alpha: 0.22),
    );
    final played = Size(
      math.max(size.height, size.width * progress.value),
      size.height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & played, radius),
      Paint()..color = color.withValues(alpha: 0.85),
    );
  }

  @override
  bool shouldRepaint(_ProgressPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}
