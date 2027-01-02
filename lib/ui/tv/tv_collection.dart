import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/utils/artwork_palette.dart';
import '../../l10n/formatters.dart';
import '../../l10n/l10n.dart';
import '../../models/track.dart';
import '../../providers/library_provider.dart';
import '../widgets/connect/equalizer_bars.dart';
import '../widgets/connect/now_playing_source.dart';
import '../widgets/cover_image.dart';
import 'tv_controls.dart';
import 'tv_lists.dart';
import 'tv_screen.dart';

/// A page about one thing that holds others, like a playlist: on the left
/// what it is and what can be done with it, on the right the list.
class TvCollection extends StatefulWidget {
  final String imageUrl;

  /// Drawn in place of a picture.
  final Widget? cover;
  final bool circular;
  final IconData icon;
  final String kind;
  final String title;
  final List<String> details;
  final List<TvButton> buttons;

  /// Changes when quite different buttons take over: the frame then starts on
  /// the first one.
  final Object? buttonSet;

  /// The list, or what to show while there is none.
  final int count;
  final double extent;
  final Widget Function(BuildContext context, int index, bool selected) builder;
  final ValueChanged<int> onOk;
  final ValueChanged<int>? onMenu;
  final ValueChanged<int>? onSelected;
  final bool Function(int index, AxisDirection direction)? onSideways;
  final int initial;
  final Widget? placeholder;

  /// How far a long list has loaded, below 0 when that isn't known; null when
  /// it is all there.
  final double? progress;

  /// Above the list, e.g. how many are chosen.
  final Widget? header;

  /// In place of the list, e.g. shelves. Has to bring its own zones, from
  /// column 1 on.
  final Widget? content;

  /// Starts on the list and not on the buttons.
  final bool listFirst;
  final String hint;

  const TvCollection({
    super.key,
    this.imageUrl = '',
    this.cover,
    this.circular = false,
    this.icon = Icons.queue_music_rounded,
    required this.kind,
    required this.title,
    this.details = const [],
    required this.buttons,
    this.buttonSet,
    this.count = 0,
    this.extent = TvTrackRow.height,
    required this.builder,
    required this.onOk,
    this.onMenu,
    this.onSelected,
    this.onSideways,
    this.initial = 0,
    this.placeholder,
    this.progress,
    this.header,
    this.content,
    this.listFirst = false,
    this.hint = '',
  });

  @override
  State<TvCollection> createState() => _TvCollectionState();
}

class _TvCollectionState extends State<TvCollection> {
  Color? _tint;

  @override
  void initState() {
    super.initState();
    _resolveTint();
  }

  @override
  void didUpdateWidget(TvCollection old) {
    super.didUpdateWidget(old);
    if (old.imageUrl != widget.imageUrl) _resolveTint();
  }

  void _resolveTint() {
    final url = widget.imageUrl;
    _tint = url.isEmpty ? null : ArtworkPalette.cachedDominant(url);
    if (url.isEmpty || _tint != null) return;
    ArtworkPalette.resolveDominant(url).then((color) {
      if (mounted && widget.imageUrl == url && color != null) {
        setState(() => _tint = color);
      }
    });
  }

  @override
  Widget build(BuildContext context) => TvScreen(
    tint: _tint,
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 318,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              TvMetrics.side,
              TvMetrics.top,
              20,
              TvMetrics.bottom,
            ),
            child: _aside(context),
          ),
        ),
        Expanded(child: widget.content ?? _list(context)),
      ],
    ),
  );

  Widget _aside(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final faint = TextStyle(
      fontSize: 15,
      height: 1.35,
      color: colors.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // The picture takes what the rest leaves
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 176, maxWidth: 176),
            child: AspectRatio(
              aspectRatio: 1,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(widget.circular ? 200 : 10),
                child:
                    widget.cover ??
                    CoverImage(
                      url: widget.imageUrl,
                      cacheSize: 176,
                      placeholderIcon: widget.icon,
                    ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(widget.kind, maxLines: 1, style: faint),
        TvTitle(widget.title, size: 24, maxLines: 2),
        for (final line in widget.details)
          if (line.isNotEmpty)
            Text(
              line,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: faint,
            ),
        const SizedBox(height: 16),
        TvButtons(
          key: ValueKey(widget.buttonSet),
          axis: Axis.vertical,
          priority: 10,
          buttons: widget.buttons,
        ),
      ],
    );
  }

  Widget _list(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (widget.count == 0) {
      return Padding(
        padding: const EdgeInsets.only(right: TvMetrics.side),
        child: widget.placeholder ?? const SizedBox.expand(),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.header case final header?)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              14,
              TvMetrics.top,
              TvMetrics.side,
              8,
            ),
            child: header,
          ),
        if (widget.progress case final progress?)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, TvMetrics.side, 0),
            child: LinearProgressIndicator(
              value: progress < 0 ? null : progress,
              minHeight: 3,
            ),
          ),
        Expanded(
          child: TvList(
            column: 1,
            priority: widget.listFirst ? 20 : 5,
            count: widget.count,
            extent: widget.extent,
            initial: widget.initial,
            padding: EdgeInsets.fromLTRB(
              0,
              widget.header == null && widget.progress == null
                  ? TvMetrics.top
                  : 8,
              TvMetrics.side,
              TvMetrics.bottom,
            ),
            builder: widget.builder,
            onOk: widget.onOk,
            onMenu: widget.onMenu,
            onSelected: widget.onSelected,
            onSideways: widget.onSideways,
          ),
        ),
        if (widget.hint.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, TvMetrics.side, 14),
            child: Text(
              widget.hint,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.3,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }
}

/// The background of a list's row.
class TvRowBox extends StatelessWidget {
  final bool selected;
  final Widget child;

  const TvRowBox({super.key, required this.selected, required this.child});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? TvLook.fill(context, selected: true) : null,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: child,
      ),
    ),
  );
}

/// A song in a list.
class TvTrackRow extends StatelessWidget {
  static const double height = 64;

  final SpotifyTrack track;
  final int index;
  final bool selected;
  final bool showCover;
  final bool showLiked;

  /// Shown when choosing several: whether this one is among them.
  final bool? checked;
  final String? subtitle;

  const TvTrackRow({
    super.key,
    required this.track,
    required this.index,
    required this.selected,
    this.showCover = true,
    this.showLiked = true,
    this.checked,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final (current, playing) = NowPlayingSource.trackState(context, track.id);
    final liked =
        showLiked &&
        context.select<LibraryProvider, bool>((l) => l.isLiked(track.id));
    final accent = Theme.of(context).colorScheme.primary;
    final ink = TvLook.ink(context, selected: selected);
    final faint = TvLook.faintInk(context, selected: selected);
    final checked = this.checked;
    return TvRowBox(
      selected: selected,
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Align(
              alignment: Alignment.centerLeft,
              child: checked != null
                  ? Icon(
                      checked
                          ? Icons.check_box_rounded
                          : Icons.check_box_outline_blank_rounded,
                      size: 25,
                      color: ink,
                    )
                  : current
                  ? EqualizerBars(
                      playing: playing,
                      color: selected ? ink : accent,
                      size: 20,
                    )
                  : Text(
                      '$index',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(fontSize: 16, color: faint),
                    ),
            ),
          ),
          if (showCover) ...[
            CoverImage(
              url: track.coverUrl,
              size: 46,
              borderRadius: BorderRadius.circular(6),
            ),
            const SizedBox(width: 14),
          ],
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  track.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 18,
                    height: 1.25,
                    fontWeight: FontWeight.w600,
                    color: current && !selected
                        ? accent
                        : track.isPlayable
                        ? ink
                        : faint,
                  ),
                ),
                Text(
                  subtitle ?? track.artistNames,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, height: 1.3, color: faint),
                ),
              ],
            ),
          ),
          if (liked)
            Padding(
              padding: const EdgeInsets.only(left: 12),
              child: Icon(
                Icons.favorite_rounded,
                size: 20,
                color: selected ? ink : accent,
              ),
            ),
          if (track.durationMs > 0)
            SizedBox(
              width: 62,
              child: Text(
                Formatters.formatDuration(
                  Duration(milliseconds: track.durationMs),
                ),
                textAlign: TextAlign.right,
                style: TextStyle(fontSize: 16, color: faint),
              ),
            ),
        ],
      ),
    );
  }
}

/// The cover of Liked Songs and other collections without a picture.
class TvIconCover extends StatelessWidget {
  final IconData icon;
  final Color color;

  const TvIconCover({super.key, required this.icon, required this.color});

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: color,
    child: Center(child: Icon(icon, size: 64, color: Colors.white)),
  );
}

/// What a list says when it couldn't be loaded.
TvMessage tvLoadFailed(BuildContext context, VoidCallback onRetry) => TvMessage(
  icon: Icons.wifi_off_rounded,
  title: context.l10n.detailLoadFailed,
  buttons: [
    TvButton(
      icon: Icons.refresh_rounded,
      label: context.l10n.commonRetry,
      onPressed: onRetry,
    ),
  ],
);
