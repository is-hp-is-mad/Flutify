import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../../core/theme/flutify_tokens.dart';
import '../../../../l10n/l10n.dart';
import '../../../../providers/preferences_provider.dart';
import '../../../../providers/spotify_provider.dart';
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
    with _PlayerSceneWake {
  OverlayEntry? _menuEntry;

  void _closeMenu() {
    _menuEntry?.remove();
    _menuEntry = null;
  }

  void _toggleMenu(LyricsTranslationController controller) {
    if (_menuEntry != null) {
      _closeMenu();
      return;
    }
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
      builder: (overlayContext) => _LyricsAuxiliaryPopover(
        anchorRect: anchorRect,
        controller: controller,
        translationLabel: labels.translation,
        pronunciationLabel: labels.pronunciation,
        failedLabel: l10n.lyricsTranslationFailed,
        unavailableLabel: l10n.lyricsTranslationUnavailable,
        onSelect: _wakeScene,
        onDismiss: _closeMenu,
      ),
    );
    _menuEntry = entry;
    overlay.insert(entry);
  }

  @override
  void dispose() {
    _closeMenu();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LyricsTranslationController>();
    final richEnabled = context.select<PreferencesProvider?, bool>(
      (p) => p?.prefs.richLyricsEnabled ?? false,
    );
    if (!richEnabled && _menuEntry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _closeMenu();
      });
    }
    final l10n = context.l10n;
    final hasPron = richEnabled && controller.pronunciationAvailable;
    final canTrans = controller.canTranslate;
    final showMenu = hasPron && canTrans;
    final onlyPron = hasPron && !canTrans;
    final active = richEnabled
        ? controller.anyAuxiliaryActive
        : (controller.lines != null || controller.busy);
    final labels = _auxLabels(context);

    final String label;
    if (showMenu) {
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

    return GlassIconButton(
      icon: Icons.translate_rounded,
      tooltip: label,
      size: widget.size,
      iconSize: widget.iconSize,
      tapSize: widget.tapSize,
      glass: widget.glass,
      selected: active,
      onPressed: !controller.available
          ? null
          : _waking(
              showMenu
                  ? () => _toggleMenu(controller)
                  : onlyPron
                  ? controller.togglePronunciation
                  : active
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
    with _PlayerSceneWake {
  OverlayEntry? _menuEntry;

  void _closeMenu() {
    _menuEntry?.remove();
    _menuEntry = null;
  }

  void _toggleMenu(LyricsTranslationController controller) {
    if (_menuEntry != null) {
      _closeMenu();
      return;
    }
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
        translationLabel: labels.translation,
        pronunciationLabel: labels.pronunciation,
        failedLabel: l10n.lyricsTranslationFailed,
        unavailableLabel: l10n.lyricsTranslationUnavailable,
        onSelect: _wakeScene,
        onDismiss: _closeMenu,
      ),
    );
    _menuEntry = entry;
    overlay.insert(entry);
  }

  @override
  void dispose() {
    _closeMenu();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LyricsTranslationController>();
    final richEnabled = context.select<PreferencesProvider?, bool>(
      (p) => p?.prefs.richLyricsEnabled ?? false,
    );
    if (!richEnabled && _menuEntry != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _closeMenu();
      });
    }
    final l10n = context.l10n;
    final primary = Theme.of(context).colorScheme.primary;
    final hasPron = richEnabled && controller.pronunciationAvailable;
    final canTrans = controller.canTranslate;
    final showMenu = hasPron && canTrans;
    final onlyPron = hasPron && !canTrans;
    final active = richEnabled
        ? controller.anyAuxiliaryActive
        : (controller.lines != null || controller.busy);
    final labels = _auxLabels(context);

    final String label;
    if (showMenu) {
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

    return IconButton(
      tooltip: label,
      isSelected: active,
      onPressed: !controller.available
          ? null
          : _waking(
              showMenu
                  ? () => _toggleMenu(controller)
                  : onlyPron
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
                : controller.available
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

/// Apple Music 7.0 风格浮动液态玻璃「译文 / 发音」双轨切换菜单。
class _LyricsAuxiliaryPopover extends StatefulWidget {
  final Rect anchorRect;
  final LyricsTranslationController controller;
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
  static const double _estimatedHeight = 104;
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

  @override
  void dispose() {
    _curve.dispose();
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final pad = MediaQuery.paddingOf(context);
    final openAbove =
        widget.anchorRect.top - pad.top >= _estimatedHeight + _gap + 8;

    final double? top = openAbove ? null : widget.anchorRect.bottom + _gap;
    final double? bottom = openAbove
        ? screen.height - widget.anchorRect.top + _gap
        : null;

    // Align horizontally to the anchor's nearer screen side, clamped safely.
    final preferRightAlign = widget.anchorRect.center.dx > screen.width * 0.5;
    final rawLeft = preferRightAlign
        ? widget.anchorRect.right - _menuWidth
        : widget.anchorRect.left;
    final left = rawLeft
        .clamp(
          _edgeMargin,
          math.max(_edgeMargin, screen.width - _menuWidth - _edgeMargin),
        )
        .toDouble();
    final scaleOrigin = Alignment(
      preferRightAlign ? 0.8 : -0.8,
      openAbove ? 1.0 : -1.0,
    );

    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.escape): DismissIntent(),
      },
      child: Actions(
        actions: {
          DismissIntent: CallbackAction<DismissIntent>(
            onInvoke: (_) {
              _dismiss();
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
                width: _menuWidth,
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
                    listenable: widget.controller,
                    builder: (context, _) {
                      final c = widget.controller;
                      final tokens = context.tokens;
                      final radius = BorderRadius.circular(18);
                      final hasHyperShadow =
                          tokens.hyperMaterial && !tokens.powerSaving;
                      final glassMenu = LiquidGlass(
                        borderRadius: radius,
                        blur: 28,
                        tint: 0.10,
                        child: ColoredBox(
                          color: const Color(0xB818181E),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _PopoverToggleRow(
                                key: const ValueKey(
                                  'lyrics-aux-translation-row',
                                ),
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
                              Divider(
                                height: 0.6,
                                thickness: 0.6,
                                indent: 14,
                                endIndent: 14,
                                color: Colors.white.withValues(alpha: 0.14),
                              ),
                              _PopoverToggleRow(
                                key: const ValueKey(
                                  'lyrics-aux-pronunciation-row',
                                ),
                                icon: Icons.abc_rounded,
                                label: widget.pronunciationLabel,
                                checked: c.showPronunciation,
                                loading: false,
                                onTap: () {
                                  widget.onSelect();
                                  c.togglePronunciation();
                                },
                              ),
                            ],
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
  final IconData icon;
  final String label;
  final String? subtitle;
  final bool checked;
  final bool loading;
  final VoidCallback onTap;

  const _PopoverToggleRow({
    super.key,
    required this.icon,
    required this.label,
    this.subtitle,
    required this.checked,
    required this.loading,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      splashColor: Colors.white.withValues(alpha: 0.10),
      highlightColor: Colors.white.withValues(alpha: 0.08),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Icon(
              icon,
              size: 19,
              color: checked ? Colors.white : Colors.white70,
            ),
            const SizedBox(width: 10),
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
                      color: checked ? Colors.white : Colors.white.withValues(alpha: 0.88),
                      fontSize: 14.5,
                      fontWeight: checked ? FontWeight.w600 : FontWeight.w500,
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
                        opacity: checked ? 1.0 : 0.0,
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
    );
  }
}
