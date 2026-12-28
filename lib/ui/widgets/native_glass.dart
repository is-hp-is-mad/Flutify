import 'package:flutter/foundation.dart' show mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show PlatformViewHitTestBehavior;
import 'package:flutter/services.dart';

import '../../theme/flutify_tokens.dart';

/// The native view samples the scene behind it. Keep all content and input
/// above it in Flutter, including during interactive player transitions.
///
/// Each instance is a live UIKit view: use it for navigation, controls, menus
/// and dialogs, and never for the rows of a list.
class NativeGlass extends StatefulWidget {
  const NativeGlass({
    super.key,
    required this.borderRadius,
    required this.child,
    this.brightness,
  });

  final BorderRadius borderRadius;
  final Widget child;

  /// Brightness of the glass; follows the enclosing [Theme] when null. Pass it
  /// where the content has a color of its own, such as white icons over a
  /// photo.
  final Brightness? brightness;

  @override
  State<NativeGlass> createState() => _NativeGlassState();
}

class _NativeGlassState extends State<NativeGlass> {
  static const String _viewType = 'com.flutify/native_glass';

  MethodChannel? _channel;

  /// What the live view currently shows: the parameters of the first build,
  /// then whatever was sent last.
  Map<String, Object>? _sent;

  Map<String, Object> _params(BuildContext context) => {
    'dark':
        (widget.brightness ?? Theme.of(context).brightness) == Brightness.dark,
    'radius': widget.borderRadius.topLeft.x,
  };

  /// Flutter only sends creationParams when a view is created; later changes
  /// go to the live view.
  void _sync(Map<String, Object> params) {
    final channel = _channel;
    if (channel == null || mapEquals(_sent, params)) return;
    _sent = params;
    channel.invokeMethod<void>('update', params).ignore();
  }

  @override
  Widget build(BuildContext context) {
    final params = _params(context);
    _sent ??= params;
    _sync(params);
    return Stack(
      fit: StackFit.passthrough,
      children: [
        Positioned.fill(
          child: IgnorePointer(
            child: ExcludeSemantics(
              child: UiKitView(
                viewType: _viewType,
                creationParams: params,
                creationParamsCodec: const StandardMessageCodec(),
                hitTestBehavior: PlatformViewHitTestBehavior.transparent,
                onPlatformViewCreated: (id) {
                  _channel = MethodChannel('${_viewType}_$id');
                  // They may have changed while the view was being created.
                  _sync(params);
                },
              ),
            ),
          ),
        ),
        ClipRRect(borderRadius: widget.borderRadius, child: widget.child),
      ],
    );
  }
}

/// A round glass button of the navigation layer (back, close). The icon keeps
/// the color it is given; everything else follows the platform.
class NativeGlassButton extends StatelessWidget {
  const NativeGlassButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.brightness,
  });

  /// The standard back and close buttons of the iOS 26 navigation bar.
  static const double size = 44;

  final Widget icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: NativeGlass(
      borderRadius: BorderRadius.circular(size / 2),
      brightness: brightness,
      child: Material(
        type: MaterialType.transparency,
        child: IconButton(
          icon: icon,
          tooltip: tooltip,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints.tightFor(width: size, height: size),
          onPressed: onPressed,
        ),
      ),
    ),
  );
}

/// The back button of a page bar when the native material is on, and null
/// otherwise, so the bar keeps its own default. Null as well where there is
/// nothing to go back to.
Widget? nativeGlassBackButton(BuildContext context) {
  if (!context.tokens.useNativeGlass) return null;
  if (!(ModalRoute.of(context)?.impliesAppBarDismissal ?? false)) return null;
  return Align(
    alignment: AlignmentDirectional.centerEnd,
    child: NativeGlassButton(
      icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: () => Navigator.of(context).maybePop(),
    ),
  );
}

/// The `leadingWidth` of an app bar with [nativeGlassBackButton]: unlike a bare
/// arrow, the 44 pt circle shows its edge, which lines up with the page's 16 pt
/// margin.
double? nativeGlassLeadingWidth(BuildContext context) =>
    context.tokens.useNativeGlass ? 60 : null;

/// Style of a [MenuAnchor] whose items are laid on one [NativeGlassMenuPanel]:
/// the menu itself draws nothing.
MenuStyle nativeGlassMenuStyle(BorderRadius radius, double width) => MenuStyle(
  minimumSize: WidgetStatePropertyAll(Size(width, 0)),
  maximumSize: WidgetStatePropertyAll(Size(width, double.infinity)),
  backgroundColor: const WidgetStatePropertyAll(Colors.transparent),
  surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
  shadowColor: const WidgetStatePropertyAll(Colors.transparent),
  elevation: const WidgetStatePropertyAll(0),
  shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: radius)),
  padding: const WidgetStatePropertyAll(EdgeInsets.zero),
);

/// All items of a dropdown on one piece of glass, instead of one per row.
class NativeGlassMenuPanel extends StatelessWidget {
  const NativeGlassMenuPanel({
    super.key,
    required this.borderRadius,
    required this.children,
  });

  final BorderRadius borderRadius;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => NativeGlass(
    borderRadius: borderRadius,
    child: Padding(
      padding: const EdgeInsets.all(8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}
