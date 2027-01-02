import 'package:flutter/material.dart';

import '../widgets/cover_image.dart';
import 'tv_screen.dart';

/// How things look with the frame on them: filled in the opposite color, or,
/// with a picture, larger and outlined. Both can be told from the far end of a
/// room, whatever is around them.
abstract final class TvLook {
  static const Duration time = Duration(milliseconds: 130);
  static const Curve curve = Curves.easeOutCubic;

  static Color fill(BuildContext context, {required bool selected}) {
    final colors = Theme.of(context).colorScheme;
    return selected
        ? colors.inverseSurface
        : colors.onSurface.withValues(alpha: 0.1);
  }

  static Color ink(BuildContext context, {required bool selected}) {
    final colors = Theme.of(context).colorScheme;
    return selected ? colors.onInverseSurface : colors.onSurface;
  }

  static Color faintInk(BuildContext context, {required bool selected}) {
    final colors = Theme.of(context).colorScheme;
    return selected
        ? colors.onInverseSurface.withValues(alpha: 0.75)
        : colors.onSurfaceVariant;
  }
}

/// One button of a [TvButtons].
class TvButton {
  final IconData icon;
  final String label;

  /// Turned on, like a heart that is filled.
  final bool active;

  /// Shown as an icon alone; [label] appears while the frame is on it.
  final bool iconOnly;

  /// Larger than the rest (play).
  final bool large;
  final bool busy;
  final VoidCallback onPressed;

  const TvButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.active = false,
    this.iconOnly = false,
    this.large = false,
    this.busy = false,
  });
}

/// Buttons in a row or a column.
class TvButtons extends StatefulWidget {
  final List<TvButton> buttons;
  final Axis axis;
  final int column;
  final int row;
  final int priority;

  /// The button the frame starts on.
  final int initial;
  final MainAxisAlignment alignment;

  /// Arrow keys that lead nowhere else, for pages that react to them.
  final bool Function(AxisDirection direction)? onEdge;
  final ValueChanged<bool>? onFocus;

  const TvButtons({
    super.key,
    required this.buttons,
    this.axis = Axis.horizontal,
    this.column = 0,
    this.row = 0,
    this.priority = 0,
    this.initial = 0,
    this.alignment = MainAxisAlignment.start,
    this.onEdge,
    this.onFocus,
  });

  @override
  State<TvButtons> createState() => _TvButtonsState();
}

class _TvButtonsState extends State<TvButtons> {
  late final TvSelection _at = TvSelection(index: widget.initial);

  @override
  void didUpdateWidget(TvButtons old) {
    super.didUpdateWidget(old);
    final last = widget.buttons.length - 1;
    if (_at.index > last && last >= 0) _at.index = last;
  }

  @override
  void dispose() {
    _at.dispose();
    super.dispose();
  }

  bool _move(AxisDirection direction, {required bool held}) {
    if (axisDirectionToAxis(direction) == widget.axis) {
      final to = _at.index + (axisDirectionIsReversed(direction) ? -1 : 1);
      if (to >= 0 && to < widget.buttons.length) {
        _at.set(index: to);
        return true;
      }
    }
    return widget.onEdge?.call(direction) ?? false;
  }

  @override
  Widget build(BuildContext context) {
    final vertical = widget.axis == Axis.vertical;
    return TvZone(
      column: widget.column,
      row: widget.row,
      priority: widget.priority,
      enabled: widget.buttons.isNotEmpty,
      onMove: _move,
      onOk: () => widget.buttons[_at.index].onPressed(),
      onFocus: (focused) {
        _at.set(focused: focused);
        widget.onFocus?.call(focused);
      },
      builder: (context, _) => Flex(
        direction: widget.axis,
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: widget.alignment,
        crossAxisAlignment: vertical
            ? CrossAxisAlignment.stretch
            : CrossAxisAlignment.center,
        children: [
          for (final (i, button) in widget.buttons.indexed)
            Padding(
              padding: i == 0
                  ? EdgeInsets.zero
                  : vertical
                  ? const EdgeInsets.only(top: 10)
                  : const EdgeInsets.only(left: 12),
              child: TvSelected(
                selection: _at,
                index: i,
                builder: (context, selected) => GestureDetector(
                  onTap: () {
                    _at.set(index: i);
                    button.onPressed();
                  },
                  child: button.iconOnly
                      ? _RoundButton(button: button, selected: selected)
                      : _LabelButton(button: button, selected: selected),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _LabelButton extends StatelessWidget {
  final TvButton button;
  final bool selected;

  const _LabelButton({required this.button, required this.selected});

  @override
  Widget build(BuildContext context) {
    final ink = TvLook.ink(context, selected: selected);
    final active = button.active && !selected
        ? Theme.of(context).colorScheme.primary
        : ink;
    return AnimatedContainer(
      duration: TvLook.time,
      curve: TvLook.curve,
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: TvLook.fill(context, selected: selected),
        borderRadius: BorderRadius.circular(23),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox.square(
            dimension: 24,
            child: button.busy
                ? Padding(
                    padding: const EdgeInsets.all(3),
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      color: ink,
                    ),
                  )
                : Icon(button.icon, size: 24, color: active),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              button.label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 17,
                height: 1.2,
                fontWeight: FontWeight.w600,
                color: ink,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RoundButton extends StatelessWidget {
  final TvButton button;
  final bool selected;

  const _RoundButton({required this.button, required this.selected});

  @override
  Widget build(BuildContext context) {
    final size = button.large ? 64.0 : 50.0;
    final ink = TvLook.ink(context, selected: selected);
    return Semantics(
      button: true,
      label: button.label,
      child: SizedBox(
        width: size,
        height: size + 24,
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            AnimatedScale(
              scale: selected ? 1.1 : 1,
              duration: TvLook.time,
              child: AnimatedContainer(
                duration: TvLook.time,
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: TvLook.fill(context, selected: selected),
                ),
                child: button.busy
                    ? Padding(
                        padding: EdgeInsets.all(size * 0.3),
                        child: CircularProgressIndicator(
                          strokeWidth: 3,
                          color: ink,
                        ),
                      )
                    : Icon(
                        button.icon,
                        size: button.large ? 38 : 27,
                        color: button.active && !selected
                            ? Theme.of(context).colorScheme.primary
                            : ink,
                      ),
              ),
            ),
            // What the icon means, under it
            if (selected)
              Positioned(
                top: size + 6,
                child: Text(
                  button.label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 14,
                    height: 1.2,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A cover with its name below, for shelves and grids.
class TvCard {
  final String title;
  final String subtitle;
  final String imageUrl;
  final bool circular;
  final IconData icon;

  /// Drawn instead of a picture that isn't there.
  final Color? color;
  final VoidCallback onOpen;
  final VoidCallback? onMenu;

  const TvCard({
    required this.title,
    this.subtitle = '',
    this.imageUrl = '',
    this.circular = false,
    this.icon = Icons.music_note_rounded,
    this.color,
    required this.onOpen,
    this.onMenu,
  });
}

class TvCardView extends StatelessWidget {
  static const double cover = 148;
  static const double gap = 22;
  static const double width = cover + gap;

  /// The cover, two lines below it, and room for the frame.
  static const double height = cover + 66;

  final TvCard card;
  final bool selected;

  const TvCardView({super.key, required this.card, required this.selected});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final radius = BorderRadius.circular(card.circular ? cover : 10);
    return Padding(
      padding: const EdgeInsets.only(right: gap),
      child: Column(
        crossAxisAlignment: card.circular
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          AnimatedScale(
            scale: selected ? 1.07 : 1,
            duration: TvLook.time,
            curve: TvLook.curve,
            child: SizedBox.square(
              dimension: cover,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (card.color case final color?)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: color,
                        borderRadius: radius,
                      ),
                      child: Icon(card.icon, size: 56, color: Colors.white),
                    )
                  else
                    CoverImage(
                      url: card.imageUrl,
                      size: cover,
                      circular: card.circular,
                      borderRadius: card.circular ? null : radius,
                      placeholderIcon: card.icon,
                      filterQuality: FilterQuality.medium,
                    ),
                  if (selected)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: radius,
                        border: Border.all(
                          color: colors.inverseSurface,
                          width: 4,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            card.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 16,
              height: 1.25,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              color: colors.onSurface.withValues(alpha: selected ? 1 : 0.85),
            ),
          ),
          if (card.subtitle.isNotEmpty)
            Text(
              card.subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 14,
                height: 1.3,
                color: colors.onSurfaceVariant,
              ),
            ),
        ],
      ),
    );
  }
}

/// A page's headline.
class TvTitle extends StatelessWidget {
  final String text;
  final int maxLines;
  final double size;

  const TvTitle(this.text, {super.key, this.maxLines = 1, this.size = 30});

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: maxLines,
    overflow: TextOverflow.ellipsis,
    style: TextStyle(
      fontSize: size,
      height: 1.2,
      fontWeight: FontWeight.w700,
      color: Theme.of(context).colorScheme.onSurface,
    ),
  );
}

/// Loading, nothing there, or what went wrong, with a button to do something
/// about it.
class TvMessage extends StatelessWidget {
  final IconData? icon;
  final String title;
  final String message;
  final bool loading;
  final List<TvButton> buttons;
  final int column;
  final int row;

  const TvMessage({
    super.key,
    this.icon,
    this.title = '',
    this.message = '',
    this.buttons = const [],
    this.column = 1,
    this.row = 0,
  }) : loading = false;

  const TvMessage.loading({super.key, this.column = 1, this.row = 0})
    : icon = null,
      title = '',
      message = '',
      buttons = const [],
      loading = true;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    if (loading) {
      return Center(
        child: SizedBox.square(
          dimension: 44,
          child: CircularProgressIndicator(
            strokeWidth: 4,
            color: colors.primary,
          ),
        ),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon case final icon?)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Icon(icon, size: 56, color: colors.onSurfaceVariant),
              ),
            if (title.isNotEmpty)
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 22,
                  height: 1.3,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
            if (message.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 17,
                    height: 1.4,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
            if (buttons.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: TvButtons(
                  buttons: buttons,
                  column: column,
                  row: row,
                  priority: 10,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// One choice of [TvTabs].
class TvTab {
  final String label;
  final bool selected;
  final IconData? icon;
  final bool busy;

  const TvTab(
    this.label, {
    this.selected = false,
    this.icon,
    this.busy = false,
  });
}

/// Small choices in a row above a list. OK picks one.
class TvTabs extends StatefulWidget {
  final List<TvTab> tabs;
  final ValueChanged<int> onPressed;
  final int column;
  final int row;
  final int priority;

  const TvTabs({
    super.key,
    required this.tabs,
    required this.onPressed,
    this.column = 0,
    this.row = 0,
    this.priority = 1,
  });

  @override
  State<TvTabs> createState() => _TvTabsState();
}

class _TvTabsState extends State<TvTabs> {
  final TvSelection _at = TvSelection();
  final ScrollController _scroll = ScrollController();
  final List<GlobalKey> _keys = [];

  @override
  void dispose() {
    _at.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TvTabs old) {
    super.didUpdateWidget(old);
    if (_at.index >= widget.tabs.length) _at.index = 0;
  }

  bool _move(AxisDirection direction, {required bool held}) {
    if (axisDirectionToAxis(direction) != Axis.horizontal) return false;
    final to = _at.index + (direction == AxisDirection.right ? 1 : -1);
    if (to < 0) return false;
    if (to >= widget.tabs.length) return true;
    _at.set(index: to);
    final target = _keys[to].currentContext;
    if (target != null) {
      Scrollable.ensureVisible(
        target,
        alignment: 0.5,
        duration: const Duration(milliseconds: 160),
      );
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    while (_keys.length < widget.tabs.length) {
      _keys.add(GlobalKey());
    }
    return TvZone(
      column: widget.column,
      row: widget.row,
      priority: widget.priority,
      enabled: widget.tabs.isNotEmpty,
      onMove: _move,
      onOk: () => widget.onPressed(_at.index),
      onEnter: (from) {
        // To the one that is on, wherever the frame was before
        final on = widget.tabs.indexWhere((t) => t.selected);
        if (from != null && on >= 0) _at.set(index: on);
      },
      onFocus: (focused) => _at.set(focused: focused),
      builder: (context, _) => SizedBox(
        height: 40,
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final (i, tab) in widget.tabs.indexed)
                Padding(
                  key: _keys[i],
                  padding: const EdgeInsets.only(right: 10),
                  child: TvSelected(
                    selection: _at,
                    index: i,
                    builder: (context, selected) {
                      final ink = selected
                          ? colors.onInverseSurface
                          : tab.selected
                          ? colors.onPrimary
                          : colors.onSurface;
                      return GestureDetector(
                        onTap: () {
                          _at.set(index: i);
                          widget.onPressed(i);
                        },
                        child: AnimatedContainer(
                          duration: TvLook.time,
                          height: 40,
                          alignment: Alignment.center,
                          padding: EdgeInsets.symmetric(
                            horizontal: tab.label.isEmpty ? 11 : 20,
                          ),
                          decoration: BoxDecoration(
                            color: selected
                                ? colors.inverseSurface
                                : tab.selected
                                ? colors.primary
                                : colors.onSurface.withValues(alpha: 0.1),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: tab.busy
                              ? SizedBox.square(
                                  dimension: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: ink,
                                  ),
                                )
                              : tab.icon != null
                              ? Icon(tab.icon, size: 20, color: ink)
                              : Text(
                                  tab.label,
                                  maxLines: 1,
                                  style: TextStyle(
                                    fontSize: 16,
                                    height: 1.2,
                                    fontWeight: FontWeight.w600,
                                    color: ink,
                                  ),
                                ),
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
