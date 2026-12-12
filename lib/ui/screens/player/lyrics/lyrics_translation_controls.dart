import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/flutify_tokens.dart';
import '../../../../l10n/l10n.dart';
import '../../../../models/lyrics_query.dart';
import '../../../../models/lyrics_source.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../providers/spotify_provider.dart';
import '../../../../services/lyrics/community_lyrics.dart';
import '../../../../services/lyrics/lyrics_translation.dart';
import '../../../widgets/liquid_glass.dart';
import '../android_player_scene.dart';
import 'glass_icon_button.dart';

/// A lyrics surface and its toolbar share one lookup, translation, and
/// pronunciation visibility state.
class LyricsTranslationScope extends StatelessWidget {
  final Widget child;

  const LyricsTranslationScope({super.key, required this.child});

  @override
  Widget build(BuildContext context) =>
      ChangeNotifierProvider<LyricsTranslationController>(
        create: (context) => LyricsTranslationController(
          lookup: context.read<SpotifyProvider>().fetchLyricsTranslation,
        ),
        child: child,
      );
}

({String translation, String pronunciation, String menuTooltip}) _auxLabels(
  BuildContext context,
) {
  final l10n = Localizations.of<AppLocalizations>(context, AppLocalizations);
  final locale = Localizations.maybeLocaleOf(context);
  final lang = (locale?.languageCode ?? 'en').toLowerCase();
  final script = locale?.scriptCode?.toLowerCase();
  final country = locale?.countryCode?.toUpperCase();
  final ({String translation, String pronunciation, String menuTooltip})
  fallback;
  if (lang == 'zh') {
    final trad =
        script == 'hant' ||
        country == 'TW' ||
        country == 'HK' ||
        country == 'MO';
    fallback = (
      translation: trad ? '譯文' : '译文',
      pronunciation: trad ? '發音' : '发音',
      menuTooltip: trad ? '譯文與發音' : '译文与发音',
    );
  } else if (lang == 'ja') {
    fallback = (
      translation: '翻訳',
      pronunciation: '発音',
      menuTooltip: '翻訳と発音',
    );
  } else {
    fallback = (
      translation: 'Translation',
      pronunciation: 'Pronunciation',
      menuTooltip: 'Translation & Pronunciation',
    );
  }
  return (
    translation: l10n?.lyricsShowTranslation ?? fallback.translation,
    pronunciation: l10n?.lyricsShowPronunciation ?? fallback.pronunciation,
    menuTooltip: fallback.menuTooltip,
  );
}

/// Keyboard activation and taps on the root-overlay popover bypass the player
/// scene's pointer tracking, so these controls restart its card fold timer.
mixin _PlayerSceneWake<T extends StatefulWidget> on State<T> {
  void _wakeScene() {
    if (mounted) const PlayerSceneActivityNotification().dispatch(context);
  }

  VoidCallback _waking(VoidCallback action) => () {
    _wakeScene();
    action();
  };
}

class LyricsTranslationButton extends StatefulWidget {
  /// Mobile player / lyrics sheet chip: a 40 visible circle with a standard
  /// 24 glyph (matching shuffle/repeat), inside a 48 touch target.
  static const playerChipSize = 40.0;
  static const playerChipIconSize = 24.0;
  static const playerTapSize = 48.0;

  /// Transparent ring around the visible chip; layouts align the visible edge.
  static const playerTapInset = (playerTapSize - playerChipSize) / 2;

  final double size;
  final double? iconSize;
  final double? tapSize;
  final bool glass;

  const LyricsTranslationButton({
    super.key,
    this.size = 48,
    this.iconSize,
    this.tapSize,
    this.glass = true,
  });

  /// The mobile player / lyrics sheet variant (40 / 24 / 48).
  const LyricsTranslationButton.player({super.key, this.glass = true})
    : size = playerChipSize,
      iconSize = playerChipIconSize,
      tapSize = playerTapSize;

  @override
  State<LyricsTranslationButton> createState() =>
      _LyricsTranslationButtonState();
}

class _LyricsTranslationButtonState extends State<LyricsTranslationButton>
    with _PlayerSceneWake, _LyricsAuxMenuHost {
  @override
  Widget build(BuildContext context) {
    final menu = _menuState(context);
    final controller = menu.controller;
    return GlassIconButton(
      icon: Icons.translate_rounded,
      tooltip: menu.label,
      size: widget.size,
      iconSize: widget.iconSize,
      tapSize: widget.tapSize,
      glass: widget.glass,
      selected: menu.active,
      onPressed: !menu.enabled
          ? null
          : _waking(
              menu.showMenu
                  ? () => _toggleMenu(menu)
                  : menu.onlyPron
                  ? controller.togglePronunciation
                  : menu.active
                  ? controller.cancel
                  : controller.translate,
            ),
    );
  }
}

/// 与播放器底栏的「歌词 / 队列」切换同一风格的译文 / 发音开关（图标 + 激活小圆点），
/// 用在控制卡片的底栏里，不再是浮在歌词旁的白色圆形按钮。
class LyricsTranslationToggle extends StatefulWidget {
  const LyricsTranslationToggle({super.key});

  @override
  State<LyricsTranslationToggle> createState() =>
      _LyricsTranslationToggleState();
}

class _LyricsTranslationToggleState extends State<LyricsTranslationToggle>
    with _PlayerSceneWake, _LyricsAuxMenuHost {
  @override
  Widget build(BuildContext context) {
    final menu = _menuState(context);
    final controller = menu.controller;
    final primary = Theme.of(context).colorScheme.primary;
    final active = menu.active;

    return IconButton(
      tooltip: menu.label,
      isSelected: active,
      onPressed: !menu.enabled
          ? null
          : _waking(
              menu.showMenu
                  ? () => _toggleMenu(menu)
                  : menu.onlyPron
                  ? controller.togglePronunciation
                  : active
                  ? controller.cancel
                  : controller.translate,
            ),
      icon: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          Icon(
            Icons.translate_rounded,
            color: active
                ? primary
                : menu.enabled
                ? Colors.white70
                : Colors.white24,
            size: 22,
          ),
          if (active)
            Positioned(
              bottom: -7,
              child: Container(
                width: 4,
                height: 4,
                decoration: BoxDecoration(
                  color: primary,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// 「歌词来源」切换所需：当前歌曲与歌词服务。
class _LyricsSourceMenu {
  final SpotifyProvider spotify;
  final LyricsQuery query;

  const _LyricsSourceMenu(this.spotify, this.query);
}

/// 歌词辅助按钮的一次构建状态：是单切译文 / 发音，还是弹出「译文 / 发音 / 歌词来源」菜单。
class _AuxMenuState {
  final LyricsTranslationController controller;
  final bool richEnabled;
  final bool showMenu;
  final bool onlyPron;
  final bool enabled;
  final bool active;
  final String label;

  /// 没有 [SpotifyProvider]（部分测试）、歌词还没加载或只有一个来源可选时为 null。
  final _LyricsSourceMenu? sources;

  const _AuxMenuState({
    required this.controller,
    required this.richEnabled,
    required this.showMenu,
    required this.onlyPron,
    required this.enabled,
    required this.active,
    required this.label,
    required this.sources,
  });
}

/// 两种歌词辅助按钮共用的菜单开合与状态计算。
mixin _LyricsAuxMenuHost<T extends StatefulWidget> on _PlayerSceneWake<T> {
  OverlayEntry? _menuEntry;

  /// 菜单打开时的曲目：菜单里的「歌词来源」绑定的是这首歌，切歌后必须关掉，
  /// 否则会给上一首歌试查 / 选定来源。
  String? _menuTrackId;

  void _closeMenu() {
    _menuEntry?.remove();
    _menuEntry = null;
    _menuTrackId = null;
  }

  _AuxMenuState _menuState(BuildContext context) {
    final controller = context.watch<LyricsTranslationController>();
    final richEnabled = context.select<PreferencesProvider?, bool>(
      (p) => p?.prefs.richLyricsEnabled ?? false,
    );
    final spotify = context.read<SpotifyProvider?>();
    final query = controller.query;
    final sources =
        spotify != null &&
            query != null &&
            controller.loaded &&
            spotify.selectableLyricsSources.length > 1
        ? _LyricsSourceMenu(spotify, query)
        : null;
    final hasPron = richEnabled && controller.pronunciationAvailable;
    final canTrans = controller.canTranslate;
    final showMenu = sources != null || (hasPron && canTrans);
    final onlyPron = !showMenu && hasPron && !canTrans;
    // 切歌时 OverlayEntry 里还是打开那一刻的曲目与来源列表，直接关掉，下次点开用新曲目
    final trackChanged = _menuEntry != null && query?.trackId != _menuTrackId;
    if (_menuEntry != null && (!showMenu || trackChanged)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _closeMenu();
      });
    }
    final active = richEnabled
        ? controller.anyAuxiliaryActive
        : (controller.lines != null || controller.busy);
    final l10n = context.l10n;
    final labels = _auxLabels(context);
    final String label;
    if (sources != null) {
      label = l10n.lyricsOptions;
    } else if (showMenu) {
      label = labels.menuTooltip;
    } else if (onlyPron) {
      label = labels.pronunciation;
    } else {
      label = controller.busy
          ? l10n.lyricsTranslating
          : controller.lines != null
          ? l10n.lyricsCancelTranslation
          : controller.failed
          ? l10n.lyricsTranslationFailed
          : controller.unavailable
          ? l10n.lyricsTranslationUnavailable
          : l10n.lyricsTranslate;
    }
    return _AuxMenuState(
      controller: controller,
      richEnabled: richEnabled,
      showMenu: showMenu,
      onlyPron: onlyPron,
      enabled: controller.available || sources != null,
      active: active,
      label: label,
      sources: sources,
    );
  }

  void _toggleMenu(_AuxMenuState menu) {
    if (_menuEntry != null) {
      _closeMenu();
      return;
    }
    final controller = menu.controller;
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    final box = context.findRenderObject() as RenderBox?;
    if (overlay == null || box == null || !box.hasSize) {
      controller.togglePronunciation();
      return;
    }
    final anchorRect = box.localToGlobal(Offset.zero) & box.size;
    final labels = _auxLabels(context);
    final l10n = context.l10n;
    final entry = OverlayEntry(
      builder: (_) => _LyricsAuxiliaryPopover(
        anchorRect: anchorRect,
        controller: controller,
        richEnabled: menu.richEnabled,
        sources: menu.sources,
        translationLabel: labels.translation,
        pronunciationLabel: labels.pronunciation,
        failedLabel: l10n.lyricsTranslationFailed,
        unavailableLabel: l10n.lyricsTranslationUnavailable,
        onSelect: _wakeScene,
        onDismiss: _closeMenu,
      ),
    );
    _menuEntry = entry;
    _menuTrackId = controller.query?.trackId;
    overlay.insert(entry);
  }

  @override
  void dispose() {
    _closeMenu();
    super.dispose();
  }
}

/// Apple Music 7.0 风格浮动液态玻璃「译文 / 发音 / 歌词来源」菜单；
/// 「歌词来源」点进去是来源列表，选中的来源按曲目记住。
class _LyricsAuxiliaryPopover extends StatefulWidget {
  final Rect anchorRect;
  final LyricsTranslationController controller;
  final bool richEnabled;
  final _LyricsSourceMenu? sources;
  final String translationLabel;
  final String pronunciationLabel;
  final String failedLabel;
  final String unavailableLabel;

  /// Called before a row toggles translation or pronunciation.
  final VoidCallback onSelect;
  final VoidCallback onDismiss;

  const _LyricsAuxiliaryPopover({
    required this.anchorRect,
    required this.controller,
    this.richEnabled = true,
    this.sources,
    required this.translationLabel,
    required this.pronunciationLabel,
    required this.failedLabel,
    required this.unavailableLabel,
    required this.onSelect,
    required this.onDismiss,
  });

  @override
  State<_LyricsAuxiliaryPopover> createState() =>
      _LyricsAuxiliaryPopoverState();
}

class _LyricsAuxiliaryPopoverState extends State<_LyricsAuxiliaryPopover>
    with SingleTickerProviderStateMixin {
  static const double _menuWidth = 204;
  static const double _sourcesMenuWidth = 232;
  static const double _estimatedHeight = 104;
  static const double _estimatedSourcesHeight = 360;
  static const double _edgeMargin = 12;
  static const double _gap = 10;

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 210),
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _anim,
    curve: const Cubic(0.22, 1.0, 0.36, 1.0),
    reverseCurve: Curves.easeInCubic,
  );
  bool _dismissing = false;

  /// 是否在「歌词来源」列表页。
  bool _sourcePage = false;

  /// 进入来源页时对各来源发起的试查。
  Map<LyricsSource, Future<SourceLyricsLookup>> _probes = const {};

  /// 正在切换到的选项：来源，或 [_auto]（恢复自动）。
  Object? _switching;
  static const Object _auto = Object();

  @override
  void initState() {
    super.initState();
    _anim.forward();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) _anim.value = 1;
  }

  Future<void> _dismiss() async {
    if (_dismissing) return;
    _dismissing = true;
    if (context.reduceMotion) {
      widget.onDismiss();
      return;
    }
    await _anim.reverse();
    if (mounted) widget.onDismiss();
  }

  void _openSources(_LyricsSourceMenu menu) {
    widget.onSelect();
    setState(() {
      _sourcePage = true;
      _probes = {
        for (final source in menu.spotify.selectableLyricsSources)
          source: menu.spotify.probeLyricsSource(menu.query, source),
      };
    });
  }

  Future<void> _choose(_LyricsSourceMenu menu, LyricsSource? source) async {
    widget.onSelect();
    if (_switching != null) return;
    if (menu.spotify.lyricsSourceFor(menu.query.trackId) == source) return;
    setState(() => _switching = source ?? _auto);
    try {
      await menu.spotify.setLyricsSource(menu.query, source);
    } finally {
      if (mounted) setState(() => _switching = null);
    }
  }

  @override
  void dispose() {
    _curve.dispose();
    _anim.dispose();
    super.dispose();
  }

  Widget _divider() => Divider(
    height: 0.6,
    thickness: 0.6,
    indent: 14,
    endIndent: 14,
    color: Colors.white.withValues(alpha: 0.14),
  );

  static String _sourceName(AppLocalizations l10n, LyricsSource source) =>
      switch (source) {
        LyricsSource.amllTtml => l10n.settingsLyricsSourceAmllTtml,
        LyricsSource.spotify => l10n.settingsLyricsSourceSpotify,
        LyricsSource.qqMusic => l10n.settingsLyricsSourceQqMusic,
        LyricsSource.netease => l10n.settingsLyricsSourceNetease,
        LyricsSource.lrclib => l10n.settingsLyricsSourceLrclib,
      };

  /// 当前显示的原文来自的来源；歌词为空时为 null。
  LyricsSource? get _inUse {
    final c = widget.controller;
    final provider = c.lyricsProvider;
    return provider == null || !c.available ? null : LyricsSource.of(provider);
  }

  List<Widget> _mainRows(LyricsTranslationController c) {
    final l10n = context.l10n;
    final menu = widget.sources;
    final rows = <Widget>[
      if (c.available)
        _PopoverToggleRow(
          key: const ValueKey('lyrics-aux-translation-row'),
          icon: Icons.translate_rounded,
          label: widget.translationLabel,
          subtitle: c.failed
              ? widget.failedLabel
              : c.unavailable
              ? widget.unavailableLabel
              : null,
          checked: c.showTranslation,
          loading: c.busy,
          onTap: () {
            widget.onSelect();
            if (c.showTranslation || c.busy) {
              c.cancel();
            } else {
              c.translate();
            }
          },
        ),
      if (widget.richEnabled && c.pronunciationAvailable)
        _PopoverToggleRow(
          key: const ValueKey('lyrics-aux-pronunciation-row'),
          icon: Icons.abc_rounded,
          label: widget.pronunciationLabel,
          checked: c.showPronunciation,
          loading: false,
          onTap: () {
            widget.onSelect();
            c.togglePronunciation();
          },
        ),
      if (menu != null)
        _PopoverToggleRow(
          key: const ValueKey('lyrics-aux-source-row'),
          icon: Icons.subject_rounded,
          label: l10n.lyricsSource,
          subtitle: switch ((
            menu.spotify.lyricsSourceFor(menu.query.trackId),
            _inUse,
          )) {
            (final LyricsSource pinned, _) => _sourceName(l10n, pinned),
            (null, final LyricsSource inUse) =>
              '${l10n.lyricsSourceAuto} · ${_sourceName(l10n, inUse)}',
            (null, null) => l10n.lyricsSourceAuto,
          },
          checked: false,
          loading: false,
          trailing: const Icon(
            Icons.chevron_right_rounded,
            size: 18,
            color: Colors.white70,
          ),
          onTap: () => _openSources(menu),
        ),
    ];
    return [
      for (final (i, row) in rows.indexed) ...[if (i > 0) _divider(), row],
    ];
  }

  String? _probeSubtitle(
    AppLocalizations l10n,
    AsyncSnapshot<SourceLyricsLookup> snapshot,
    bool inUse,
  ) {
    final found = snapshot.data;
    final String? status;
    if (snapshot.hasError || (found != null && found.networkError)) {
      status = l10n.lyricsSourceFailed;
    } else if (found == null) {
      status = null;
    } else {
      final lyrics = found.lyrics;
      status = lyrics == null
          ? l10n.lyricsSourceNone
          : lyrics.isSyllableSynced
          ? l10n.lyricsSourceSyllable
          : lyrics.isSynced
          ? l10n.lyricsSourceLine
          : l10n.lyricsSourceUnsynced;
    }
    if (!inUse) return status;
    return status == null
        ? l10n.lyricsSourceInUse
        : '${l10n.lyricsSourceInUse} · $status';
  }

  List<Widget> _sourceRows(_LyricsSourceMenu menu) {
    final l10n = context.l10n;
    final pinned = menu.spotify.lyricsSourceFor(menu.query.trackId);
    final inUse = _inUse;
    return [
      _PopoverToggleRow(
        key: const ValueKey('lyrics-source-back'),
        icon: Icons.chevron_left_rounded,
        label: l10n.lyricsSource,
        bold: true,
        checked: false,
        loading: false,
        trailing: const SizedBox.shrink(),
        onTap: () {
          widget.onSelect();
          setState(() => _sourcePage = false);
        },
      ),
      _divider(),
      _PopoverToggleRow(
        key: const ValueKey('lyrics-source-auto'),
        label: l10n.lyricsSourceAuto,
        subtitle: l10n.lyricsSourceAutoSubtitle,
        checked: pinned == null,
        loading: identical(_switching, _auto),
        onTap: () => _choose(menu, null),
      ),
      for (final entry in _probes.entries) ...[
        _divider(),
        FutureBuilder<SourceLyricsLookup>(
          future: entry.value,
          builder: (context, snapshot) {
            final missing =
                snapshot.connectionState == ConnectionState.done &&
                !snapshot.hasError &&
                snapshot.data?.lyrics == null &&
                !(snapshot.data?.networkError ?? false);
            return _PopoverToggleRow(
              key: ValueKey('lyrics-source-${entry.key.name}'),
              label: _sourceName(l10n, entry.key),
              subtitle: _probeSubtitle(l10n, snapshot, inUse == entry.key),
              checked: pinned == entry.key,
              loading:
                  identical(_switching, entry.key) ||
                  (snapshot.connectionState != ConnectionState.done &&
                      pinned != entry.key),
              onTap: missing ? null : () => _choose(menu, entry.key),
            );
          },
        ),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final menu = widget.sources;
    final menuWidth = menu == null ? _menuWidth : _sourcesMenuWidth;
    final roomAbove = widget.anchorRect.top - pad.top - _gap - 8;
    final roomBelow =
        screen.height - pad.bottom - widget.anchorRect.bottom - _gap - 8;
    final openAbove =
        roomAbove >=
            (menu == null ? _estimatedHeight : _estimatedSourcesHeight) ||
        (menu != null && roomAbove >= roomBelow);

    final double? top = openAbove ? null : widget.anchorRect.bottom + _gap;
    final double? bottom = openAbove
        ? screen.height - widget.anchorRect.top + _gap
        : null;

    // Align horizontally to the anchor's nearer screen side, clamped safely.
    final preferRightAlign = widget.anchorRect.center.dx > screen.width * 0.5;
    final rawLeft = preferRightAlign
        ? widget.anchorRect.right - menuWidth
        : widget.anchorRect.left;
    final left = rawLeft
        .clamp(
          _edgeMargin,
          math.max(_edgeMargin, screen.width - menuWidth - _edgeMargin),
        )
        .toDouble();
    final scaleOrigin = Alignment(
      preferRightAlign ? 0.8 : -0.8,
      openAbove ? 1.0 : -1.0,
    );
    final motion = context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);

    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      },
      child: Actions(
        actions: {
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              if (_sourcePage) {
                setState(() => _sourcePage = false);
              } else {
                _dismiss();
              }
              return null;
            },
          ),
        },
        child: Focus(
          autofocus: true,
          child: Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _dismiss,
                  child: const SizedBox.expand(),
                ),
              ),
              Positioned(
                left: left,
                top: top,
                bottom: bottom,
                width: menuWidth,
                child: AnimatedBuilder(
                  animation: _curve,
                  builder: (context, child) {
                    final v = _curve.value;
                    return Opacity(
                      opacity: v.clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: 0.90 + 0.10 * v,
                        alignment: scaleOrigin,
                        child: child,
                      ),
                    );
                  },
                  child: ListenableBuilder(
                    listenable: menu == null
                        ? widget.controller
                        : Listenable.merge([widget.controller, menu.spotify]),
                    builder: (context, _) {
                      final c = widget.controller;
                      final tokens = context.tokens;
                      final radius = BorderRadius.circular(18);
                      final hasHyperShadow =
                          tokens.hyperMaterial && !tokens.powerSaving;
                      final page = _sourcePage && menu != null;
                      final glassMenu = LiquidGlass(
                        borderRadius: radius,
                        blur: 28,
                        tint: 0.10,
                        child: ColoredBox(
                          color: const Color(0xB818181E),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              maxHeight: math.max(
                                120,
                                openAbove ? roomAbove : roomBelow,
                              ),
                            ),
                            child: AnimatedSize(
                              duration: motion,
                              curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                              alignment: openAbove
                                  ? Alignment.bottomCenter
                                  : Alignment.topCenter,
                              child: AnimatedSwitcher(
                                duration: motion,
                                child: SingleChildScrollView(
                                  key: ValueKey(page),
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: page
                                        ? _sourceRows(menu)
                                        : _mainRows(c),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      );
                      return Material(
                        type: MaterialType.transparency,
                        child: hasHyperShadow
                            ? glassMenu
                            : DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: radius,
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.28,
                                      ),
                                      blurRadius: 20,
                                      blurStyle: BlurStyle.outer,
                                    ),
                                  ],
                                ),
                                child: glassMenu,
                              ),
                      );
                    },
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PopoverToggleRow extends StatelessWidget {
  final IconData? icon;
  final String label;
  final String? subtitle;
  final bool checked;
  final bool loading;
  final bool bold;

  /// 替换右侧的勾选 / 加载指示（如「歌词来源」行的箭头）。
  final Widget? trailing;

  /// 为 null 时整行置灰不可点（如该来源没有这首歌的歌词）。
  final VoidCallback? onTap;

  const _PopoverToggleRow({
    super.key,
    this.icon,
    required this.label,
    this.subtitle,
    required this.checked,
    required this.loading,
    this.bold = false,
    this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final emphasized = checked || bold;
    // 柔光玻璃：选中 / 开启的行用蓝字表示，不打勾（澎湃 OS）；弹层固定是深色玻璃，取深色方案的主色
    final hyper = context.tokens.hyperMaterial;
    final Color? selectedColor = hyper && checked
        ? ColorScheme.fromSeed(
            seedColor: context.tokens.accent,
            brightness: Brightness.dark,
          ).primary
        : null;
    return InkWell(
      onTap: onTap,
      splashColor: Colors.white.withValues(alpha: 0.10),
      highlightColor: Colors.white.withValues(alpha: 0.08),
      child: Opacity(
        opacity: enabled ? 1 : 0.42,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 19,
                  color:
                      selectedColor ??
                      (emphasized ? Colors.white : Colors.white70),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color:
                            selectedColor ??
                            (emphasized
                                ? Colors.white
                                : Colors.white.withValues(alpha: 0.88)),
                        fontSize: 14.5,
                        fontWeight: emphasized
                            ? FontWeight.w600
                            : FontWeight.w500,
                        letterSpacing: -0.1,
                        height: 1.2,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.56),
                          fontSize: 11,
                          height: 1.15,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing ??
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: Center(
                      child: loading
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: Colors.white,
                              ),
                            )
                          : AnimatedOpacity(
                              duration: const Duration(milliseconds: 160),
                              opacity: checked && !hyper ? 1.0 : 0.0,
                              child: const Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
