import 'package:flutter/material.dart';

import '../../../../core/utils/artwork_palette.dart';
import '../../../../theme/flutify_tokens.dart';
import '../../../shell/shell_breakpoints.dart';
import '../../../widgets/cover_image.dart';
import '../../../widgets/hyper_surface.dart';

// Large header for the playlist / album / artist / podcast detail pages
// (Spotify's new desktop style).
//
// Playlists, artists, podcasts:
//   CollectionTintScope (extracts the cover's dominant color and passes the
//   tint down)
//     └ CustomScrollView
//         ├ CollectionHero (pinned header, collapses into a 64px title bar
//         │  on scroll)
//         └ CollectionHeroFade (action row background: carries the header
//            gradient on, fading into the page background)
//
// The album page does not use CollectionTintScope; instead
// [CollectionHero.pageColor] paints the whole page in the cover color.

/// Extracts the cover's dominant color once, shared by [CollectionHero] and
/// [CollectionHeroFade].
class CollectionTintScope extends StatelessWidget {
  final String imageUrl;

  /// Color used with no cover / before extraction finishes (e.g. the purple
  /// of "Liked Songs").
  final Color fallback;
  final Widget child;

  const CollectionTintScope({
    super.key,
    required this.imageUrl,
    required this.fallback,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    return ArtworkColorBuilder(
      imageUrl: imageUrl,
      fallback: fallback,
      builder: (context, color) =>
          CollectionTint(artColor: color, child: child),
    );
  }
}

/// Detail page tint. The extracted result is the dark-theme
/// primaryContainer (a darkish saturated color); here it is converted for
/// the current brightness into a background suitable for text.
class CollectionTint extends InheritedWidget {
  final Color artColor;

  const CollectionTint({
    super.key,
    required this.artColor,
    required super.child,
  });

  static Color? maybeOf(BuildContext context) {
    final tint = context.dependOnInheritedWidgetOfExactType<CollectionTint>();
    if (tint == null) return null;
    return toneFor(tint.artColor, Theme.of(context).brightness);
  }

  /// Header background: slightly darkened in the dark theme (with light
  /// text), lightened to a pastel in the light theme (with dark text).
  static Color toneFor(Color art, Brightness brightness) =>
      brightness == Brightness.dark
      ? Color.lerp(art, Colors.black, 0.05)!
      : Color.lerp(art, Colors.white, 0.45)!;

  /// Color at the header's bottom edge (already partway toward the page
  /// background); [CollectionHeroFade] continues the fade from here.
  static Color heroBottom(Color tone, ColorScheme scheme) =>
      Color.lerp(tone, scheme.surface, 0.35)!;

  @override
  bool updateShouldNotify(CollectionTint oldWidget) =>
      oldWidget.artColor != artColor;
}

/// Background of the action row (play / save / more): a gradient from the
/// header's bottom edge color to the page background, so the header's lower
/// edge has no hard line.
class CollectionHeroFade extends StatelessWidget {
  final Widget child;

  const CollectionHeroFade({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final tone = CollectionTint.maybeOf(context);
    if (tone == null) return child;
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            CollectionTint.heroBottom(tone, scheme).withAlpha(150),
            scheme.surface.withAlpha(0),
          ],
        ),
      ),
      child: child,
    );
  }
}

/// Pinned large header (Sliver).
///
/// - Wide (content area >= 600): a 232px cover on the left, with "type /
///   huge title / meta info" bottom-aligned on the right;
/// - Narrow (phone): cover centered, title and meta info below;
/// - Scrolling up fades the content out and collapses it into a 64px title
///   bar: cover-color background + [collapsedAction] (play button) + title;
/// - On mobile (non-desktop frame) a back button stays in the top-left; on
///   desktop the top bar handles going back.
class CollectionHero extends StatefulWidget {
  /// Small text above the title: playlist / album / single / artist.
  final String typeLabel;
  final String title;
  final String imageUrl;

  /// Widget that replaces the network cover (the gradient heart of "Liked
  /// Songs").
  final Widget? coverOverride;

  /// Artist avatars use a round cover.
  final bool circularCover;

  /// Meta info below the title (author / artist, year, song count and
  /// duration, etc.).
  final Widget? meta;

  /// Action on the left of the collapsed title bar (usually a 36-44px play
  /// button).
  final Widget? collapsedAction;

  /// Whole-page cover color. When given, the header gradient and the
  /// collapsed bar both use it instead of fading to the theme background.
  final Color? pageColor;

  const CollectionHero({
    super.key,
    required this.typeLabel,
    required this.title,
    required this.imageUrl,
    this.coverOverride,
    this.circularCover = false,
    this.meta,
    this.collapsedAction,
    this.pageColor,
  });

  @override
  State<CollectionHero> createState() => _CollectionHeroState();
}

/// Performance: SliverLayoutBuilder's constraints include the scroll offset,
/// so the builder is called on every scrolled frame. The same widget
/// instance is cached per width and returned directly while the width is
/// unchanged, letting the framework skip the whole header subtree.
/// The cache is invalidated only on build (when widget parameters or the
/// theme / media query it depends on change).
class _CollectionHeroState extends State<CollectionHero> {
  double? _cachedWidth;
  Widget? _cachedSliver;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tone =
        widget.pageColor ?? CollectionTint.maybeOf(context) ?? scheme.surface;
    final flat = widget.pageColor != null;
    final topPadding = MediaQuery.paddingOf(context).top;
    final inDesktopShell = ShellBreakpoints.isDesktop(
      MediaQuery.sizeOf(context).width,
    );
    final showBack =
        !inDesktopShell && (ModalRoute.of(context)?.canPop ?? false);
    _cachedSliver = null;

    return SliverLayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.crossAxisExtent;
        if (_cachedSliver != null && _cachedWidth == width) {
          return _cachedSliver!;
        }
        _cachedWidth = width;
        return _cachedSliver = SliverPersistentHeader(
          pinned: true,
          delegate: _HeroDelegate(
            hero: widget,
            tone: tone,
            flat: flat,
            wide: width >= 600,
            width: width,
            topPadding: topPadding,
            showBack: showBack,
          ),
        );
      },
    );
  }
}

class _HeroDelegate extends SliverPersistentHeaderDelegate {
  final CollectionHero hero;
  final Color tone;
  final bool flat;
  final bool wide;
  final double width;
  final double topPadding;
  final bool showBack;

  _HeroDelegate({
    required this.hero,
    required this.tone,
    required this.flat,
    required this.wide,
    required this.width,
    required this.topPadding,
    required this.showBack,
  });

  static const double _barHeight = 64;

  /// Cover side length in the wide layout: 192 for narrower content areas,
  /// so the title is not squeezed into a column.
  double get _wideCover => width >= 760 ? 232 : 192;

  @override
  double get minExtent => _barHeight + topPadding;

  @override
  double get maxExtent => wide ? _wideCover + 72 : topPadding + 400;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    final scheme = Theme.of(context).colorScheme;
    final range = maxExtent - minExtent;
    final t = range <= 0 ? 1.0 : (shrinkOffset / range).clamp(0.0, 1.0);
    // The content fades out first and the title bar fades in during the
    // second half; the two never show at the same time
    final contentOpacity = (1 - t * 1.6).clamp(0.0, 1.0);
    final barOpacity = ((t - 0.55) / 0.45).clamp(0.0, 1.0);

    final brightness = Theme.of(context).brightness;
    final barColor = flat
        ? tone
        : brightness == Brightness.dark
        ? Color.lerp(tone, Colors.black, 0.3)!
        : Color.lerp(tone, Colors.black, 0.08)!;
    final barForeground = flat
        ? scheme.onSurface
        : ThemeData.estimateBrightnessForColor(barColor) == Brightness.dark
        ? Colors.white
        : const Color(0xFF15161B);
    final bottom = flat ? tone : CollectionTint.heroBottom(tone, scheme);

    return ClipRect(
      child: Stack(
        fit: StackFit.expand,
        children: [
          // The background moves up and fades out with the content, and is
          // gone entirely once pinned, leaving room for the tinted glass
          // (otherwise it would become a solid block over the tracks below)
          Positioned(
            left: 0,
            right: 0,
            top: -shrinkOffset,
            height: maxExtent,
            child: Opacity(
              opacity: contentOpacity,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [tone, bottom],
                  ),
                ),
              ),
            ),
          ),
          // The content moves up with the page (top follows shrinkOffset)
          // while fading out
          Positioned(
            left: 0,
            right: 0,
            top: -shrinkOffset,
            height: maxExtent,
            child: IgnorePointer(
              ignoring: contentOpacity == 0,
              child: Opacity(
                opacity: contentOpacity,
                child: wide
                    ? _WideContent(hero: hero, coverSize: _wideCover)
                    : _NarrowContent(hero: hero, topPadding: topPadding),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: minExtent,
            child: IgnorePointer(
              ignoring: barOpacity == 0,
              child: Opacity(
                opacity: barOpacity,
                child: !flat && context.tokens.hyperMaterial
                    ? Stack(
                        fit: StackFit.expand,
                        children: [
                          HyperAppBarBackground(
                            tintColor: tone,
                            showBottomLine: !wide,
                            isDesktop: wide,
                          ),
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              showBack ? 60 : 16,
                              topPadding,
                              16,
                              0,
                            ),
                            child: Row(
                              children: [
                                if (hero.collapsedAction != null) ...[
                                  hero.collapsedAction!,
                                  const SizedBox(width: 12),
                                ],
                                Expanded(
                                  child: Text(
                                    hero.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleLarge
                                        ?.copyWith(
                                          fontWeight: FontWeight.w600,
                                          color: barForeground,
                                        ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      )
                    : ColoredBox(
                        color: barColor,
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            showBack ? 60 : 16,
                            topPadding,
                            16,
                            0,
                          ),
                          child: Row(
                            children: [
                              if (hero.collapsedAction != null) ...[
                                hero.collapsedAction!,
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: Text(
                                  hero.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.titleLarge
                                      ?.copyWith(
                                        fontWeight: FontWeight.w600,
                                        color: barForeground,
                                      ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
              ),
            ),
          ),
          if (showBack)
            Positioned(
              left: 8,
              top: topPadding + 12,
              child: HeroBackButton(floating: shrinkOffset > 10),
            ),
        ],
      ),
    );
  }

  @override
  bool shouldRebuild(_HeroDelegate old) =>
      old.hero != hero ||
      old.tone != tone ||
      old.flat != flat ||
      old.wide != wide ||
      old.width != width ||
      old.topPadding != topPadding ||
      old.showBack != showBack;
}

/// Wide layout: cover + title area, bottom-aligned.
class _WideContent extends StatelessWidget {
  final CollectionHero hero;
  final double coverSize;

  const _WideContent({required this.hero, required this.coverSize});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      // 16 on each side, aligned with the action row and track list below
      padding: const EdgeInsets.fromLTRB(16, 48, 16, 24),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          _HeroCover(hero: hero, size: coverSize),
          const SizedBox(width: 24),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final titleStyle = theme.textTheme.displayLarge!.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.1,
                  letterSpacing: -0.5,
                );
                // Reserve height for the small type label and meta info (up
                // to two lines); the rest goes to the title
                final reserved = 30 + (hero.meta != null ? 58 : 0);
                final fontSize = _TitleFitter.fit(
                  context,
                  hero.title,
                  titleStyle,
                  box.maxWidth,
                  box.maxHeight - reserved,
                );
                return Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (hero.typeLabel.isNotEmpty)
                      Text(
                        hero.typeLabel,
                        style: theme.textTheme.labelLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    const SizedBox(height: 6),
                    Flexible(
                      child: Text(
                        hero.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: titleStyle.copyWith(fontSize: fontSize),
                      ),
                    ),
                    if (hero.meta != null) ...[
                      const SizedBox(height: 14),
                      DefaultTextStyle.merge(
                        style: theme.textTheme.bodyMedium,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        child: hero.meta!,
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Picks the largest font size at which the title fits in two lines without
/// exceeding the available height (poster-size 88 -> minimum 26).
///
/// The header rebuilds every frame while scrolling, so measurements are
/// cached by "title + width + height + text scale".
class _TitleFitter {
  _TitleFitter._();

  static const List<double> _sizes = [88, 72, 60, 48, 40, 32, 26];
  static final Map<String, double> _cache = {};

  static double fit(
    BuildContext context,
    String title,
    TextStyle style,
    double maxWidth,
    double maxHeight,
  ) {
    final scaler = MediaQuery.textScalerOf(context);
    final key =
        '$title|${maxWidth.round()}|${maxHeight.round()}|${scaler.scale(10)}';
    final hit = _cache[key];
    if (hit != null) return hit;

    var result = _sizes.last;
    for (final size in _sizes) {
      final painter = TextPainter(
        text: TextSpan(
          text: title,
          style: style.copyWith(fontSize: size),
        ),
        maxLines: 2,
        textDirection: Directionality.of(context),
        textScaler: scaler,
      )..layout(maxWidth: maxWidth);
      final fits = !painter.didExceedMaxLines && painter.height <= maxHeight;
      painter.dispose();
      if (fits) {
        result = size;
        break;
      }
    }
    if (_cache.length > 200) _cache.clear();
    return _cache[key] = result;
  }
}

/// Narrow layout: back button row + centered cover (can shrink with the
/// available space) + title + meta info.
class _NarrowContent extends StatelessWidget {
  final CollectionHero hero;
  final double topPadding;

  const _NarrowContent({required this.hero, required this.topPadding});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(16, topPadding + 56, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Center(
              child: LayoutBuilder(
                builder: (context, box) => _HeroCover(
                  hero: hero,
                  size: box.maxHeight.clamp(96.0, 240.0),
                ),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            hero.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.headlineSmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          if (hero.meta != null) ...[
            const SizedBox(height: 6),
            DefaultTextStyle.merge(
              style: theme.textTheme.bodySmall,
              child: hero.meta!,
            ),
          ],
        ],
      ),
    );
  }
}

/// Cover with a drop shadow; [CollectionHero.coverOverride] is scaled
/// proportionally to the same size.
class _HeroCover extends StatelessWidget {
  final CollectionHero hero;
  final double size;

  const _HeroCover({required this.hero, required this.size});

  @override
  Widget build(BuildContext context) {
    final radius = context.tokens.radius(size >= 200 ? 12 : 10);
    final cover = hero.coverOverride != null
        ? SizedBox.square(
            dimension: size,
            child: FittedBox(child: hero.coverOverride),
          )
        : CoverImage(
            url: hero.imageUrl,
            size: size,
            circular: hero.circularCover,
            borderRadius: hero.circularCover ? null : radius,
            placeholderIcon: hero.circularCover
                ? Icons.person_rounded
                : Icons.music_note_rounded,
          );
    return DecoratedBox(
      decoration: BoxDecoration(
        shape: hero.circularCover ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: hero.circularCover ? null : radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(110),
            blurRadius: 40,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: cover,
    );
  }
}

/// Mobile back button: a translucent black round button, clear on any cover
/// color (shared by the detail pages and the artist page header).
class HeroBackButton extends StatelessWidget {
  final bool floating;
  const HeroBackButton({super.key, this.floating = false});

  @override
  Widget build(BuildContext context) {
    if (context.tokens.hyperMaterial) {
      return Tooltip(
        message: MaterialLocalizations.of(context).backButtonTooltip,
        child: HyperBackButton(
          floating: floating,
          color: Colors.white,
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      );
    }
    return IconButton(
      icon: const Icon(Icons.arrow_back_rounded),
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () => Navigator.of(context).maybePop(),
      style: IconButton.styleFrom(
        backgroundColor: Colors.black.withAlpha(90),
        foregroundColor: Colors.white,
        fixedSize: const Size.square(40),
        minimumSize: const Size.square(40),
      ),
    );
  }
}
