import 'dart:ui' show PathMetric;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../l10n/l10n.dart';
import '../../../../models/watch_feed.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../navigation/app_routes.dart';
import '../../../widgets/cover_image.dart';

/// Watch-feed entry point in the action row of artist / album / playlist pages
/// (mirrors the official desktop web desktop-watch-feed-entity-button).
///
/// Shown only when the entity actually has a video feed (the first page is
/// prefetched on first build and reused on open; desktop opens a modal layer,
/// narrow screens push a full-screen vertical swipe page). A 38x48 transparent
/// button: a 30x40 portrait thumbnail (first Canvas frame of the first item, or
/// the cover, radius 4), with a one-off border sweep animation when it appears;
/// on hover it gets a dark overlay and a play icon.
class WatchFeedEntityButton extends StatefulWidget {
  const WatchFeedEntityButton({
    super.key,
    required this.feedUri,
    required this.name,
  });

  /// `spotify:watch-feed:{artist|album|playlist}:<id>`
  final String feedUri;

  /// Entity name (used for the tooltip and the feed title).
  final String name;

  /// Maps an entity uri (`spotify:artist:xxx` etc.) to its feed uri; returns
  /// null for unsupported types.
  static String? feedUriFor(String entityUri) {
    final parts = entityUri.split(':');
    if (parts.length != 3 || parts.first != 'spotify') return null;
    const kinds = {'artist', 'album', 'playlist'};
    if (!kinds.contains(parts[1]) || parts[2].isEmpty) return null;
    return 'spotify:watch-feed:${parts[1]}:${parts[2]}';
  }

  @override
  State<WatchFeedEntityButton> createState() => _WatchFeedEntityButtonState();
}

class _WatchFeedEntityButtonState extends State<WatchFeedEntityButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _border;
  bool _hover = false;
  bool _requested = false;

  @override
  void initState() {
    super.initState();
    _border = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    );
  }

  @override
  void dispose() {
    _border.dispose();
    super.dispose();
  }

  void _request() {
    if (_requested) return;
    _requested = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        context.read<SpotifyProvider?>()?.loadEntityFeed(widget.feedUri);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    _request();
    final page = context.select<SpotifyProvider?, WatchFeedEntityPage?>(
      (p) => p?.entityFeedFor(widget.feedUri),
    );
    if (page == null || page.items.isEmpty) return const SizedBox.shrink();
    if (!_border.isAnimating && _border.value == 0) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _border.value = 1;
      } else {
        _border.forward();
      }
    }
    final thumbnail = page.items.first.visual.imageUrl;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Tooltip(
        message: context.l10n.watchFeedEntityTooltip(widget.name),
        child: MouseRegion(
          cursor: SystemMouseCursors.click,
          onEnter: (_) => setState(() => _hover = true),
          onExit: (_) => setState(() => _hover = false),
          child: GestureDetector(
            key: const Key('watch-feed-entity-button'),
            onTap: () => AppRoutes.openWatchFeed(
              context,
              widget.feedUri,
              title: widget.name,
              initialPage: page,
            ),
            child: SizedBox(
              width: 38,
              height: 48,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: CustomPaint(painter: _BorderSweepPainter(_border)),
                  ),
                  Positioned(
                    left: 4,
                    top: 4,
                    width: 30,
                    height: 40,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          thumbnail.isEmpty
                              ? const ColoredBox(
                                  color: Color(0xFF2A2A2A),
                                  child: Icon(
                                    Icons.video_library_outlined,
                                    size: 16,
                                    color: Colors.white70,
                                  ),
                                )
                              : CoverImage(url: thumbnail),
                          AnimatedOpacity(
                            opacity: _hover ? 1 : 0,
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeOut,
                            child: const ColoredBox(
                              color: Color(0xCC121212),
                              child: Icon(
                                Icons.play_arrow_rounded,
                                size: 20,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One-off border sweep: a white stroke travels once around the rounded rect,
/// then fades to a persistent light grey (the official app uses the
/// watch-feed-entry-point-border Lottie, played once without looping).
class _BorderSweepPainter extends CustomPainter {
  _BorderSweepPainter(this.progress) : super(repaint: progress);

  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0) return;
    final rrect = RRect.fromRectAndRadius(
      (Offset.zero & size).deflate(1),
      const Radius.circular(6),
    );
    final path = Path()..addRRect(rrect);
    final draw = (t / 0.8).clamp(0.0, 1.0);
    final settle = ((t - 0.8) / 0.2).clamp(0.0, 1.0);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = Color.lerp(Colors.white, const Color(0x4DFFFFFF), settle)!;
    for (final PathMetric metric in path.computeMetrics()) {
      canvas.drawPath(metric.extractPath(0, metric.length * draw), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BorderSweepPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
