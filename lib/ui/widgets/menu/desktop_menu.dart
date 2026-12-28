import 'package:flutter/material.dart';

import '../../../theme/flutify_tokens.dart';
import '../../shell/shell_breakpoints.dart';
import '../liquid_artwork_background.dart';
import '../liquid_glass.dart';
import 'apple_more_menu_route.dart';
import 'hyper_menu_route.dart';
import 'immersive_menu.dart';
import 'menu_line.dart';

/// The immersive player and its submenus share one glass surface.
class GlassMenuScope extends InheritedTheme {
  const GlassMenuScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<GlassMenuScope>() != null;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      GlassMenuScope(child: child);

  @override
  bool updateShouldNotify(GlassMenuScope oldWidget) => false;
}

/// Menus opened in this subtree follow the brightness of the enclosing
/// [Theme]: they no longer use the forced dark glass of [GlassMenuScope], and
/// soft-glass menus no longer flip with the brightness of the flowing
/// background.
///
/// The player screen's ⋯ button (PlayerMenuTheme) uses this so its menu
/// follows the app brightness like the album page does. As an
/// [InheritedTheme] it is captured by the menu route, so submenus opened from
/// the menu get it too.
class MenuFollowsThemeScope extends InheritedTheme {
  const MenuFollowsThemeScope({super.key, required super.child});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MenuFollowsThemeScope>() !=
      null;

  @override
  Widget wrap(BuildContext context, Widget child) =>
      MenuFollowsThemeScope(child: child);

  @override
  bool updateShouldNotify(MenuFollowsThemeScope oldWidget) => false;
}

/// Desktop popup menu (shared by the track menu, sleep timer and right-panel
/// ⋯ menu), styled after the Spotify desktop app: icon + label + shortcut
/// hint / submenu arrow on the right.
class DesktopMenu {
  DesktopMenu._();

  /// Opens at the global position [position] and returns the selected value.
  ///
  /// [hyperWidth] only applies to soft-glass menus: when given, the menu is
  /// laid out at that width (e.g. a single-choice dropdown narrowed to its
  /// option labels); otherwise the default width of [HyperMenuRoute] is used.
  static Future<T?> show<T>(
    BuildContext context,
    Offset position,
    List<PopupMenuEntry<T>> items, {
    double? hyperWidth,
  }) {
    if (ImmersiveMenu.canShow(context, items)) {
      return ImmersiveMenu.show(
        context,
        _anchorRect(context, _overlayBox(context), position),
        items,
        otherwise: () => context.mounted
            ? _show(context, position, items, hyperWidth: hyperWidth)
            : Future.value(),
      );
    }
    return _show(context, position, items, hyperWidth: hyperWidth);
  }

  static RenderBox _overlayBox(BuildContext context) =>
      Navigator.of(
            context,
            rootNavigator: true,
          ).overlay!.context.findRenderObject()!
          as RenderBox;

  static Future<T?> _show<T>(
    BuildContext context,
    Offset position,
    List<PopupMenuEntry<T>> items, {
    double? hyperWidth,
  }) {
    // The menu lives in the root Navigator's Overlay, so global coordinates
    // must be converted to its local ones (in a narrow desktop window it sits
    // below the title bar and does not start at the window origin).
    final overlay = _overlayBox(context);
    final local = overlay.globalToLocal(position);
    final colorScheme = Theme.of(context).colorScheme;
    final hyper = context.tokens.hyperMaterial;
    final glass = GlassMenuScope.of(context) || context.tokens.useNativeGlass;
    if (hyper) {
      // HyperOS 4 popup menu: miuix ArcAnimation (see HyperMenuRoute)
      final navigator = Navigator.of(context, rootNavigator: true);
      return navigator.push(
        HyperMenuRoute<T>(
          anchor: _anchorRect(context, overlay, position),
          items: items,
          width: hyperWidth ?? HyperMenuRoute.defaultWidth,
          theme: _menuTheme(context),
          capturedThemes: InheritedTheme.capture(
            from: context,
            to: navigator.context,
          ),
        ),
      );
    }
    return showMenu<T>(
      context: context,
      useRootNavigator: true,
      position: RelativeRect.fromRect(
        local & const Size(1, 1),
        Offset.zero & overlay.size,
      ),
      color: glass ? Colors.transparent : colorScheme.surfaceContainerHigh,
      surfaceTintColor: glass ? Colors.transparent : null,
      elevation: glass ? 0 : 8,
      menuPadding: glass ? EdgeInsets.zero : null,
      constraints: const BoxConstraints(minWidth: 240, maxWidth: 340),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      items: glass ? [_GlassMenuEntry<T>(items)] : items,
    );
  }

  /// The menu anchor (in Overlay coordinates): the widget itself when the
  /// position hugs the trigger (button menus), otherwise (context menus) a
  /// small square at the pointer.
  static Rect _anchorRect(
    BuildContext context,
    RenderBox overlay,
    Offset position,
  ) {
    final local = overlay.globalToLocal(position);
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize && box.attached) {
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(overlay),
        Offset.zero & box.size,
      );
      // Only menus opened from the widget's bottom-left corner (button menus,
      // see [anchorOf]) anchor to the widget itself; a context menu, even
      // though it lands inside the widget (e.g. a whole track row), should
      // expand from the pointer.
      if ((rect.bottomLeft - local).distance <= 2) return rect;
    }
    return Rect.fromCenter(center: local, width: 24, height: 24);
  }

  /// Theme for soft-glass menus: on the player screen, dark or light based on
  /// the actual brightness of the flowing background; elsewhere the app
  /// theme.
  static ThemeData _menuTheme(BuildContext context) {
    // Player screen ⋯ menu: the enclosing Theme already follows the app
    // brightness, so use it as is
    if (MenuFollowsThemeScope.of(context)) return Theme.of(context);
    final app = Theme.of(overlayContext(context));
    if (!GlassMenuScope.of(context)) return app;
    final lum = LiquidArtworkBackground.luminance.value;
    // The player background is always a darkened cover; default to dark while
    // sampling is pending or when the platform uses the native background.
    final brightness = lum == null || lum < 0.4
        ? Brightness.dark
        : Brightness.light;
    if (brightness == app.brightness) return app;
    final scheme = ColorScheme.fromSeed(
      seedColor: app.colorScheme.primary,
      brightness: brightness,
    );
    // Text and icon colors must switch too, or they keep the app theme's
    // dark / light text
    return app.copyWith(
      brightness: brightness,
      colorScheme: scheme,
      textTheme: app.textTheme.apply(
        bodyColor: scheme.onSurface,
        displayColor: scheme.onSurface,
      ),
      iconTheme: IconThemeData(color: scheme.onSurface),
      dividerColor: scheme.outlineVariant.withValues(alpha: 0.4),
      popupMenuTheme: PopupMenuThemeData(
        labelTextStyle: WidgetStatePropertyAll(
          app.textTheme.labelLarge?.copyWith(color: scheme.onSurface),
        ),
      ),
    );
  }

  /// The context of the root Navigator's Overlay: its Theme is the app's own.
  static BuildContext overlayContext(BuildContext context) =>
      Navigator.of(context, rootNavigator: true).overlay!.context;

  /// Global position of the widget's bottom-left corner (button-triggered
  /// menus open from here).
  static Offset anchorOf(BuildContext context) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return Offset.zero;
    return box.localToGlobal(box.size.bottomLeft(Offset.zero));
  }

  /// A menu item. [shortcut] is the gray shortcut hint on the right; when
  /// [submenu] is true a ▸ is shown on the right.
  static PopupMenuItem<T> item<T>(
    T value,
    IconData icon,
    String label, {
    Color? iconColor,
    String? shortcut,
    bool submenu = false,
    bool enabled = true,
  }) {
    return PopupMenuItem<T>(
      value: value,
      height: 40,
      enabled: enabled,
      child: MenuLineView(
        line: MenuLine(
          icon: icon,
          label: label,
          iconColor: iconColor,
          submenu: submenu,
        ),
        builder: (context) {
          final muted = Theme.of(context).colorScheme.onSurfaceVariant;
          return Row(
            children: [
              Icon(icon, size: 20, color: iconColor),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (shortcut != null) ...[
                const SizedBox(width: 16),
                Text(
                  shortcut,
                  style: Theme.of(
                    context,
                  ).textTheme.bodySmall?.copyWith(color: muted),
                ),
              ],
              if (submenu) ...[
                const SizedBox(width: 8),
                Icon(Icons.arrow_right_rounded, size: 20, color: muted),
              ],
            ],
          );
        },
      ),
    );
  }

  /// An option with a check mark (e.g. the currently active timer preset).
  ///
  /// Soft glass: like HyperOS, no check mark; the selected item just uses the
  /// theme's blue text.
  static PopupMenuItem<T> check<T>(
    T value,
    String label, {
    required bool checked,
  }) {
    return PopupMenuItem<T>(
      value: value,
      height: 40,
      child: MenuLineView(
        line: MenuLine(label: label, checked: checked),
        builder: (context) {
          if (context.tokens.hyperMaterial) {
            return Semantics(
              selected: checked,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: checked
                    ? TextStyle(color: Theme.of(context).colorScheme.primary)
                    : null,
              ),
            );
          }
          return Row(
            children: [
              SizedBox(
                width: 20,
                child: checked
                    ? Icon(
                        Icons.check_rounded,
                        size: 20,
                        color: Theme.of(context).colorScheme.primary,
                      )
                    : null,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// A non-clickable group subheading, e.g. `排序方式` or `查看方式`.
  static PopupMenuItem<T> heading<T>(String label) {
    return PopupMenuItem<T>(
      enabled: false,
      height: 32,
      child: MenuLineView(
        line: MenuLine(label: label, heading: true),
        builder: (context) => Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  static const PopupMenuDivider divider = PopupMenuDivider(height: 8);
}

/// Keeps showMenu's positioning, scrolling, keyboard navigation, and Esc /
/// outside-tap dismissal, but puts the standard menu items in one glass
/// container so each row does not blur the background separately.
class _GlassMenuEntry<T> extends PopupMenuEntry<T> {
  final List<PopupMenuEntry<T>> items;
  const _GlassMenuEntry(this.items);

  @override
  double get height => items.fold(12.0, (total, item) => total + item.height);

  @override
  bool represents(T? value) => items.any((item) => item.represents(value));

  @override
  State<_GlassMenuEntry<T>> createState() => _GlassMenuEntryState<T>();
}

class _GlassMenuEntryState<T> extends State<_GlassMenuEntry<T>> {
  @override
  Widget build(BuildContext context) {
    final items = Material(
      type: MaterialType.transparency,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Column(mainAxisSize: MainAxisSize.min, children: widget.items),
      ),
    );
    final theme = Theme.of(context);
    final native = context.tokens.useNativeGlass;
    // Outside the player, native glass menus follow the app theme. No tint on
    // any of them: a fill over Liquid Glass hides it.
    if (native &&
        (!GlassMenuScope.of(context) || MenuFollowsThemeScope.of(context))) {
      return LiquidGlass(borderRadius: BorderRadius.circular(20), child: items);
    }
    // Theme-following menus (player screen ⋯) use light glass in light mode,
    // with the same base color as the morphing menu (AppleMoreMenu)
    if (MenuFollowsThemeScope.of(context) &&
        theme.brightness == Brightness.light) {
      return LiquidGlass(
        borderRadius: BorderRadius.circular(20),
        child: ColoredBox(color: const Color(0xCCF7F7F8), child: items),
      );
    }
    final dark = ColorScheme.fromSeed(
      seedColor: theme.colorScheme.primary,
      brightness: Brightness.dark,
    );
    return Theme(
      data: theme.copyWith(
        colorScheme: dark,
        textTheme: theme.textTheme.apply(
          bodyColor: Colors.white,
          displayColor: Colors.white,
        ),
        iconTheme: const IconThemeData(color: Colors.white),
        popupMenuTheme: PopupMenuThemeData(
          textStyle: theme.textTheme.labelLarge?.copyWith(color: Colors.white),
        ),
        dividerColor: Colors.white24,
      ),
      child: LiquidGlass(
        borderRadius: BorderRadius.circular(20),
        child: native
            ? items
            : ColoredBox(
                color: Colors.black.withValues(alpha: 0.30),
                child: items,
              ),
      ),
    );
  }
}

/// A menu button with the same parameters as [PopupMenuButton]: when the
/// material is soft glass, iOS native glass or HarmonyOS immersive light, it
/// opens the matching menu at the button ([DesktopMenu.show]); otherwise it uses
/// [PopupMenuButton] as is.
class FlutifyPopupMenuButton<T> extends StatelessWidget {
  const FlutifyPopupMenuButton({
    super.key,
    required this.itemBuilder,
    this.onSelected,
    this.initialValue,
    this.tooltip,
    this.icon,
    this.child,
    this.position,
    this.morph = false,
  });

  final PopupMenuItemBuilder<T> itemBuilder;
  final PopupMenuItemSelected<T>? onSelected;
  final T? initialValue;
  final String? tooltip;
  final Widget? icon;
  final Widget? child;
  final PopupMenuPosition? position;

  /// The ⋯ more button: at phone widths, an Apple Music style context menu
  /// ([AppleMoreMenu]) morphs out of the button regardless of the material
  /// setting; desktop widths are unchanged. Only explicit ⋯ entry points open
  /// it; other dropdown menus are unaffected.
  final bool morph;

  @override
  Widget build(BuildContext context) {
    if (morph &&
        child == null &&
        !ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width)) {
      return AppleMoreMenuSource(
        child: Builder(
          builder: (anchor) => IconButton(
            icon: icon ?? const Icon(Icons.more_horiz_rounded),
            tooltip: tooltip,
            onPressed: () async {
              final value = await AppleMoreMenu.show<T>(
                anchor,
                itemBuilder(anchor),
              );
              if (value != null) onSelected?.call(value);
            },
          ),
        ),
      );
    }
    final tokens = context.tokens;
    if (!tokens.hyperMaterial &&
        !tokens.useNativeGlass &&
        !tokens.useImmersiveGlass) {
      return PopupMenuButton<T>(
        itemBuilder: itemBuilder,
        onSelected: onSelected,
        initialValue: initialValue,
        tooltip: tooltip,
        icon: icon,
        position: position,
        child: child,
      );
    }
    return Builder(
      builder: (anchor) {
        Future<void> open() async {
          final value = await DesktopMenu.show<T>(
            anchor,
            DesktopMenu.anchorOf(anchor),
            itemBuilder(anchor),
          );
          if (value != null) onSelected?.call(value);
        }

        if (child == null) {
          return IconButton(
            icon: icon ?? const Icon(Icons.more_vert_rounded),
            tooltip: tooltip,
            onPressed: open,
          );
        }
        return Tooltip(
          message: tooltip ?? '',
          child: InkWell(
            borderRadius: context.tokens.radius(12),
            onTap: open,
            child: child,
          ),
        );
      },
    );
  }
}
