import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../l10n/formatters.dart';
import '../../../l10n/l10n.dart';
import '../../../models/home_feed.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/spotify_provider.dart';
import '../../../services/spotify_api_service.dart';
import '../../screens/auth/login_screen.dart';
import '../tv_actions.dart';
import '../tv_controls.dart';
import '../tv_lists.dart';
import '../tv_screen.dart';
import 'tv_grid_pages.dart';

/// Home on a TV: the same rows as on the phone, as shelves.
class TvHomePage extends StatefulWidget {
  const TvHomePage({super.key});

  @override
  State<TvHomePage> createState() => _TvHomePageState();
}

class _TvHomePageState extends State<TvHomePage> {
  late final AppLifecycleListener _lifecycle;
  HomeFeed? _from;
  Locale? _locale;
  List<TvShelf> _shelves = const [];

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _retry);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  /// A TV wakes up before its network does.
  void _retry() {
    final provider = context.read<SpotifyProvider>();
    if (provider.homeError == null || !provider.home.isEmpty) return;
    Timer(const Duration(seconds: 2), () {
      if (mounted && provider.home.isEmpty && !provider.isLoadingFeed) {
        unawaited(provider.refreshHome());
      }
    });
  }

  List<TvShelf> _shelvesOf(BuildContext context, HomeFeed home, String facet) {
    final locale = Localizations.localeOf(context);
    if (!identical(home, _from) || locale != _locale) {
      _from = home;
      _locale = locale;
      _shelves = [
        if (home.shortcuts.isNotEmpty)
          TvShelf(
            id: 'shortcuts',
            title: home.greeting.isEmpty
                ? Formatters.getGreeting(context.l10n)
                : home.greeting,
            cards: [
              for (final item in home.shortcuts)
                TvActions.homeItem(context, item),
            ],
          ),
        ...tvShelvesOf(context, home.sections, facet: facet),
      ];
    }
    return _shelves;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<SpotifyProvider>();
    final home = context.select<SpotifyProvider, HomeFeed>((s) => s.home);
    final facet = context.select<SpotifyProvider, String>((s) => s.homeFacet);
    final loading = context.select<SpotifyProvider, bool>(
      (s) => s.isLoadingFeed,
    );
    final error = context.select<SpotifyProvider, HomeFailure?>(
      (s) => s.homeError,
    );
    final expired = context.select<AuthProvider, bool>((a) => a.sessionExpired);
    context.select<AuthProvider, bool>((a) => a.isSignedIn);

    if (!context.read<SpotifyApiService>().isConfigured) {
      return TvMessage(
        icon: Icons.lock_outline_rounded,
        title: l10n.detailSignInRequired,
        buttons: [
          TvButton(
            icon: Icons.login_rounded,
            label: l10n.shellSignIn,
            onPressed: () => unawaited(LoginScreen.open(context)),
          ),
        ],
      );
    }
    if (home.isEmpty && loading) return const TvMessage.loading();
    if (home.isEmpty && expired) {
      return TvMessage(
        icon: Icons.lock_clock_outlined,
        title: l10n.authSessionExpiredTitle,
        message: l10n.authSessionExpiredMessage,
        buttons: [
          TvButton(
            icon: Icons.login_rounded,
            label: l10n.authSignInAgain,
            onPressed: () => unawaited(LoginScreen.signInAgain(context)),
          ),
        ],
      );
    }
    if (home.isEmpty) {
      return TvMessage(
        icon: error == null
            ? Icons.library_music_outlined
            : Icons.wifi_off_rounded,
        title: error == null ? l10n.homeEmptyTitle : l10n.homeLoadFailedTitle,
        message: switch (error) {
          null => l10n.homeEmptyMessage,
          (updateRequired: true, status: _) => l10n.homeUpdateRequired,
          (status: final int code, updateRequired: _) =>
            '${l10n.homeLoadFailedMessage} (HTTP $code)',
          _ => l10n.homeLoadFailedMessage,
        },
        buttons: [
          TvButton(
            icon: Icons.refresh_rounded,
            label: l10n.commonRetry,
            onPressed: () => unawaited(provider.refreshHome()),
          ),
          if (facet.isNotEmpty)
            TvButton(
              icon: Icons.filter_alt_off_rounded,
              label: l10n.homeClearFilter,
              onPressed: () => unawaited(provider.selectHomeFacet('')),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Filters(chips: home.chips, facet: facet, loading: loading),
        Expanded(
          child: TvShelves(
            row: 1,
            shelves: _shelvesOf(context, home, facet),
            padding: const EdgeInsets.fromLTRB(20, 8, 20, TvMetrics.bottom),
          ),
        ),
      ],
    );
  }
}

/// Music, podcasts and their parts, and loading anew.
class _Filters extends StatelessWidget {
  final List<HomeChip> chips;
  final String facet;
  final bool loading;

  const _Filters({
    required this.chips,
    required this.facet,
    required this.loading,
  });

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final provider = context.read<SpotifyProvider>();
    final parent = chips
        .where((c) => c.id == facet || c.subChips.any((s) => s.id == facet))
        .firstOrNull;
    final shown = parent == null ? chips : [parent, ...parent.subChips];
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, TvMetrics.top, 20, 6),
      child: TvTabs(
        column: 1,
        tabs: [
          TvTab(l10n.filterAll, selected: facet.isEmpty),
          for (final chip in shown)
            TvTab(chip.label, selected: chip.id == facet),
          TvTab('', icon: Icons.refresh_rounded, busy: loading),
        ],
        onPressed: (i) {
          if (i == 0) {
            unawaited(provider.selectHomeFacet(''));
          } else if (i <= shown.length) {
            unawaited(provider.selectHomeFacet(shown[i - 1].id));
          } else if (!loading) {
            unawaited(provider.refreshHome());
          }
        },
      ),
    );
  }
}
