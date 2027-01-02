import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/platform/tv_performance.dart';
import '../widgets/cover_image.dart';
import 'tv_controls.dart';
import 'tv_lists.dart';
import 'tv_screen.dart';

/// One line of a [showTvMenu].
class TvMenuItem<T> {
  final T value;
  final String label;
  final String subtitle;
  final IconData? icon;

  /// What is chosen now.
  final bool selected;

  const TvMenuItem(
    this.value,
    this.label, {
    this.subtitle = '',
    this.icon,
    this.selected = false,
  });
}

/// A list to choose from, on the right side of the screen. Null when it was
/// left with Back.
///
/// [more] are lines that have to be loaded first. [emptyMessage] and
/// [failedMessage] stand in for lines that never came.
Future<T?> showTvMenu<T extends Object>(
  BuildContext context, {
  required String title,
  String subtitle = '',
  String? imageUrl,
  required List<TvMenuItem<T>> items,
  Future<List<TvMenuItem<T>>>? more,
  String emptyMessage = '',
  String failedMessage = '',
}) => showTvPanel<T>(
  context,
  (context) => _TvMenu<T>(
    title: title,
    subtitle: subtitle,
    imageUrl: imageUrl,
    items: items,
    more: more,
    emptyMessage: emptyMessage,
    failedMessage: failedMessage,
  ),
);

/// Asks before something that can't be undone. The frame starts on the answer
/// that changes nothing.
Future<bool> showTvConfirm(
  BuildContext context, {
  required String title,
  required String message,
  required String confirmLabel,
  required String cancelLabel,
  bool destructive = false,
}) async {
  final answer = await showTvPanel<bool>(
    context,
    (context) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TvPanelHeader(title: title),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Text(
              message,
              style: TextStyle(
                fontSize: 17,
                height: 1.45,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, TvMetrics.bottom),
          child: TvButtons(
            axis: Axis.vertical,
            initial: destructive ? 1 : 0,
            buttons: [
              TvButton(
                icon: destructive
                    ? Icons.delete_outline_rounded
                    : Icons.check_rounded,
                label: confirmLabel,
                onPressed: () => Navigator.of(context).pop(true),
              ),
              TvButton(
                icon: Icons.close_rounded,
                label: cancelLabel,
                onPressed: () => Navigator.of(context).pop(false),
              ),
            ],
          ),
        ),
      ],
    ),
  );
  return answer ?? false;
}

/// Puts [builder] over the right side of the page.
Future<T?> showTvPanel<T extends Object>(
  BuildContext context,
  WidgetBuilder builder,
) => showGeneralDialog<T>(
  context: context,
  barrierDismissible: true,
  barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
  barrierColor: Colors.black54,
  transitionDuration: TvPerformance.isLow
      ? Duration.zero
      : const Duration(milliseconds: 180),
  // Not faded in as well: that is drawn twice in every frame
  transitionBuilder: (context, animation, _, child) => SlideTransition(
    position: Tween(
      begin: const Offset(0.44, 0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
    child: child,
  ),
  pageBuilder: (context, _, _) => Align(
    alignment: Alignment.centerRight,
    child: SizedBox(
      width: 420,
      height: double.infinity,
      child: ColoredBox(
        color: Theme.of(context).colorScheme.surfaceContainerHigh,
        child: TvScreen(transparent: true, child: builder(context)),
      ),
    ),
  ),
);

/// The top of a panel: what it is about.
class TvPanelHeader extends StatelessWidget {
  final String title;
  final String subtitle;
  final String? imageUrl;

  const TvPanelHeader({
    super.key,
    required this.title,
    this.subtitle = '',
    this.imageUrl,
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(28, TvMetrics.top, 28, 14),
      child: Row(
        children: [
          if (imageUrl case final url?) ...[
            CoverImage(
              url: url,
              size: 60,
              borderRadius: BorderRadius.circular(8),
            ),
            const SizedBox(width: 16),
          ],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TvTitle(title, size: 22, maxLines: 2),
                if (subtitle.isNotEmpty)
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.35,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _TvMenu<T extends Object> extends StatefulWidget {
  final String title;
  final String subtitle;
  final String? imageUrl;
  final List<TvMenuItem<T>> items;
  final Future<List<TvMenuItem<T>>>? more;
  final String emptyMessage;
  final String failedMessage;

  const _TvMenu({
    required this.title,
    required this.subtitle,
    required this.imageUrl,
    required this.items,
    required this.more,
    required this.emptyMessage,
    required this.failedMessage,
  });

  @override
  State<_TvMenu<T>> createState() => _TvMenuState<T>();
}

class _TvMenuState<T extends Object> extends State<_TvMenu<T>> {
  late List<TvMenuItem<T>> _items = widget.items;
  late bool _loading = widget.more != null;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    final more = widget.more;
    if (more == null) return;
    var items = <TvMenuItem<T>>[];
    try {
      items = await more;
    } catch (_) {
      // What was there from the start can still be chosen
      _failed = true;
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _items = [...widget.items, ...items];
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _items.indexWhere((i) => i.selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TvPanelHeader(
          title: widget.title,
          subtitle: widget.subtitle,
          imageUrl: widget.imageUrl,
        ),
        Expanded(
          child: TvList(
            count: _items.length,
            extent: _items.any((i) => i.subtitle.isNotEmpty) ? 66 : 56,
            initial: selected < 0 ? 0 : selected,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, TvMetrics.bottom),
            onOk: (i) => Navigator.of(context).pop(_items[i].value),
            builder: (context, i, on) =>
                TvMenuRow(item: _items[i], selected: on),
          ),
        ),
        if (!_loading && _items.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 0, 28, TvMetrics.bottom),
            child: TvMessage(
              message: _failed ? widget.failedMessage : widget.emptyMessage,
              column: 0,
              buttons: [
                TvButton(
                  icon: Icons.close_rounded,
                  label: MaterialLocalizations.of(context).closeButtonLabel,
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        if (_loading)
          const Padding(
            padding: EdgeInsets.only(bottom: TvMetrics.bottom),
            child: Center(
              child: SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(strokeWidth: 3),
              ),
            ),
          ),
      ],
    );
  }
}

class TvMenuRow extends StatelessWidget {
  final TvMenuItem<Object?> item;
  final bool selected;

  const TvMenuRow({super.key, required this.item, required this.selected});

  @override
  Widget build(BuildContext context) {
    final ink = TvLook.ink(context, selected: selected);
    final accent = Theme.of(context).colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? TvLook.fill(context, selected: true) : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              if (item.icon case final icon?) ...[
                Icon(icon, size: 25, color: ink),
                const SizedBox(width: 16),
              ],
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 17,
                        height: 1.25,
                        fontWeight: FontWeight.w600,
                        color: ink,
                      ),
                    ),
                    if (item.subtitle.isNotEmpty)
                      Text(
                        item.subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          color: TvLook.faintInk(context, selected: selected),
                        ),
                      ),
                  ],
                ),
              ),
              if (item.selected) ...[
                const SizedBox(width: 12),
                Icon(
                  Icons.check_rounded,
                  size: 24,
                  color: selected ? ink : accent,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Asks for a word or two: opens the system's keyboard right away. Null when
/// it was left without one.
Future<String?> showTvTextPrompt(
  BuildContext context, {
  required String title,
  String initial = '',
  String hint = '',
  bool obscure = false,
  TextInputType? type,
}) => showTvPanel<String>(
  context,
  (context) => _TvTextPrompt(
    title: title,
    initial: initial,
    hint: hint,
    obscure: obscure,
    type: type,
  ),
);

class _TvTextPrompt extends StatefulWidget {
  final String title;
  final String initial;
  final String hint;
  final bool obscure;
  final TextInputType? type;

  const _TvTextPrompt({
    required this.title,
    required this.initial,
    required this.hint,
    required this.obscure,
    required this.type,
  });

  @override
  State<_TvTextPrompt> createState() => _TvTextPromptState();
}

class _TvTextPromptState extends State<_TvTextPrompt> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_text.text.trim());

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TvPanelHeader(title: widget.title),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 28),
        child: TvTextField(
          controller: _text,
          hint: widget.hint,
          obscure: widget.obscure,
          type: widget.type,
          autofocus: true,
          onSubmitted: (_) => _submit(),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(28, 20, 28, 0),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TvButtons(
            row: 1,
            buttons: [
              TvButton(
                icon: Icons.check_rounded,
                label: MaterialLocalizations.of(context).okButtonLabel,
                onPressed: _submit,
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// A text field as one stop for the remote control: OK opens the keyboard,
/// and leaving the keyboard puts the frame back on the field.
class TvTextField extends StatefulWidget {
  final TextEditingController controller;
  final String hint;
  final bool obscure;
  final TextInputType? type;
  final TextInputAction action;

  /// Opens the keyboard as soon as the page shows.
  final bool autofocus;
  final int column;
  final int row;
  final int priority;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  const TvTextField({
    super.key,
    required this.controller,
    this.hint = '',
    this.obscure = false,
    this.type,
    this.action = TextInputAction.done,
    this.autofocus = false,
    this.column = 0,
    this.row = 0,
    this.priority = 20,
    this.onChanged,
    this.onSubmitted,
  });

  @override
  State<TvTextField> createState() => TvTextFieldState();
}

class TvTextFieldState extends State<TvTextField> {
  final GlobalKey<TvZoneState> _zone = GlobalKey();
  late final FocusNode _typing = FocusNode(
    debugLabel: 'tv-typing',
    skipTraversal: true,
    onKeyEvent: _onKey,
  );

  @override
  void initState() {
    super.initState();
    if (widget.autofocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) edit();
      });
    }
  }

  @override
  void dispose() {
    _typing.dispose();
    super.dispose();
  }

  void edit() {
    TvScreen.of(context).touched();
    _typing.requestFocus();
  }

  /// With the keyboard gone (Back closes only that), up and down leave the
  /// field like any other thing.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final direction = TvZoneState.directionOf(event.logicalKey);
    if (direction != AxisDirection.up && direction != AxisDirection.down) {
      return KeyEventResult.ignored;
    }
    if (event is KeyDownEvent) {
      _zone.currentState
        ?..focus()
        ..move(direction!);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TvZone(
      key: _zone,
      column: widget.column,
      row: widget.row,
      priority: widget.priority,
      onMove: (_, {required held}) => false,
      onOk: edit,
      builder: (context, focused) => GestureDetector(
        onTap: edit,
        child: AnimatedContainer(
          duration: TvLook.time,
          height: 54,
          padding: const EdgeInsets.symmetric(horizontal: 18),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: colors.onSurface.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(27),
            border: Border.all(
              width: 3,
              color: focused ? colors.inverseSurface : Colors.transparent,
            ),
          ),
          child: TextField(
            controller: widget.controller,
            focusNode: _typing,
            obscureText: widget.obscure,
            keyboardType: widget.type,
            textInputAction: widget.action,
            onChanged: widget.onChanged,
            onSubmitted: (text) {
              _zone.currentState?.focus();
              widget.onSubmitted?.call(text);
            },
            style: TextStyle(fontSize: 19, color: colors.onSurface),
            // The field is drawn around it
            decoration: InputDecoration(
              isCollapsed: true,
              filled: false,
              contentPadding: EdgeInsets.zero,
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              hintText: widget.hint,
              hintStyle: TextStyle(
                fontSize: 19,
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A longer text in a panel: up and down scroll it.
class TvTextPanel extends StatefulWidget {
  final String title;
  final String subtitle;
  final String? imageUrl;
  final String text;

  const TvTextPanel({
    super.key,
    required this.title,
    this.subtitle = '',
    this.imageUrl,
    required this.text,
  });

  @override
  State<TvTextPanel> createState() => _TvTextPanelState();
}

class _TvTextPanelState extends State<TvTextPanel> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _move(AxisDirection direction, {required bool held}) {
    if (axisDirectionToAxis(direction) != Axis.vertical) return false;
    if (!_scroll.hasClients) return true;
    final by = direction == AxisDirection.down ? 120.0 : -120.0;
    tvScrollTo(_scroll, _scroll.offset + by, held: held);
    return true;
  }

  @override
  Widget build(BuildContext context) => TvZone(
    onMove: _move,
    onOk: () => Navigator.of(context).pop(),
    builder: (context, _) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TvPanelHeader(
          title: widget.title,
          subtitle: widget.subtitle,
          imageUrl: widget.imageUrl,
        ),
        Expanded(
          child: SingleChildScrollView(
            controller: _scroll,
            padding: const EdgeInsets.fromLTRB(28, 4, 28, TvMetrics.bottom),
            child: Text(
              widget.text,
              style: TextStyle(
                fontSize: 17,
                height: 1.5,
                color: Theme.of(context).colorScheme.onSurface,
              ),
            ),
          ),
        ),
      ],
    ),
  );
}
