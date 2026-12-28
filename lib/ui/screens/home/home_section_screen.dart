import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/home_feed.dart';
import '../../../services/spotify_api_service.dart';
import '../../../theme/flutify_tokens.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/content_bottom_spacer.dart';
import '../../widgets/expressive_card.dart';
import '../../widgets/hyper_surface.dart';
import '../../widgets/native_glass.dart';
import 'widgets/home_item_card.dart';

/// "Show all" for a home section: shows all of the section's items in a
/// grid.
///
/// Renders immediately with the items already on home, then replaces them
/// with the full list from the server (keeping the existing items on
/// failure).
class HomeSectionScreen extends StatefulWidget {
  final HomeSection section;

  /// The filter chip home was on when this opened (the same section has
  /// different content under different facets).
  final String facet;

  const HomeSectionScreen({super.key, required this.section, this.facet = ''});

  @override
  State<HomeSectionScreen> createState() => _HomeSectionScreenState();
}

class _HomeSectionScreenState extends State<HomeSectionScreen> {
  late HomeSection _section = widget.section;

  @override
  void initState() {
    super.initState();
    _loadAll();
  }

  Future<void> _loadAll() async {
    try {
      final full = await context.read<SpotifyApiService>().getHomeSection(
        widget.section.uri,
        facet: widget.facet,
      );
      if (mounted && full.items.length > _section.items.length) {
        setState(() => _section = full);
      }
    } catch (_) {
      // Home has already swapped in a new batch of recommendations or the
      // like: keep the existing items
    }
  }

  static const double _spacing = 4;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = ShellBreakpoints.isDesktop(
      MediaQuery.sizeOf(context).width,
    );
    final minCell = desktop ? 180.0 : 150.0;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            leadingWidth: nativeGlassLeadingWidth(context),
            leading: nativeGlassBackButton(context),
            backgroundColor: context.tokens.hyperMaterial
                ? Colors.transparent
                : null,
            flexibleSpace: context.tokens.hyperMaterial
                ? HyperAppBarBackground.appBar()
                : null,
            title: Text(
              context.l10n.homeSectionTitle(_section.title),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 0),
            sliver: SliverLayoutBuilder(
              builder: (context, constraints) {
                final width = constraints.crossAxisExtent;
                final columns = math.max(
                  2,
                  ((width + _spacing) / (minCell + _spacing)).floor(),
                );
                final cellWidth = (width - _spacing * (columns - 1)) / columns;
                return SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: columns,
                    crossAxisSpacing: _spacing,
                    mainAxisSpacing: 8,
                    mainAxisExtent: ExpressiveCard.heightFor(
                      context,
                      cellWidth,
                    ),
                  ),
                  delegate: SliverChildBuilderDelegate(
                    (context, index) => HomeItemCard(
                      item: _section.items[index],
                      width: cellWidth,
                      margin: EdgeInsets.zero,
                    ),
                    childCount: _section.items.length,
                  ),
                );
              },
            ),
          ),
          const ContentBottomSpacer(),
        ],
      ),
    );
  }
}
