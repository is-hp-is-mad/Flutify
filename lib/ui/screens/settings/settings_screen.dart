import 'package:flutter/material.dart';

import '../../../l10n/l10n.dart';
import '../../../theme/flutify_tokens.dart';
import '../../shell/shell_breakpoints.dart';
import '../../widgets/filter_pill.dart';
import '../../widgets/hyper_surface.dart';
import '../../widgets/native_glass.dart';
import 'settings_category.dart';
import 'widgets/account_card.dart';
import 'widgets/settings_section.dart';

/// Settings page, grouped into the categories of [SettingsCategory].
///
/// Every setting takes effect immediately and is saved automatically, with no
/// "Save" button. There are two layouts depending on the window form:
/// - Mobile: a list of categories under the account card (as in the system
///   settings of phones); tapping one opens a page with only its groups;
/// - Desktop: embedded in the main frame's content area (the top bar handles
///   going back), with the categories on the left and the groups of the
///   selected one on the right; in a narrow content area the categories move
///   above the groups.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, this.category});

  /// The category to show. On phones null means the category list; on desktop
  /// it is only the initial selection (null selects the first).
  final SettingsCategory? category;

  /// Route name used when pushing into the desktop content area, to avoid
  /// opening it twice.
  static const String routeName = '/settings';

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  // Kept here rather than in the desktop layout, so the selection survives
  // dragging the window narrow and wide again
  late SettingsCategory _selected =
      widget.category ?? SettingsCategory.values.first;

  @override
  Widget build(BuildContext context) {
    // Choose the layout by where the page actually lives: only when embedded in
    // the desktop content area (with a top bar handling back) is the desktop
    // layout used. In the phone layout the settings page is pushed full screen
    // on the root Navigator, and it stays a full-screen page even when a tablet
    // turns to landscape and the window gets wider, so it keeps the phone
    // layout with a back button that stays clear of the status bar
    // (width-limited and centered); otherwise there wouldn't even be a button
    // to leave.
    final desktop =
        DesktopContentScope.of(context) &&
        ShellBreakpoints.isDesktop(MediaQuery.sizeOf(context).width);
    if (desktop) {
      return _DesktopSettings(
        selected: _selected,
        onSelected: (category) {
          // Text fields save when they lose focus, and a tap elsewhere doesn't
          // take it from them on touch screens. Anything else keeps the focus:
          // without it the shell gets no keyboard shortcuts
          final focus = FocusManager.instance.primaryFocus;
          if (focus?.context?.findAncestorWidgetOfExactType<EditableText>() !=
              null) {
            focus!.unfocus();
          }
          setState(() => _selected = category);
        },
      );
    }
    final category = widget.category;
    return category == null
        ? _MobileSettings(
            title: context.l10n.commonSettings,
            children: [
              const AccountCard(),
              const SizedBox(height: 28),
              SettingsSection(
                title: '',
                children: [
                  for (final entry in SettingsCategory.values)
                    _CategoryTile(entry),
                ],
              ),
            ],
          )
        : _MobileSettings(
            title: category.title(context),
            children: category.sections,
          );
  }
}

/// A category in the phone list: icon, name, what is inside.
class _CategoryTile extends StatelessWidget {
  const _CategoryTile(this.category);

  final SettingsCategory category;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    return SettingsTile(
      key: category.key,
      leading: DecoratedBox(
        decoration: BoxDecoration(
          color: colorScheme.primary.withValues(alpha: 0.12),
          borderRadius: context.tokens.radius(10),
        ),
        child: SizedBox.square(
          dimension: 36,
          child: Icon(category.icon, size: 20, color: colorScheme.primary),
        ),
      ),
      title: category.title(context),
      subtitle: category.summary(context),
      trailing: Icon(
        Icons.chevron_right_rounded,
        color: colorScheme.onSurfaceVariant,
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: SettingsScreen.routeName),
          builder: (_) => SettingsScreen(category: category),
        ),
      ),
    );
  }
}

/// Mobile: single column, width limited to 720 (so it doesn't stretch too far
/// on a landscape tablet).
class _MobileSettings extends StatefulWidget {
  const _MobileSettings({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  State<_MobileSettings> createState() => _MobileSettingsState();
}

class _MobileSettingsState extends State<_MobileSettings> {
  final _scroll = ScrollController();
  bool _floating = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    final f = _scroll.hasClients && _scroll.offset > 4;
    if (f != _floating) setState(() => _floating = f);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hyper = context.tokens.hyperMaterial;
    return Scaffold(
      extendBodyBehindAppBar: hyper,
      appBar: AppBar(
        title: Text(widget.title),
        backgroundColor: hyper ? Colors.transparent : null,
        flexibleSpace: hyper ? HyperAppBarBackground.appBar() : null,
        leadingWidth: nativeGlassLeadingWidth(context),
        leading: hyper
            ? HyperBackButton(
                floating: _floating,
                onPressed: () => Navigator.maybePop(context),
              )
            : nativeGlassBackButton(context),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              controller: _scroll,
              padding: EdgeInsets.fromLTRB(
                16,
                16 +
                    (hyper
                        ? MediaQuery.paddingOf(context).top + kToolbarHeight
                        : 0),
                16,
                MediaQuery.paddingOf(context).bottom + 40,
              ),
              children: widget.children,
            ),
          ),
        ),
      ),
    );
  }
}

/// Desktop: categories and the groups of the selected one, side by side when
/// the content area is at least [_sideBySideWidth] wide, otherwise stacked.
/// The groups are a single column no wider than [_groupsMaxWidth].
class _DesktopSettings extends StatelessWidget {
  const _DesktopSettings({required this.selected, required this.onSelected});

  final SettingsCategory selected;
  final ValueChanged<SettingsCategory> onSelected;

  /// Leaves the groups about as wide as on a phone. A 1366 px window with the
  /// sidebar and the now playing panel open still has this much.
  static const double _sideBySideWidth = 660;
  static const double _railWidth = 208;
  static const double _groupsMaxWidth = 760;
  static const double _margin = 32;
  static const double _gap = 24;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = Text(
      context.l10n.commonSettings,
      style: theme.textTheme.headlineMedium?.copyWith(
        fontWeight: FontWeight.w600,
        letterSpacing: -0.5,
      ),
    );
    // Trailing space = the floating playback bar's footprint (MediaQuery bottom
    // padding) + base spacing
    final bottom = MediaQuery.paddingOf(context).bottom + 48;

    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxWidth < _sideBySideWidth) {
            return _groups(
              // The categories scroll along here, so the view stays the same:
              // the one just picked keeps the focus
              key: const ValueKey('settings-groups'),
              padding: EdgeInsets.fromLTRB(_margin, 28, _margin, bottom),
              header: [
                heading,
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final category in SettingsCategory.values)
                      _CategoryPill(
                        key: category.key,
                        category: category,
                        selected: category == selected,
                        onTap: () => onSelected(category),
                      ),
                  ],
                ),
                const SizedBox(height: 24),
              ],
            );
          }
          return Align(
            alignment: Alignment.topCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: _margin * 2 + _railWidth + _gap + _groupsMaxWidth,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: _margin + _railWidth,
                    child: SingleChildScrollView(
                      primary: false,
                      padding: EdgeInsets.fromLTRB(_margin, 28, 0, bottom),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(left: 12),
                            child: heading,
                          ),
                          const SizedBox(height: 20),
                          for (final category in SettingsCategory.values)
                            _RailItem(
                              key: category.key,
                              category: category,
                              selected: category == selected,
                              onTap: () => onSelected(category),
                            ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    child: _groups(
                      // A new category starts from its top
                      key: ValueKey(selected),
                      padding: EdgeInsets.fromLTRB(_gap, 34, _margin, bottom),
                      header: [
                        Padding(
                          padding: const EdgeInsets.only(left: 16),
                          child: Text(
                            selected.title(context),
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _groups({
    required Key key,
    required EdgeInsets padding,
    required List<Widget> header,
  }) => SingleChildScrollView(
    key: key,
    padding: padding,
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: _groupsMaxWidth),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ...header,
            // Fresh group state for each category
            KeyedSubtree(
              key: ValueKey(('groups', selected)),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: selected.sections,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// A category above the groups when the content area is narrow: a [FilterPill]
/// that also works from the keyboard and tells screen readers its state.
class _CategoryPill extends StatefulWidget {
  const _CategoryPill({
    super.key,
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final SettingsCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_CategoryPill> createState() => _CategoryPillState();
}

class _CategoryPillState extends State<_CategoryPill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: widget.selected,
    child: FocusableActionDetector(
      onShowFocusHighlight: (focused) => setState(() => _focused = focused),
      actions: {
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (_) {
            widget.onTap();
            return null;
          },
        ),
      },
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: ShapeDecoration(
          shape: StadiumBorder(
            side: _focused
                ? BorderSide(
                    color: Theme.of(context).colorScheme.primary,
                    width: 2,
                  )
                : BorderSide.none,
          ),
        ),
        child: FilterPill(
          label: widget.category.title(context),
          isSelected: widget.selected,
          onTap: widget.onTap,
        ),
      ),
    ),
  );
}

/// A category in the desktop layout's left column.
class _RailItem extends StatelessWidget {
  const _RailItem({
    super.key,
    required this.category,
    required this.selected,
    required this.onTap,
  });

  final SettingsCategory category;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final color = selected ? colorScheme.primary : colorScheme.onSurface;
    final radius = context.tokens.radius(12);
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Semantics(
        selected: selected,
        child: Material(
          color: selected
              ? colorScheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: radius,
          child: InkWell(
            borderRadius: radius,
            mouseCursor: SystemMouseCursors.click,
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Icon(category.icon, size: 20, color: color),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        category.title(context),
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: color,
                          fontWeight: selected
                              ? FontWeight.w600
                              : FontWeight.w500,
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
    );
  }
}
