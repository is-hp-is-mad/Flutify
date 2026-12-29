import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/category.dart';
import '../../../models/home_feed.dart';
import '../../../services/spotify_api_service.dart';
import '../../../theme/flutify_tokens.dart';
import '../../navigation/app_routes.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/content_bottom_spacer.dart';
import '../../widgets/hyper_surface.dart';
import '../../widgets/native_glass.dart';
import '../detail/widgets/collection_widgets.dart';
import '../home/widgets/home_shelf.dart';

/// Category page (browsePage): the shelves of sections in a category, with the
/// same cards and tap behavior as the home page.
///
/// Section data comes from Pathfinder `browsePage` (desktop session), with the
/// public Web API's category playlists as a fallback; "Show all" opens
/// [HomeSectionScreen] (a full grid of the section).
class CategoryScreen extends StatefulWidget {
  final SpotifyCategory category;

  const CategoryScreen({super.key, required this.category});

  @override
  State<CategoryScreen> createState() => _CategoryScreenState();
}

class _CategoryScreenState extends State<CategoryScreen> {
  List<HomeSection>? _sections;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _sections = null;
      _error = null;
    });
    try {
      final sections = await context.read<SpotifyApiService>().getBrowsePage(
        widget.category.id,
      );
      if (mounted) setState(() => _sections = sections);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final desktop = ShellBreakpoints.isDesktop(
      MediaQuery.sizeOf(context).width,
    );
    final sections = _sections;
    final error = _error;

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            leadingWidth: nativeGlassLeadingWidth(context),
            leading: nativeGlassBackButton(context),
            // The category color is only a light tint; title readability comes
            // first
            backgroundColor: context.tokens.hyperMaterial
                ? Colors.transparent
                : widget.category.color.withAlpha(36),
            flexibleSpace: context.tokens.hyperMaterial
                ? HyperAppBarBackground.appBar()
                : null,
            title: Text(
              context.l10n.categoryName(
                widget.category.name,
                widget.category.id,
              ),
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (error != null)
            CollectionErrorPlaceholder(
              signedOut: identical(error, SpotifyDataException.notSignedIn),
              onRetry: _load,
            )
          else if (sections == null)
            const CollectionPlaceholder(loading: true)
          else if (sections.isEmpty)
            CollectionPlaceholder(
              message: context.l10n.categoryName(
                widget.category.name,
                widget.category.id,
              ),
              icon: Icons.category_rounded,
            )
          else
            for (final section in sections)
              SliverToBoxAdapter(
                child: HomeShelf(
                  section: section,
                  desktop: desktop,
                  onShowAll: () => AppRoutes.openHomeSection(context, section),
                ),
              ),
          const ContentBottomSpacer(),
        ],
      ),
    );
  }
}
