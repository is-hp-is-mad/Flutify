import 'dart:async';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/debug_toggles.dart';
import '../../core/perf_flags.dart';
import '../../core/platform/flutify_platform.dart';
import '../../services/audio/track_rhythm.dart';
import '../../theme/flutify_tokens.dart';
import 'rhythm_palette.dart';

/// A tiny native Canvas texture, enlarged by Flutter rather than blurred at
/// screen resolution. One instance owns artwork transitions across player tabs.
class AppleMusicBackground extends StatefulWidget {
  const AppleMusicBackground({
    super.key,
    required this.imageUrl,
    this.reducedEffects = false,
    this.dark = true,
    this.rhythm = false,
    this.trackRhythm,
  });

  final String imageUrl;
  final bool reducedEffects;

  /// Follow the beat of the playing track: the native side reads ExoPlayer's
  /// decoded audio (RhythmTap.kt) and analyses it only while this is true and
  /// the background is active.
  final bool rhythm;

  /// Spotify's beat analysis lined up with playback: while the decoded audio
  /// gives no beat (local files), Dart reads it about 30 times a second and
  /// pushes the readings to the native side.
  final TrackRhythmClock? trackRhythm;

  /// Dimming strength: dark is 50% black + 5% white, light is 30% black + 10%
  /// white (native side).
  final bool dark;

  @override
  State<AppleMusicBackground> createState() => _AppleMusicBackgroundState();
}

class _AppleMusicBackgroundState extends State<AppleMusicBackground>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('com.flutify/apple_music_background');
  int? _texture;
  ImageStream? _stream;
  ImageStreamListener? _listener;
  String? _loadedUrl;
  int _revision = 0;
  Uint8List? _bytes;
  RhythmPalette _palette = RhythmPalette.neutral;
  bool _imageReady = false;
  bool _foreground = true;
  bool _configurationScheduled = false;
  Map<String, Object>? _configuration;

  /// Pushes analysis readings while rhythm is on and a clock is attached.
  Timer? _rhythmPump;
  int _pumpTicks = 0;
  final Stopwatch _sinceNativeLive = Stopwatch();

  /// Last answer of the native side: the decoded audio drives the beat.
  bool _nativeLive = false;

  /// This device doesn't follow the beat (static mode): nothing to push.
  bool _nativeStatic = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    unawaited(_create());
  }

  Future<void> _send(String method, Map<String, Object?> arguments) async {
    try {
      await _channel.invokeMethod<void>(method, arguments);
    } on PlatformException {
      // A lost native surface must not take down playback or the lyrics UI.
    } on MissingPluginException {
      // Headless widget tests and unsupported runtimes keep the black fallback.
    }
  }

  Future<void> _create() async {
    if (!FlutifyPlatform.supportsNativeAppleMusicBackground) {
      _nativeStatic = true;
      return;
    }
    try {
      final id = await _channel.invokeMethod<int>('create');
      if (id == null) return;
      if (!mounted) {
        await _send('dispose', {'id': id});
        return;
      }
      setState(() => _texture = id);
      if (_imageReady) _sendArtwork(id);
      if (_configuration != null) {
        unawaited(_send('configure', {'id': id, ..._configuration!}));
      }
    } on PlatformException {
      // No native texture available: retain a readable, static background.
    } on MissingPluginException {
      // See _send.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _loadArtwork();
  }

  @override
  void didUpdateWidget(AppleMusicBackground oldWidget) {
    super.didUpdateWidget(oldWidget);
    _loadArtwork();
  }

  void _loadArtwork() {
    if (_loadedUrl == widget.imageUrl) return;
    _loadedUrl = widget.imageUrl;
    final revision = ++_revision;
    if (_listener != null) _stream?.removeListener(_listener!);
    _stream = null;
    _listener = null;
    _imageReady = false;
    if (widget.imageUrl.isEmpty) {
      _acceptArtwork(null, revision);
      return;
    }
    final provider = ResizeImage(
      CachedNetworkImageProvider(widget.imageUrl),
      width: 128,
      height: 128,
      policy: ResizeImagePolicy.fit,
    );
    _stream = provider.resolve(createLocalImageConfiguration(context));
    _listener = ImageStreamListener(
      (info, _) async {
        try {
          final data = await info.image.toByteData(
            format: ui.ImageByteFormat.png,
          );
          final pixels = await info.image.toByteData();
          _acceptArtwork(
            data?.buffer.asUint8List(),
            revision,
            pixels == null ? null : RhythmPalette.fromRgba(pixels),
          );
        } catch (_) {
          _acceptArtwork(null, revision);
        } finally {
          info.dispose();
        }
      },
      onError: (Object error, StackTrace? stack) =>
          _acceptArtwork(null, revision),
    );
    _stream!.addListener(_listener!);
  }

  void _acceptArtwork(
    Uint8List? bytes,
    int revision, [
    RhythmPalette? palette,
  ]) {
    if (!mounted || revision != _revision) return;
    _bytes = bytes;
    _palette = palette ?? RhythmPalette.neutral;
    _imageReady = true;
    final id = _texture;
    if (id != null) _sendArtwork(id);
  }

  void _sendArtwork(int id) {
    unawaited(
      _send('artwork', {
        'id': id,
        'bytes': _bytes,
        'lights': [for (final color in _palette.colors) color.toARGB32()],
        'lightStrength': _palette.strength,
      }),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (mounted) {
      setState(() => _foreground = state == AppLifecycleState.resumed);
      // Hidden/paused applications may never receive another frame. Stop the
      // worker now, and prevent a pending create() from replaying active=true.
      final configuration = _configuration;
      if (!_foreground &&
          configuration != null &&
          configuration['active'] != false) {
        _configuration = {...configuration, 'active': false, 'rhythm': false};
        if (_texture != null) {
          unawaited(_send('configure', {'id': _texture, ..._configuration!}));
        }
      }
    }
  }

  void _syncRhythmPump(bool want) {
    if (want == (_rhythmPump != null)) return;
    _rhythmPump?.cancel();
    _rhythmPump = null;
    if (!want) return;
    _pumpTicks = 0;
    // Give the decoded audio a moment before falling back to the analysis,
    // the first time and whenever it was driving the beat before; a track
    // already on the analysis (a local file) keeps it without a new wait.
    if (_nativeLive || !_sinceNativeLive.isRunning) {
      _sinceNativeLive
        ..reset()
        ..start();
    }
    _rhythmPump = Timer.periodic(
      const Duration(microseconds: 33333),
      (_) => _pumpRhythm(),
    );
  }

  void _pumpRhythm() {
    final clock = widget.trackRhythm;
    final id = _texture;
    if (clock == null || id == null) return;
    // About once a second: is ExoPlayer's decoded audio driving the beat?
    if (_pumpTicks++ % 30 == 0) unawaited(_checkNativeLive(id));
    if (_nativeStatic) return;
    if (!_nativeLive && _sinceNativeLive.elapsedMilliseconds > 1500) {
      clock.demand();
    }
    if (!clock.hasRhythm) return;
    // Read even while the decoded audio drives the beat, so the clock's last
    // reading stays current for when it stops.
    final reading = clock.read();
    if (_nativeLive || !reading.live) return;
    final message = {'id': id, 'beat': reading.beat, 'energy': reading.energy};
    unawaited(_send('rhythm', message));
  }

  Future<void> _checkNativeLive(int id) async {
    try {
      final state = await _channel.invokeMethod<int>('rhythmLive', {'id': id});
      _nativeStatic = state == -1;
      _nativeLive = state == 1;
      await _logRhythm(id, state ?? 0);
      if (_nativeLive) _sinceNativeLive.reset();
    } on PlatformException {
      // Keep using the analysis.
    } on MissingPluginException {
      // Headless widget tests: same.
    }
  }

  int? _loggedState;
  int _liveSeconds = 0;

  /// Where the beat comes from, and once per stretch of playback what the
  /// tracker found, for the diagnostic log: whether the background follows
  /// the music can't be told from a report otherwise.
  Future<void> _logRhythm(int id, int state) async {
    _liveSeconds = state == 1 ? _liveSeconds + 1 : 0;
    if (state != _loggedState) {
      _loggedState = state;
      debugPrint(
        '[rhythm] source=${switch (state) {
          1 => 'decoded audio',
          -1 => 'off (device too slow)',
          _ => 'waiting / beat analysis',
        }}',
      );
    }
    if (_liveSeconds != 12) return;
    final report = await _channel.invokeMethod<String>('rhythmReport', {
      'id': id,
    });
    debugPrint('[rhythm] $report');
  }

  @override
  void dispose() {
    _rhythmPump?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    if (_listener != null) _stream?.removeListener(_listener!);
    if (_texture != null) unawaited(_send('dispose', {'id': _texture}));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final density = MediaQuery.devicePixelRatioOf(context);
    final reducedMotion = context.reduceMotion;
    // Motion is off altogether, not just while something covers the lyrics.
    final still =
        reducedMotion ||
        PerfFlags.staticBackground ||
        DebugToggles.of(context).isOff(DebugToggle.flowingBackground) ||
        context.tokens.powerSaving;
    final active =
        _foreground &&
        TickerMode.valuesOf(context).enabled &&
        // Pause while the player screen is covered by a sheet such as the share
        // panel or the "⋯" menu: the background produces 24 to 30
        // frames a second, and every frame forces the sheet on top to re-blur
        // the whole background, which makes the pop-up animation drop frames.
        (ModalRoute.isCurrentOf(context) ?? true) &&
        !still;
    return ExcludeSemantics(
      child: IgnorePointer(
        child: LayoutBuilder(
          builder: (context, box) {
            final configuration = <String, Object>{
              'width': (box.maxWidth * density).round().clamp(1, 8192),
              'height': (box.maxHeight * density).round().clamp(1, 8192),
              'density': density,
              'active': active,
              'still': still,
              'reducedEffects': widget.reducedEffects,
              'reduceMotion': reducedMotion,
              'dark': widget.dark,
              'rhythm': widget.rhythm && active,
            };
            _syncRhythmPump(
              widget.rhythm && active && widget.trackRhythm != null,
            );
            if (!mapEquals(configuration, _configuration)) {
              _configuration = configuration;
              if (!_configurationScheduled) {
                _configurationScheduled = true;
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  _configurationScheduled = false;
                  if (mounted && _texture != null) {
                    unawaited(
                      _send('configure', {'id': _texture, ..._configuration!}),
                    );
                  }
                });
              }
            }
            // The native side paints a black base every frame and the texture
            // itself is opaque, so no extra black layer is needed underneath.
            // With only one texture layer left, the background fade-in when
            // tapping the capsule to open the player screen can draw the
            // texture with opacity directly, instead of rendering the whole
            // screen into an offscreen image every frame and fading that in.
            if (_texture == null) {
              return const ColoredBox(
                color: Colors.black,
                child: SizedBox.expand(),
              );
            }
            return Texture(
              textureId: _texture!,
              filterQuality: FilterQuality.low,
            );
          },
        ),
      ),
    );
  }
}
