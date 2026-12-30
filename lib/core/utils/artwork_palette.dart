import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io';
import 'dart:ui' as ui;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:material_color_utilities/quantize/quantizer_celebi.dart';
import 'package:material_color_utilities/score/score.dart';

typedef _ArtistColorNative =
    ffi.Int32 Function(
      ffi.Pointer<ffi.Uint8>,
      ffi.IntPtr,
      ffi.Uint32,
      ffi.Uint32,
      ffi.Pointer<ffi.Uint32>,
    );
typedef _ArtistColorDart =
    int Function(
      ffi.Pointer<ffi.Uint8>,
      int,
      int,
      int,
      ffi.Pointer<ffi.Uint32>,
    );

class _RustArtistPalette {
  static ffi.DynamicLibrary? _lib;
  static bool _failed = false;

  static ffi.DynamicLibrary? _open() {
    if (kIsWeb || _failed) return null;
    if (_lib != null) return _lib;
    try {
      if (Platform.isIOS) {
        _lib = ffi.DynamicLibrary.process();
        return _lib;
      }
      const stem = 'rust_lib_flutify';
      final candidates = <String>[
        if (Platform.isWindows) ...[
          '${File(Platform.resolvedExecutable).parent.path}${Platform.pathSeparator}$stem.dll',
          '$stem.dll',
        ] else if (Platform.isMacOS) ...[
          'rust_builder.framework/rust_builder',
          '$stem.framework/$stem',
          'lib$stem.dylib',
        ] else
          'lib$stem.so',
      ];
      for (final p in candidates) {
        try {
          _lib = ffi.DynamicLibrary.open(p);
          return _lib;
        } catch (_) {}
      }
    } catch (_) {}
    _failed = true;
    return null;
  }

  static ffi.Pointer<ffi.Uint8> _malloc(int n) {
    final crt = Platform.isWindows
        ? ffi.DynamicLibrary.open('ucrtbase.dll')
        : ffi.DynamicLibrary.process();
    return crt.lookupFunction<
      ffi.Pointer<ffi.Uint8> Function(ffi.IntPtr),
      ffi.Pointer<ffi.Uint8> Function(int)
    >('malloc')(n > 0 ? n : 1);
  }

  static void _free(ffi.Pointer<ffi.Uint8> p) {
    if (p == ffi.nullptr) return;
    final crt = Platform.isWindows
        ? ffi.DynamicLibrary.open('ucrtbase.dll')
        : ffi.DynamicLibrary.process();
    crt.lookupFunction<
      ffi.Void Function(ffi.Pointer<ffi.Uint8>),
      void Function(ffi.Pointer<ffi.Uint8>)
    >('free')(p);
  }

  /// Returns `(-1)` when native FFI is unavailable, `0` when image has no
  /// opaque pixels, or the extracted ARGB color (`> 0`).
  static int tryExtract(Uint8List rgba, int width, int height) {
    final lib = _open();
    if (lib == null) return -1;
    try {
      final fn = lib.lookupFunction<_ArtistColorNative, _ArtistColorDart>(
        'flutify_artist_photo_color',
      );
      final inPtr = rgba.isEmpty ? ffi.nullptr : _malloc(rgba.length);
      if (inPtr != ffi.nullptr) {
        inPtr.asTypedList(rgba.length).setAll(0, rgba);
      }
      final outPtr = _malloc(4).cast<ffi.Uint32>();
      try {
        final rc = fn(inPtr, rgba.length, width, height, outPtr);
        if (rc == 0) return outPtr.value;
        if (rc == 1) return 0;
        return -1;
      } finally {
        if (inPtr != ffi.nullptr) _free(inPtr);
        _free(outPtr.cast<ffi.Uint8>());
      }
    } catch (_) {
      return -1;
    }
  }
}

/// Extracts mood colors from album covers (the dynamic background of
/// Spotify's full-screen player / mini player).
///
/// Colors are extracted from a 112px thumbnail and cached by URL; concurrent
/// requests for the same URL are merged.
class ArtworkPalette {
  ArtworkPalette._();

  /// Images never load in widget tests, and fromImageProvider has an internal
  /// 5-second timeout timer that counts as a pending timer, so color
  /// extraction has to be disabled in tests.
  static bool enabled = true;

  static final Map<String, Color> _cache = {};
  static final Map<String, Future<Color?>> _pending = {};
  static final Map<String, Color> _dominantCache = {};
  static final Map<String, Future<Color?>> _dominantPending = {};
  static final Map<String, Color> _artistCache = {};
  static final Map<String, Future<Color?>> _artistPending = {};

  /// Test override for the album page dominant color. [resolveDominant] reads
  /// this first, regardless of [enabled].
  static final Map<String, Color> debugDominantOverrides = {};

  /// Test override for the raw artist header image color.
  /// [resolveArtistColor] reads this first, regardless of [enabled].
  static final Map<String, Color> debugArtistOverrides = {};

  static int _generation = 0;
  static void clear() {
    _generation++;
    _cache.clear();
    _pending.clear();
    _dominantCache.clear();
    _dominantPending.clear();
    _artistCache.clear();
    _artistPending.clear();
    debugDominantOverrides.clear();
    debugArtistOverrides.clear();
  }

  static Color? cached(String url) => _cache[url];

  static Future<Color?> resolve(String url) {
    if (!enabled || url.isEmpty) return Future.value(null);
    final hit = _cache[url];
    if (hit != null) return Future.value(hit);

    // The callback must have a block body, otherwise it returns the removed
    // Future itself and whenComplete ends up waiting on itself
    final generation = _generation;
    return _pending[url] ??= _extract(url, generation).whenComplete(() {
      if (generation == _generation) _pending.remove(url);
    });
  }

  static Future<Color?> _extract(String url, int generation) async {
    try {
      final scheme = await ColorScheme.fromImageProvider(
        provider: ResizeImage(
          CachedNetworkImageProvider(url),
          width: 112,
          height: 112,
        ),
        brightness: Brightness.dark,
      );
      final color = scheme.primaryContainer;
      if (generation == _generation) _cache[url] = color;
      return color;
    } catch (_) {
      return null;
    }
  }

  /// The cover's own dominant color, for the album page's OKLCH adjustments.
  ///
  /// Apple Music uses the server-side artwork `bgColor`, so the same cover
  /// keeps its base color regardless of light or dark theme. Spotify has no
  /// such field, so locally we use Celebi quantization and HCT scoring to find
  /// a representative color and hand it to `AlbumArtworkScheme`, which
  /// generates the dark and light backgrounds separately, rather than picking
  /// a dark or light color up front.
  static Color? cachedDominant(String url) =>
      debugDominantOverrides[url] ?? _dominantCache[url];

  static Future<Color?> resolveDominant(String url) {
    final override = debugDominantOverrides[url];
    if (override != null) return Future.value(override);
    if (!enabled || url.isEmpty) return Future.value(null);
    final hit = _dominantCache[url];
    if (hit != null) return Future.value(hit);

    final generation = _generation;
    return _dominantPending[url] ??= _extractDominant(url, generation)
        .whenComplete(() {
          if (generation == _generation) _dominantPending.remove(url);
        });
  }

  static Future<Color?> _extractDominant(String url, int generation) async {
    ui.Image? image;
    try {
      image = await _loadImage(
        ResizeImage(CachedNetworkImageProvider(url), width: 112, height: 112),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final color = bytes == null ? null : await dominantColor(bytes);
      if (color != null && generation == _generation) {
        _dominantCache[url] = color;
      }
      return color;
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
    }
  }

  static Future<ui.Image> _loadImage(ImageProvider provider) {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(
      const ImageConfiguration(size: Size(112, 112)),
    );
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        if (!completer.isCompleted) completer.complete(info.image);
        stream.removeListener(listener);
      },
      onError: (Object error, StackTrace? stack) {
        if (!completer.isCompleted) {
          completer.completeError(error, stack ?? StackTrace.empty);
        }
        stream.removeListener(listener);
      },
    );
    stream.addListener(listener);
    return completer.future.timeout(
      const Duration(seconds: 5),
      onTimeout: () {
        stream.removeListener(listener);
        throw TimeoutException('artwork dominant color');
      },
    );
  }

  /// Quantizes RGBA pixels into 128 colors, then scores them by cluster
  /// share, HCT chroma and the share of neighboring hues.
  ///
  /// Black, white and gray covers have no color that passes scoring; in that
  /// case the largest real color cluster is used instead of the scoring
  /// library's default Google Blue. Transparent pixels are excluded from
  /// quantization.
  @visibleForTesting
  static Future<Color?> dominantColor(ByteData data) async {
    final rgba = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final pixels = <int>[];
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      if (rgba[i + 3] < 128) continue;
      pixels.add(0xFF000000 | rgba[i] << 16 | rgba[i + 1] << 8 | rgba[i + 2]);
    }
    if (pixels.isEmpty) return null;

    final quantized = await QuantizerCelebi().quantize(pixels, 128);
    final colors = quantized.colorToCount;
    if (colors.isEmpty) return null;
    final fallback = colors.entries
        .reduce((best, entry) => entry.value > best.value ? entry : best)
        .key;
    final argb = Score.score(
      colors,
      desired: 1,
      fallbackColorARGB: fallback,
    ).first;
    return Color(argb);
  }

  /// Base background color of an artist header image (used by
  /// `ArtistArtworkScheme.from` when there is no Apple Music `bgColor`).
  ///
  /// Unlike [dominantColor], this does no portrait theme-color scoring and no
  /// up-front darkening: darkening is done in one place by
  /// `ArtistArtworkScheme.from` (`lum * 0.6` from `la.C5366a`). It also gives
  /// more background weight to the bottom and side edges of the photo, so the
  /// bottom of the header blends seamlessly into the page background.
  static Color? cachedArtistColor(String url) =>
      debugArtistOverrides[url] ??
      debugDominantOverrides[url] ??
      _artistCache[url];

  static Future<Color?> resolveArtistColor(String url) {
    final override = debugArtistOverrides[url] ?? debugDominantOverrides[url];
    if (override != null) return Future.value(override);
    if (!enabled || url.isEmpty) return Future.value(null);
    final hit = _artistCache[url];
    if (hit != null) return Future.value(hit);

    final generation = _generation;
    return _artistPending[url] ??= _extractArtistColor(url, generation)
        .whenComplete(() {
          if (generation == _generation) _artistPending.remove(url);
        });
  }

  static Future<Color?> _extractArtistColor(String url, int generation) async {
    ui.Image? image;
    try {
      image = await _loadImage(
        ResizeImage(CachedNetworkImageProvider(url), width: 112, height: 112),
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      final color = bytes == null
          ? null
          : artistPhotoColor(bytes, width: image.width, height: image.height);
      if (color != null && generation == _generation) {
        _artistCache[url] = color;
      }
      return color;
    } catch (_) {
      return null;
    } finally {
      image?.dispose();
    }
  }

  /// Buckets the artist photo into 5-bit bins weighted toward the edge /
  /// bottom background, picks the dominant background cluster, then computes
  /// its weighted mean color.
  @visibleForTesting
  static Color? artistPhotoColor(
    ByteData data, {
    int width = 112,
    int height = 112,
  }) {
    final pixels = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final nativeArgb = _RustArtistPalette.tryExtract(pixels, width, height);
    if (nativeArgb > 0) return Color(nativeArgb);
    if (nativeArgb == 0) return null;
    final totalPixels = pixels.length ~/ 4;
    if (totalPixels == 0) return null;
    final effectiveWidth = width > 0 ? width : 112;
    final effectiveHeight = height > 0
        ? height
        : (totalPixels / effectiveWidth).ceil().clamp(1, 4096);

    final weights = <int, double>{};
    final sumR = <int, double>{};
    final sumG = <int, double>{};
    final sumB = <int, double>{};

    for (var p = 0; p < totalPixels; p++) {
      final i = p * 4;
      if (pixels[i + 3] < 128) continue;
      final x = p % effectiveWidth;
      final y = p ~/ effectiveWidth;
      final nx = x / effectiveWidth;
      final ny = y / effectiveHeight;
      // The subject is usually centered; the background and the area that
      // meets the bottom are at the lower edge (ny >= 0.65) and the side
      // edges (nx <= 0.18 || nx >= 0.82)
      var w = 1.0;
      if (ny >= 0.65) w += 1.8;
      if (nx <= 0.18 || nx >= 0.82 || ny <= 0.12) w += 0.9;

      final r = pixels[i];
      final g = pixels[i + 1];
      final b = pixels[i + 2];
      // Coarse 4-bit buckets (16 levels) merge similar studio walls or stage
      // lighting gradients, then take the mean of the real pixels in a bucket
      final key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
      weights[key] = (weights[key] ?? 0) + w;
      sumR[key] = (sumR[key] ?? 0) + r * w;
      sumG[key] = (sumG[key] ?? 0) + g * w;
      sumB[key] = (sumB[key] ?? 0) + b * w;
    }
    if (weights.isEmpty) return null;

    var bestKey = 0;
    var bestScore = -1.0;
    weights.forEach((key, w) {
      final r = sumR[key]! / w;
      final g = sumG[key]! / w;
      final b = sumB[key]! / w;
      final maxCh = r > g ? (r > b ? r : b) : (g > b ? g : b);
      final minCh = r < g ? (r < b ? r : b) : (g < b ? g : b);
      final chromaBoost = 1.0 + ((maxCh - minCh) / 255.0) * 0.55;
      final score = w * chromaBoost;
      if (score > bestScore) {
        bestScore = score;
        bestKey = key;
      }
    });

    // Weighted-average the dominant bucket together with its 4-bit
    // neighborhood (Manhattan distance <= 2) to smooth out bucketing steps
    final br = (bestKey >> 8) & 15;
    final bg = (bestKey >> 4) & 15;
    final bb = bestKey & 15;
    var accW = 0.0, accR = 0.0, accG = 0.0, accB = 0.0;
    weights.forEach((key, w) {
      final kr = (key >> 8) & 15;
      final kg = (key >> 4) & 15;
      final kb = key & 15;
      final dist = (kr - br).abs() + (kg - bg).abs() + (kb - bb).abs();
      if (dist <= 2) {
        accW += w;
        accR += sumR[key]!;
        accG += sumG[key]!;
        accB += sumB[key]!;
      }
    });
    if (accW <= 0) return null;
    return Color.fromARGB(
      255,
      (accR / accW).round().clamp(0, 255),
      (accG / accW).round().clamp(0, 255),
      (accB / accW).round().clamp(0, 255),
    );
  }
}

/// Provides the mood color for a cover URL asynchronously; uses [fallback]
/// until extraction finishes.
class ArtworkColorBuilder extends StatefulWidget {
  final String imageUrl;
  final Color fallback;
  final Widget Function(BuildContext context, Color color) builder;

  const ArtworkColorBuilder({
    super.key,
    required this.imageUrl,
    required this.fallback,
    required this.builder,
  });

  @override
  State<ArtworkColorBuilder> createState() => _ArtworkColorBuilderState();
}

class _ArtworkColorBuilderState extends State<ArtworkColorBuilder> {
  Color? _color;

  @override
  void initState() {
    super.initState();
    _resolve();
  }

  @override
  void didUpdateWidget(ArtworkColorBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) _resolve();
  }

  void _resolve() {
    final url = widget.imageUrl;
    _color = ArtworkPalette.cached(url) ?? _color;
    if (ArtworkPalette.cached(url) != null) return;
    ArtworkPalette.resolve(url).then((color) {
      if (!mounted || widget.imageUrl != url || color == null) return;
      setState(() => _color = color);
    });
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(context, _color ?? widget.fallback);
}
