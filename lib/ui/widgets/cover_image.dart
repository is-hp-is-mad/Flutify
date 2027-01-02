import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../../core/platform/tv_performance.dart';
import '../../core/render/clip_safe_fill.dart';

/// Shared image widget for covers / avatars.
///
/// Performance: sets memCacheWidth to the actual display size x device pixel
/// ratio, so a 44dp thumbnail no longer decodes the full 600px original,
/// noticeably cutting memory use and decode time.
class CoverImage extends StatelessWidget {
  final String url;

  /// Display side length (dp). When null, the parent's width constraint is
  /// taken via LayoutBuilder.
  final double? size;

  /// Reference side length (dp) for the decode cache. Pin it while a cover
  /// animates its scale (flights, lyrics thumbnail switches) so changing layout
  /// sizes don't trigger repeated decodes; large covers (>= 240dp) keep the
  /// original resolution.
  final double? cacheSize;
  final BorderRadius? borderRadius;
  final bool circular;
  final IconData placeholderIcon;
  final FilterQuality? filterQuality;

  const CoverImage({
    super.key,
    required this.url,
    this.size,
    this.cacheSize,
    this.borderRadius,
    this.circular = false,
    this.placeholderIcon = Icons.music_note_rounded,
    this.filterQuality,
  });

  @override
  Widget build(BuildContext context) {
    Widget child = size != null
        ? SizedBox(width: size, height: size, child: _buildImage(context, size))
        : LayoutBuilder(
            builder: (context, constraints) => _buildImage(
              context,
              constraints.maxWidth.isFinite ? constraints.maxWidth : null,
            ),
          );

    if (circular) {
      child = ClipOval(child: child);
    } else if (borderRadius != null) {
      child = ClipRRect(borderRadius: borderRadius!, child: child);
    }
    return child;
  }

  Widget _buildImage(BuildContext context, double? logicalWidth) {
    final colorScheme = Theme.of(context).colorScheme;
    final placeholder = ColoredBox(
      color: clipSafeFill(colorScheme.surfaceContainerHigh),
      child: Center(
        child: Icon(
          placeholderIcon,
          color: colorScheme.onSurfaceVariant.withAlpha(120),
        ),
      ),
    );

    if (url.isEmpty) return placeholder;

    // The fade-in is driven by a Ticker. When the cover's subtree is paused by
    // TickerMode (e.g. the small cover in the lyrics view), the fade-in stops
    // at transparent while the old image is removed immediately, leaving only
    // the dark placeholder after a track change. Show the new image directly
    // while paused.
    final fadeIn = TickerMode.valuesOf(context).enabled && !TvPerformance.isLow
        ? const Duration(milliseconds: 150)
        : Duration.zero;

    // CachedNetworkImage defaults to FilterQuality.low (single bilinear
    // sampling without mipmaps): large covers (e.g. the expanded player screen
    // scaling a 640px original to 1000+ physical pixels) look noticeably
    // blurry, so use bicubic sampling. Thumbnails and shrinking animations use
    // medium with hardware mipmaps to avoid jaggies and blur.
    final effectiveQuality = TvPerformance.isLow
        ? FilterQuality.low
        : filterQuality ??
              ((logicalWidth == null || logicalWidth >= 160)
                  ? FilterQuality.high
                  : FilterQuality.medium);

    return CachedNetworkImage(
      imageUrl: url,
      fit: BoxFit.cover,
      filterQuality: effectiveQuality,
      memCacheWidth: _cacheWidth(context, cacheSize ?? logicalWidth),
      fadeInDuration: fadeIn,
      fadeOutDuration: Duration.zero,
      placeholder: (_, _) =>
          ColoredBox(color: clipSafeFill(colorScheme.surfaceContainerHigh)),
      errorWidget: (_, _, _) => placeholder,
    );
  }

  /// Small thumbnails decode at 1.5x display pixels rounded to 64px; large
  /// covers (>= 240dp) decode the original directly (e.g. Spotify's 640px),
  /// keeping all the detail and letting the album page, cover flights and the
  /// player screen hit the same memory cache without decoding again.
  int? _cacheWidth(BuildContext context, double? logicalWidth) {
    if (TvPerformance.isLow) {
      // Exactly what is needed, and for a full HD picture at most
      final px =
          (logicalWidth ?? 320) *
          math.min(MediaQuery.devicePixelRatioOf(context), 2);
      return math.min(((px / 64).ceil() * 64), 640);
    }
    if (logicalWidth == null || logicalWidth <= 0 || logicalWidth >= 240) {
      return null;
    }
    final px = logicalWidth * MediaQuery.devicePixelRatioOf(context) * 1.5;
    return ((px / 64).ceil() * 64);
  }
}
