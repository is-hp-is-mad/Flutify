import 'package:flutter/material.dart';
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:hyper_glass/hyper_ui.dart' show Decelerate, hyperSpring;

import '../../theme/flutify_tokens.dart';
import 'hyper_surface.dart';
import 'native_glass.dart';

/// App-wide entry point for dialogs and bottom sheets.
///
/// With the MD3E material it behaves exactly like Flutter's [showDialog] /
/// [showModalBottomSheet]; with soft glass it switches to HyperOS's barrier,
/// animations and color-blended blur surfaces. With iOS native glass only the
/// surface changes. Callers don't need to branch.
Color _hyperBarrier(BuildContext context) => Colors.black.withValues(
  alpha: Theme.of(context).brightness == Brightness.dark ? 0.45 : 0.3,
);

/// Dialog entrance spring (PhoneDialogAnim: damping ratio 0.82, response 0.3
/// s).
class _DialogSpring extends Curve {
  const _DialogSpring();

  static const Duration duration = Duration(milliseconds: 420);
  static final SpringSimulation _spring = SpringSimulation(
    hyperSpring(0.82, 0.3),
    0,
    1,
    0,
  );

  @override
  double transformInternal(double t) =>
      _spring.x(t * duration.inMilliseconds / 1000);
}

/// 420 ms entrance (spring), 200 ms exit (decelerate 1.5): a route has only one
/// duration, so the exit runs in the second part of the animation.
const double _exitStart = 1 - 200 / 420;

/// See the file header. Parameters have the same names and meanings as
/// [showDialog].
Future<T?> showAppDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useRootNavigator = true,
  bool barrierDismissible = true,
  Color? barrierColor,
}) {
  if (!context.tokens.hyperMaterial) {
    return showDialog<T>(
      context: context,
      builder: builder,
      useRootNavigator: useRootNavigator,
      barrierDismissible: barrierDismissible,
      barrierColor: barrierColor,
    );
  }
  final navigator = Navigator.of(context, rootNavigator: useRootNavigator);
  final themes = InheritedTheme.capture(from: context, to: navigator.context);
  final still = context.reduceMotion;
  return showGeneralDialog<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    barrierDismissible: barrierDismissible,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: _hyperBarrier(context),
    transitionDuration: still ? Duration.zero : _DialogSpring.duration,
    pageBuilder: (_, _, _) =>
        themes.wrap(SafeArea(child: Builder(builder: builder))),
    transitionBuilder: (_, animation, _, child) => AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (_, child) {
        final t = animation.value;
        final v = animation.status == AnimationStatus.reverse
            ? const Decelerate(
                1.5,
              ).transform(((t - _exitStart) / (1 - _exitStart)).clamp(0.0, 1.0))
            : const _DialogSpring().transform(t);
        return Opacity(
          opacity: v.clamp(0.0, 1.0),
          child: Transform.translate(
            offset: Offset(0, (1 - v) * 120),
            child: child,
          ),
        );
      },
    ),
  );
}

/// See the file header. Parameters have the same names and meanings as
/// [showModalBottomSheet]. Sheets given a [backgroundColor] bring their own
/// surface (the lyrics sheet) and are shown as-is with either material.
Future<T?> showAppBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool useRootNavigator = false,
  bool isScrollControlled = false,
  bool useSafeArea = false,
  bool? showDragHandle,
  Color? backgroundColor,
}) {
  final native = context.tokens.useNativeGlass;
  if (!(context.tokens.hyperMaterial || native) || backgroundColor != null) {
    return showModalBottomSheet<T>(
      context: context,
      builder: builder,
      useRootNavigator: useRootNavigator,
      isScrollControlled: isScrollControlled,
      useSafeArea: useSafeArea,
      showDragHandle: showDragHandle,
      backgroundColor: backgroundColor,
    );
  }
  final handle =
      showDragHandle ??
      Theme.of(context).bottomSheetTheme.showDragHandle ??
      false;
  return showModalBottomSheet<T>(
    context: context,
    useRootNavigator: useRootNavigator,
    isScrollControlled: isScrollControlled,
    useSafeArea: useSafeArea,
    showDragHandle: false, // drawn in the surface, or it floats in midair
    backgroundColor: Colors.transparent,
    elevation: 0,
    barrierColor: native ? null : _hyperBarrier(context),
    builder: (sheetContext) => native
        ? _NativeSheetSurface(handle: handle, child: builder(sheetContext))
        : _HyperSheetSurface(handle: handle, child: builder(sheetContext)),
  );
}

/// Color-blended blur surface for bottom sheets (dialog material, still sheet
/// shaped).
class _HyperSheetSurface extends StatelessWidget {
  final bool handle;
  final Widget child;

  const _HyperSheetSurface({required this.handle, required this.child});

  @override
  Widget build(BuildContext context) {
    return HyperBlendSurface(
      material: HyperBlendSurface.dialog(context),
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(context.tokens.corner(32)),
      ),
      child: _SheetContent(handle: handle, child: child),
    );
  }
}

/// Bottom sheet on iOS native glass: like the system's partial-height sheets
/// on iOS 26, it floats off the screen edges with every corner rounded.
class _NativeSheetSurface extends StatelessWidget {
  final bool handle;
  final Widget child;

  const _NativeSheetSurface({required this.handle, required this.child});

  static const double _inset = 8;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(_inset),
    child: NativeGlass(
      borderRadius: BorderRadius.circular(context.tokens.corner(34)),
      child: _SheetContent(handle: handle, child: child),
    ),
  );
}

/// The drag handle (when wanted) and the sheet's own content.
class _SheetContent extends StatelessWidget {
  final bool handle;
  final Widget child;

  const _SheetContent({required this.handle, required this.child});

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: !handle
        ? child
        : Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.onSurfaceVariant.withAlpha(100),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 10),
              Flexible(child: child),
            ],
          ),
  );
}

/// A [Dialog] with its own content that doesn't go through [FlutifyDialog]:
/// with soft glass its background becomes the dialog's color-blended blur, and
/// with native glass a piece of Liquid Glass.
class AppDialog extends StatelessWidget {
  final BorderRadius borderRadius;
  final Widget child;
  final Color? backgroundColor;
  final AlignmentGeometry? alignment;
  final EdgeInsets? insetPadding;

  const AppDialog({
    super.key,
    required this.borderRadius,
    required this.child,
    this.backgroundColor,
    this.alignment,
    this.insetPadding,
  });

  @override
  Widget build(BuildContext context) {
    final hyper = context.tokens.hyperMaterial;
    final native = context.tokens.useNativeGlass;
    final clear = hyper || native;
    return Dialog(
      alignment: alignment,
      insetPadding: insetPadding,
      backgroundColor: clear ? Colors.transparent : backgroundColor,
      elevation: clear ? 0 : null,
      shape: RoundedRectangleBorder(borderRadius: borderRadius),
      // UIKit rounds the glass itself, and a clip would cut off its shadow.
      clipBehavior: native ? Clip.none : Clip.antiAlias,
      child: native
          ? NativeGlass(borderRadius: borderRadius, child: child)
          : !hyper
          ? child
          : HyperBlendSurface(
              material: HyperBlendSurface.dialog(context),
              borderRadius: borderRadius,
              bloom: HyperBlendSurface.dialogBloom(context),
              child: child,
            ),
    );
  }
}
