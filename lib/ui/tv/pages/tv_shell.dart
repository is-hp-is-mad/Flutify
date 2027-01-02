import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../l10n/l10n.dart';
import '../../../models/track.dart';
import '../../../providers/auth_provider.dart';
import '../../screens/auth/login_screen.dart';
import '../../widgets/connect/equalizer_bars.dart';
import '../../widgets/connect/now_playing_source.dart';
import '../../widgets/cover_image.dart';
import '../../widgets/toast/app_toast.dart';
import '../../widgets/user_avatar.dart';
import '../tv_controls.dart';
import '../tv_screen.dart';
import 'tv_home_page.dart';
import 'tv_library_page.dart';
import 'tv_player_page.dart';
import 'tv_search_page.dart';
import 'tv_settings_page.dart';

/// The main page on a TV: a bar on the left with home, search, the library,
/// what is playing and the settings, and the chosen one of the first three
/// next to it. Everything else opens over the whole screen.
class TvShell extends StatefulWidget {
  /// Home, search or library, as in `MainShell`.
  final int index;
  final ValueChanged<int> onSelected;

  const TvShell({super.key, required this.index, required this.onSelected});

  @override
  State<TvShell> createState() => _TvShellState();
}

class _TvShellState extends State<TvShell> {
  final GlobalKey<TvScreenState> _page = GlobalKey();
  final TvSelection _at = TvSelection();

  /// Each page is built when it is first opened, and kept.
  final Map<int, Widget> _pages = {};
  DateTime? _lastBack;

  @override
  void initState() {
    super.initState();
    // Nothing else can be done without signing in
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || context.read<AuthProvider>().isSignedIn) return;
      if (ModalRoute.isCurrentOf(context) ?? true) {
        unawaited(LoginScreen.open(context));
      }
    });
  }

  @override
  void didUpdateWidget(TvShell old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _page.currentState?.startOver();
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  List<_RailItem> _items(BuildContext context) {
    final l10n = context.l10n;
    final track = NowPlayingSource.track(context);
    return [
      _RailItem(
        icon: Icons.home_rounded,
        label: l10n.navHome,
        page: 0,
        onPressed: () => _open(0),
      ),
      _RailItem(
        icon: Icons.search_rounded,
        label: l10n.navSearch,
        page: 1,
        onPressed: () => _open(1),
      ),
      _RailItem(
        icon: Icons.library_music_rounded,
        label: l10n.navLibrary,
        page: 2,
        onPressed: () => _open(2),
      ),
      if (track != null)
        _RailItem(
          icon: Icons.graphic_eq_rounded,
          label: track.name,
          track: track,
          onPressed: () => TvPlayerPage.open(context),
        ),
      _RailItem(
        icon: Icons.settings_rounded,
        label: l10n.commonSettings,
        account: true,
        onPressed: () => unawaited(TvSettingsPage.open(context)),
      ),
    ];
  }

  void _open(int page) {
    if (page == widget.index) {
      _page.currentState?.startOver();
      return;
    }
    widget.onSelected(page);
  }

  Widget _pageOf(int index) => switch (index) {
    1 => const TvSearchPage(),
    2 => const TvLibraryPage(),
    _ => const TvHomePage(),
  };

  /// Back leads from the library or the search to the home page, and from
  /// there out of the app, asking first: it is pressed by mistake easily.
  void _back() {
    if (widget.index != 0) {
      widget.onSelected(0);
      return;
    }
    final now = DateTime.now();
    final last = _lastBack;
    if (last != null && now.difference(last).inSeconds < 3) {
      unawaited(SystemNavigator.pop());
      return;
    }
    _lastBack = now;
    AppToast.show(
      context,
      context.l10n.tvBackAgain,
      icon: Icons.logout_rounded,
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = _items(context);
    _pages[widget.index] ??= _pageOf(widget.index);
    final current = items.indexWhere((i) => i.page == widget.index);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: TvScreen(
        key: _page,
        child: Stack(
          children: [
            Positioned.fill(
              left: TvMetrics.rail,
              child: IndexedStack(
                index: widget.index,
                sizing: StackFit.expand,
                children: [
                  for (var i = 0; i < 3; i++)
                    // Its zones are out of reach while another page shows
                    TvActivePage(
                      active: i == widget.index,
                      child: _pages[i] ?? const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
            TvZone(
              onMove: (direction, {required held}) {
                if (axisDirectionToAxis(direction) != Axis.vertical) {
                  return false;
                }
                final to =
                    _at.index + (direction == AxisDirection.down ? 1 : -1);
                if (to < 0 || to >= items.length) return true;
                _at.set(index: to);
                return true;
              },
              onOk: () =>
                  items[_at.index.clamp(0, items.length - 1)].onPressed(),
              onEnter: (from) {
                // Comes in from the page: to the page's own button
                if (from != null) _at.set(index: current);
              },
              onFocus: (focused) => _at.set(focused: focused),
              builder: (context, focused) =>
                  _Rail(items: items, current: current, at: _at, open: focused),
            ),
          ],
        ),
      ),
    );
  }
}

class _RailItem {
  final IconData icon;
  final String label;
  final int? page;
  final SpotifyTrack? track;
  final bool account;
  final VoidCallback onPressed;

  const _RailItem({
    required this.icon,
    required this.label,
    this.page,
    this.track,
    this.account = false,
    required this.onPressed,
  });
}

class _Rail extends StatelessWidget {
  static const double _open = 236;

  final List<_RailItem> items;
  final int current;
  final TvSelection at;
  final bool open;

  const _Rail({
    required this.items,
    required this.current,
    required this.at,
    required this.open,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      width: open ? _open : TvMetrics.rail,
      height: double.infinity,
      clipBehavior: Clip.hardEdge,
      decoration: BoxDecoration(
        color: open ? colors.surfaceContainerHigh : Colors.transparent,
      ),
      // Laid out at its full width all the time, so nothing moves in it
      child: OverflowBox(
        alignment: Alignment.centerLeft,
        minWidth: _open,
        maxWidth: _open,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: TvMetrics.top),
          child: Column(
            children: [
              const Spacer(),
              for (final (i, item) in items.indexed) ...[
                if (i == items.length - 1) const Spacer(),
                TvSelected(
                  selection: at,
                  index: i,
                  builder: (context, selected) => GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      at.set(index: i);
                      item.onPressed();
                    },
                    child: _RailRow(
                      item: item,
                      current: i == current,
                      selected: selected,
                      open: open,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RailRow extends StatelessWidget {
  final _RailItem item;
  final bool current;
  final bool selected;
  final bool open;

  const _RailRow({
    required this.item,
    required this.current,
    required this.selected,
    required this.open,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final ink = selected
        ? TvLook.ink(context, selected: true)
        : current
        ? colors.primary
        : colors.onSurface.withValues(alpha: open ? 1 : 0.75);
    final track = item.track;
    final Widget icon = track != null
        ? SizedBox.square(
            dimension: 34,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CoverImage(
                  url: track.coverUrl,
                  size: 34,
                  borderRadius: BorderRadius.circular(6),
                ),
                ColoredBox(
                  color: Colors.black45,
                  child: Center(
                    child: EqualizerBars(
                      playing: NowPlayingSource.isPlaying(context),
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                ),
              ],
            ),
          )
        : item.account && context.watch<AuthProvider>().isSignedIn
        ? const UserAvatar(size: 32)
        : Icon(item.icon, size: 28, color: ink);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 3, 10, 3),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? TvLook.fill(context, selected: true) : null,
          borderRadius: BorderRadius.circular(14),
        ),
        child: SizedBox(
          height: 52,
          child: Row(
            children: [
              SizedBox(width: 56, child: Center(child: icon)),
              if (open) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 18,
                      height: 1.2,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
