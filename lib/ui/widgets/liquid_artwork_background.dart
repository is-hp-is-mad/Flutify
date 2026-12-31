import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/render/clip_safe_fill.dart';
import '../../services/audio/audio_rhythm.dart';
import '../../services/audio/track_rhythm.dart';
import 'liquid_artwork_painter.dart';
import 'rhythm_palette.dart';

/// The "flowing cover" background of the Apple Music lyrics page.
///
/// How: the same cover is scaled up into three copies rotating slowly at
/// different periods, a dimming layer is laid on top and the whole thing is
/// blurred with a large radius, giving a liquid gradient whose colors keep
/// flowing. The recipe matches the native Android background (drawing in
/// [LiquidArtworkPainter]); on a track change the new cover fades in over the
/// old one in 1 second, as on the native side.
///
/// Performance:
/// - The cover is decoded at 128px; with such a large blur radius the original
///   resolution is pointless;
/// - The blur is done on an offscreen canvas at 1/8 resolution and scaled up,
///   instead of a full-screen, full-resolution large blur every frame;
/// - The whole background is wrapped in a RepaintBoundary, so scrolling the
///   lyrics in front doesn't repaint it;
/// - When [animate] is false (playback paused) rotation stops, as in Apple
///   Music;
/// - With rotation periods of 70 seconds or more plus a large blur, 30fps and
///   60fps look identical, so the animation only advances at 30fps: every
///   background frame forces all glass above to resample, so halving the frame
///   rate halves the GPU load.
///
/// Rhythm ([rhythm]): while it's on and [animate], each 30fps tick also reads
/// the beats of the playing track ([RhythmFollower]): each beat lights up a
/// place of the background and swirls the covers ahead, and loudness changes
/// the flow speed. The beats come from what
/// Flutify is playing ([AudioRhythm], Windows) or, when that gives nothing
/// (macOS, Linux, older Windows), from Spotify's beat analysis lined up with
/// the playback position ([trackRhythm]). Without either it eases back to the
/// plain flow. When off, nothing is captured or computed.
class LiquidArtworkBackground extends StatefulWidget {
  final String imageUrl;

  /// Used instead of [imageUrl] where the cover is already at hand and no
  /// image cache is available (the super screen on another display).
  final ImageProvider<Object>? image;

  /// Background color while the cover hasn't loaded or failed to load; the
  /// native side uses pure black here.
  final Color fallback;
  final bool animate;

  /// Dimming strength: 50% black in the dark theme, 30% black in the light
  /// theme (same as native).
  final bool dark;

  /// Follow the beat of the playing track (see the class docs).
  final bool rhythm;

  /// Spotify's beat analysis lined up with playback, used while the audio
  /// itself gives no beat.
  final TrackRhythmClock? trackRhythm;

  const LiquidArtworkBackground({
    super.key,
    this.imageUrl = '',
    this.image,
    this.fallback = Colors.black,
    this.animate = true,
    this.dark = true,
    this.rhythm = false,
    this.trackRhythm,
  });

  /// Average luminance of the current flowing background (0~1, including the
  /// dimming layer); null while there is no cover. In soft glass mode the
  /// player screen's menus use it to pick a dark or light material.
  static final ValueNotifier<double?> luminance = ValueNotifier<double?>(null);

  /// For tests: replaces how cover pixels are read (default
  /// [ui.Image.toByteData]) to control the order of async completions.
  @visibleForTesting
  static Future<ByteData?> Function(ui.Image image)? debugReadPixels;

  /// For tests: how many backgrounds have their frame timer running.
  @visibleForTesting
  static int debugRunningTimers = 0;

  @override
  State<LiquidArtworkBackground> createState() =>
      _LiquidArtworkBackgroundState();
}

class _LiquidArtworkBackgroundState extends State<LiquidArtworkBackground>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  static const Duration _frameInterval = Duration(microseconds: 33333);
  static const Duration _fadeIn = Duration(milliseconds: 1000);

  /// The phase is advanced by a timer rather than a Ticker: a Ticker calls back
  /// on every vsync and schedules the next frame, so even if the callback skips
  /// updating, the engine still recomposites the whole window (all glass
  /// included), which on a 165Hz screen is 165 full-window repaints per second.
  /// A timer only makes the engine produce a frame when the phase actually
  /// changes.
  Timer? _timer;
  final Stopwatch _clock = Stopwatch();

  /// TickerMode turns off when the route is covered etc., which stops the flow
  /// just like a Ticker would.
  bool _tickerEnabled = true;

  /// Seconds flowed so far; the painter converts it into angles per layer
  /// period. Only changes to this notifier repaint the cover. Resuming after
  /// a pause continues from where it was.
  final ValueNotifier<double> _phase = ValueNotifier<double>(0);

  /// Clock reading of the previous tick, in microseconds.
  int _lastTickMicros = 0;

  /// Motion and light handed to the painter ([RhythmLook.still] while not
  /// following the rhythm).
  final ValueNotifier<RhythmLook> _look = ValueNotifier<RhythmLook>(
    RhythmLook.still,
  );

  /// Colors of the lights, easing towards those of the current cover.
  final ValueNotifier<RhythmPalette> _palette = ValueNotifier<RhythmPalette>(
    RhythmPalette.neutral,
  );
  RhythmPalette _coverPalette = RhythmPalette.neutral;
  final RhythmFollower _follower = RhythmFollower();
  final AudioRhythmReader _audio = AudioRhythmReader();
  bool _holdsRhythm = false;

  /// The covers turn. Off outside the lyrics view, where the timer only runs
  /// on until the last beat has faded.
  bool _flowing = false;
  int _paletteSteps = 0;

  /// False while the window is hidden or minimized: no flow, no capture.
  bool _foreground = true;

  /// Clock reading (microseconds) when the captured audio last had a beat
  /// reading; after 1.5 s without one the analysis takes over.
  int _audioLiveMicros = 0;

  /// Cover fade-in: 1 second, with the same curve as the native
  /// PathInterpolator(0, 0, .3, 1); the first cover is shown directly on a
  /// memory cache hit.
  late final AnimationController _fade = AnimationController(
    vsync: this,
    duration: _fadeIn,
  )..addStatusListener(_onFadeStatus);
  late final CurvedAnimation _fadeCurve = CurvedAnimation(
    parent: _fade,
    curve: const Cubic(0, 0, 0.3, 1),
  );

  /// The old cover kept under the new one on a track change, frozen at its
  /// phase at the moment of the change and released once the fade-in ends.
  ImageInfo? _previous;
  double _previousPhase = 0;

  ImageStream? _stream;
  ImageInfo? _artwork;
  late final ImageStreamListener _listener = ImageStreamListener(
    _onImage,
    onError: _onImageError,
  );

  /// A synchronous addListener is in progress: images delivered now come from
  /// the memory cache and aren't faded in.
  bool _resolvingSync = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final foreground =
        state != AppLifecycleState.hidden && state != AppLifecycleState.paused;
    if (foreground == _foreground) return;
    _foreground = foreground;
    _syncAnimation();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickerEnabled = TickerMode.valuesOf(context).enabled;
    _syncAnimation();
    _resolveImage();
  }

  @override
  void didUpdateWidget(LiquidArtworkBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.imageUrl != oldWidget.imageUrl ||
        widget.image != oldWidget.image) {
      _resolveImage();
    }
    // The dimming layer changed, so the published luminance must change too
    // (menu material and lyrics blend mode depend on it).
    final artwork = _artwork;
    if (widget.dark != oldWidget.dark && artwork != null) {
      _measure(artwork.image);
    }
    _syncAnimation();
  }

  // ---- Cover loading ----

  void _resolveImage() {
    final image =
        widget.image ??
        (widget.imageUrl.isEmpty
            ? null
            : CachedNetworkImageProvider(widget.imageUrl));
    if (image == null) {
      _setStream(null);
      return;
    }
    final provider = ResizeImage(image, width: 128);
    _setStream(provider.resolve(createLocalImageConfiguration(context)));
  }

  void _setStream(ImageStream? stream) {
    if (stream != null && stream.key == _stream?.key) return;
    _inLifecycle = true;
    _stream?.removeListener(_listener);
    // On a track change the old cover stays on screen until the new one arrives
    // and then cross-fades (same as native); only clear it when there's no new
    // cover to wait for (empty URL).
    if (stream == null) {
      _clearPrevious();
      _replaceArtwork(null);
      _fade.value = 0;
    }
    _stream = stream;
    _resolvingSync = true;
    stream?.addListener(_listener);
    _resolvingSync = false;
    _inLifecycle = false;
  }

  void _onImage(ImageInfo info, bool synchronousCall) {
    if (!mounted) {
      info.dispose();
      return;
    }
    _measure(info.image);
    final shown = _artwork;
    if (shown == null) {
      // First cover: show it directly on a synchronous cache hit, otherwise
      // fade in from black.
      _replaceArtwork(info);
      if (_resolvingSync || synchronousCall) {
        _fade.value = 1;
      } else {
        _fade.forward(from: 0);
      }
      return;
    }
    // Cover change: freeze the old cover at the current phase as the opaque
    // bottom layer and fade the new cover in over it.
    _clearPrevious();
    _previous = shown;
    _previousPhase = _phase.value;
    _artwork = info;
    if (!_inLifecycle) setState(() {});
    _fade.forward(from: 0);
  }

  /// Incremented on every sampling; reading pixels is async and only the latest
  /// sample's result is published, so when a cover change and a dark/light
  /// switch happen together, an earlier sample finishing later can't overwrite
  /// the newer luminance.
  int _measureGeneration = 0;

  /// Samples the average luminance of the cover (the 128px decoded image, every
  /// other pixel), multiplies in the dimming layer and publishes it to
  /// [LiquidArtworkBackground.luminance].
  Future<void> _measure(ui.Image image) async {
    final generation = ++_measureGeneration;
    final clone = image.clone();
    try {
      final read = LiquidArtworkBackground.debugReadPixels;
      final data = await (read != null
          ? read(clone)
          : clone.toByteData(format: ui.ImageByteFormat.rawRgba));
      if (data == null || !mounted || generation != _measureGeneration) {
        return;
      }
      var sum = 0.0;
      var n = 0;
      for (var i = 0; i + 3 < data.lengthInBytes; i += 4 * 7) {
        final c = Color.fromARGB(
          255,
          data.getUint8(i),
          data.getUint8(i + 1),
          data.getUint8(i + 2),
        );
        sum += c.computeLuminance();
        n++;
      }
      if (n == 0) return;
      _coverPalette = RhythmPalette.fromRgba(data);
      if (identical(_look.value, RhythmLook.still)) {
        _palette.value = _coverPalette;
      }
      final dim = widget.dark ? 0.5 : 0.3;
      LiquidArtworkBackground.luminance.value = sum / n * (1 - dim);
    } catch (_) {
      // If pixels can't be read, keep the previous value; menus fall back to
      // the app theme.
    } finally {
      clone.dispose();
    }
  }

  /// Load failure: only show the background color, matching the native
  /// setArtwork(null).
  void _onImageError(Object error, StackTrace? stackTrace) {
    _clearPrevious();
    _replaceArtwork(null);
  }

  void _onFadeStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _previous != null && mounted) {
      setState(_clearPrevious);
    }
  }

  void _clearPrevious() {
    _previous?.dispose();
    _previous = null;
  }

  /// The lifecycle methods (didChangeDependencies / didUpdateWidget / sync
  /// cache hits) rebuild anyway; only async callbacks need setState.
  void _replaceArtwork(ImageInfo? info) {
    if (!mounted) {
      info?.dispose();
      return;
    }
    final old = _artwork;
    _artwork = info;
    if (!_inLifecycle) setState(() {});
    old?.dispose();
  }

  bool _inLifecycle = false;

  // ---- Rotation animation ----

  void _syncAnimation() {
    final visible = _tickerEnabled && _foreground;
    _flowing = widget.animate && visible;
    if (!visible) _settleRhythm();
    // Leaving the lyrics stops the flow, but a beat still glowing has to fade
    // first: the frozen background would keep it lit behind the controls.
    if (_flowing || !identical(_look.value, RhythmLook.still)) {
      _start();
    } else {
      _stop();
    }
    // After _start, which restarts the clock this reads.
    _syncRhythm(_flowing && widget.rhythm);
  }

  /// Back to the plain look, with the lights of the current cover from the
  /// next beat on.
  void _settleRhythm() {
    _follower.reset();
    _look.value = RhythmLook.still;
    _palette.value = _coverPalette;
    _paletteSteps = 0;
  }

  void _syncRhythm(bool want) {
    if (want == _holdsRhythm) return;
    _holdsRhythm = want;
    if (want) {
      AudioRhythm.acquire();
      _audioLiveMicros = _clock.elapsedMicroseconds;
    } else {
      // The beat eases out in _tick instead of snapping back, which read as a
      // flash.
      AudioRhythm.release();
    }
  }

  void _start() {
    if (_timer != null) return;
    _clock
      ..reset()
      ..start();
    _lastTickMicros = 0;
    _timer = Timer.periodic(_frameInterval, (_) => _tick());
    LiquidArtworkBackground.debugRunningTimers++;
  }

  void _stop() {
    if (_timer == null) return;
    _timer!.cancel();
    _timer = null;
    LiquidArtworkBackground.debugRunningTimers--;
    _clock.stop();
  }

  void _tick() {
    final now = _clock.elapsedMicroseconds;
    final dt = Duration(microseconds: now - _lastTickMicros);
    _lastTickMicros = now;
    var speed = 1.0;
    if (_holdsRhythm || _follower.liveMix > 0.004) {
      // The nominal frame step keeps the pulse envelope independent of timer
      // jitter (and of the fake clock in widget tests).
      final reading = _holdsRhythm ? _currentReading(now) : RhythmSample.silent;
      speed = _follower.advance(_frameInterval, reading);
      if (!identical(_palette.value, _coverPalette)) {
        // About a second from one cover's colors to the next one's.
        _paletteSteps++;
        _palette.value = _paletteSteps >= 75
            ? _coverPalette
            : RhythmPalette.lerp(_palette.value, _coverPalette, 0.06);
      } else {
        _paletteSteps = 0;
      }
      if (_follower.liveMix <= 0.004) {
        // Eased out, or no beats to follow (yet): exactly the plain flow.
        if (_holdsRhythm) {
          _look.value = RhythmLook.still;
        } else {
          _settleRhythm();
        }
      } else {
        _look.value = _follower.look;
      }
    }
    if (_flowing) {
      _phase.value += dt.inMicroseconds / 1e6 * speed;
    } else if (identical(_look.value, RhythmLook.still)) {
      _stop();
    }
  }

  /// The captured audio's reading, or the analysis when the audio has given
  /// no beat for a while (or can't be captured on this system).
  RhythmSample _currentReading(int nowMicros) {
    final audio = _audio.read();
    if (audio.live) {
      _audioLiveMicros = nowMicros;
      return audio;
    }
    final clock = widget.trackRhythm;
    if (clock == null) return audio;
    if (!AudioRhythm.available || nowMicros - _audioLiveMicros > 1500000) {
      clock.demand();
    }
    return clock.hasRhythm ? clock.read() : audio;
  }

  @override
  void dispose() {
    _stream?.removeListener(_listener);
    _artwork?.dispose();
    _previous?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    _syncRhythm(false);
    _fadeCurve.dispose();
    _fade.dispose();
    _phase.dispose();
    _look.dispose();
    _palette.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RepaintBoundary(
      child: Stack(
        fit: StackFit.expand,
        children: [
          ColoredBox(color: clipSafeFill(widget.fallback)),
          CustomPaint(
            painter: LiquidArtworkPainter(
              phase: _phase,
              fade: _fadeCurve,
              image: _artwork?.image,
              previous: _previous?.image,
              previousPhase: _previousPhase,
              dark: widget.dark,
              rhythm: _look,
              palette: _palette,
            ),
          ),
        ],
      ),
    );
  }
}
