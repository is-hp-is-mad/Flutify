import 'dart:async';

import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart';

import '../../../services/immersive/immersive_glass.dart';
import '../../../theme/flutify_tokens.dart';
import '../hyper_surface.dart';
import '../native_glass.dart';

/// The tone of a toast: sets the expressive shape and accent color of the
/// icon container on the left.
enum ToastTone {
  /// General info (setting changed, link copied...).
  info(M3EShapeKind.cookie6Sided),

  /// Action completed (signed in, cleared, added...).
  success(M3EShapeKind.cookie9Sided),

  /// Needs attention but is not an error (not supported yet, device does not
  /// support volume...).
  warning(M3EShapeKind.pentagon),

  /// Failure (playback error, network problem...).
  error(M3EShapeKind.softBurst);

  final M3EShapeKind shape;
  const ToastTone(this.shape);
}

/// Where the action button goes.
enum ToastActionPlacement {
  /// At the end of the text row (the SnackBar default layout); when a long
  /// button wraps, the framework leaves 40% blank space to the right of the
  /// text.
  end,

  /// On its own row below the text, right-aligned: the text fills the full
  /// width, suited to toasts where both text and button are long (e.g. region
  /// blocks).
  bottomEnd,
}

/// App-wide bottom toast (Material 3 Expressive).
///
/// - Look: an inverse-colored floating capsule (see snackBarTheme in
///   `md3e_theme.dart`), with an expressive icon block on the left whose
///   shape depends on the tone (spring scale + spin on entry); text is at
///   most two lines by default (raise with [maxLines]); the action button is
///   a light tonal capsule (at the end of the text by default;
///   [ToastActionPlacement.bottomEnd] puts it below the text on the right,
///   with the text filling the row);
/// - Position and width are up to the current shell: above the player bar,
///   centered with a max width on desktop (DesktopShell); full width at the
///   bottom on phones;
/// - A new toast replaces the one showing by default instead of queueing;
///   toasts with an action stay longer and still dismiss automatically.
///
/// All toasts should go through here; do not call
/// `showSnackBar(SnackBar(...))` directly.
class AppToast {
  AppToast._();

  /// How long a plain toast stays; toasts with a button get a few more
  /// seconds to allow a tap.
  static const Duration duration = Duration(seconds: 4);
  static const Duration durationWithAction = Duration(seconds: 7);

  /// Shows on the nearest ScaffoldMessenger of [context].
  ///
  /// [maxLines] raises the text line limit (two by default). When
  /// [actionPlacement] is [ToastActionPlacement.bottomEnd], the button goes
  /// below the text on the right and the text fills the row, suited to
  /// toasts where both text and button are long (e.g. region blocks).
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? show(
    BuildContext context,
    String message, {
    IconData? icon,
    ToastTone tone = ToastTone.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    int? maxLines,
    ToastActionPlacement actionPlacement = ToastActionPlacement.end,
  }) {
    return showOn(
      ScaffoldMessenger.maybeOf(context),
      message,
      icon: icon,
      tone: tone,
      actionLabel: actionLabel,
      onAction: onAction,
      duration: duration,
      maxLines: maxLines,
      actionPlacement: actionPlacement,
    );
  }

  /// Shows on an already obtained [messenger] (the context may be invalid
  /// when an async operation finishes, so get the messenger before awaiting).
  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? showOn(
    ScaffoldMessengerState? messenger,
    String message, {
    IconData? icon,
    ToastTone tone = ToastTone.info,
    String? actionLabel,
    VoidCallback? onAction,
    Duration? duration,
    int? maxLines,
    ToastActionPlacement actionPlacement = ToastActionPlacement.end,
  }) {
    if (messenger == null) return null;
    final hasAction = actionLabel != null && onAction != null;
    // The bottom-right button is rendered by ToastContent itself: once
    // SnackBar.action is non-null, the framework leaves 40% blank width to
    // the right of wrapped text; this avoids that so the text fills the row.
    final actionBelow =
        hasAction && actionPlacement == ToastActionPlacement.bottomEnd;
    messenger.hideCurrentSnackBar();
    if (messenger.context.tokens.useImmersiveGlass && !hasAction) {
      unawaited(
        _native(messenger, message, duration ?? AppToast.duration).then((
          shown,
        ) {
          if (shown || !messenger.mounted) return;
          _snackBar(messenger, message, icon, tone, duration, maxLines);
        }),
      );
      return null;
    }
    return _snackBar(
      messenger,
      message,
      icon,
      tone,
      duration,
      maxLines,
      actionLabel: hasAction ? actionLabel : null,
      onAction: hasAction ? onAction : null,
      actionBelow: actionBelow,
    );
  }

  /// HarmonyOS's own toast. It has no button, so toasts with an action stay
  /// Flutter's.
  static Future<bool> _native(
    ScaffoldMessengerState messenger,
    String message,
    Duration duration,
  ) {
    final media = MediaQuery.of(messenger.context);
    return ImmersiveGlass.instance.toast(
      message,
      duration: duration,
      bottom: media.viewInsets.bottom > 0
          ? media.viewInsets.bottom + 24
          // Clear of the bottom bar and the mini player above it.
          : media.padding.bottom +
                (ImmersiveGlass.instance.barShown.value ? 160 : 40),
    );
  }

  static ScaffoldFeatureController<SnackBar, SnackBarClosedReason> _snackBar(
    ScaffoldMessengerState messenger,
    String message,
    IconData? icon,
    ToastTone tone,
    Duration? duration,
    int? maxLines, {
    String? actionLabel,
    VoidCallback? onAction,
    bool actionBelow = false,
  }) {
    final hasAction = actionLabel != null && onAction != null;
    if (_glass(messenger.context)) {
      return messenger.showSnackBar(
        SnackBar(
          content: _GlassToast(
            message: message,
            icon: icon ?? _defaultIcon(tone),
            tone: tone,
            // Soft glass keeps to two lines.
            maxLines: messenger.context.tokens.useNativeGlass ? maxLines : null,
            actionLabel: actionLabel,
            onAction: hasAction
                ? () {
                    messenger.hideCurrentSnackBar();
                    onAction();
                  }
                : null,
          ),
          backgroundColor: Colors.transparent,
          elevation: 0,
          // As wide as the glass bars below it.
          margin: _nativeMargin(messenger.context),
          padding: EdgeInsets.zero,
          persist: false,
          duration:
              duration ?? (hasAction ? durationWithAction : AppToast.duration),
        ),
      );
    }
    return messenger.showSnackBar(
      SnackBar(
        content: ToastContent(
          message: message,
          icon: icon ?? _defaultIcon(tone),
          tone: tone,
          maxLines: maxLines,
          actionLabel: actionBelow ? actionLabel : null,
          onAction: actionBelow ? onAction : null,
        ),
        action: hasAction && !actionBelow
            ? SnackBarAction(label: actionLabel, onPressed: onAction)
            : null,
        // Toasts with an action stay forever by default in newer Flutter;
        // explicitly make them dismiss automatically here
        persist: false,
        duration:
            duration ?? (hasAction ? durationWithAction : AppToast.duration),
        padding: const EdgeInsetsDirectional.fromSTEB(10, 10, 12, 10),
      ),
    );
  }

  /// One-line toast: the glass materials go through [show]; MD3E keeps the
  /// original plain-text SnackBar with its style unchanged.
  static void plain(BuildContext context, String message) {
    if (_glass(context) || context.tokens.useImmersiveGlass) {
      show(context, message);
    } else {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  /// Soft glass and iOS native glass share one layout, see [_GlassToast].
  static bool _glass(BuildContext context) =>
      context.tokens.hyperMaterial || context.tokens.useNativeGlass;

  static EdgeInsets? _nativeMargin(BuildContext context) =>
      context.tokens.useNativeGlass &&
          Theme.of(context).snackBarTheme.width == null
      ? const EdgeInsets.fromLTRB(16, 0, 16, 12)
      : null;

  static IconData _defaultIcon(ToastTone tone) => switch (tone) {
    ToastTone.info => Icons.info_rounded,
    ToastTone.success => Icons.check_rounded,
    ToastTone.warning => Icons.priority_high_rounded,
    ToastTone.error => Icons.error_rounded,
  };
}

/// Glass toast: a capsule with the floating-control material (soft glass, or
/// Liquid Glass with the native material), text in the surface color (no
/// longer inverse), and the button inside the capsule.
class _GlassToast extends StatelessWidget {
  final String message;
  final IconData icon;
  final ToastTone tone;
  final int? maxLines;
  final String? actionLabel;
  final VoidCallback? onAction;

  const _GlassToast({
    required this.message,
    required this.icon,
    required this.tone,
    this.maxLines,
    this.actionLabel,
    this.onAction,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = tone == ToastTone.error ? scheme.error : scheme.primary;
    final content = Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 12, 12, 12),
      child: Row(
        children: [
          Icon(icon, size: 20, color: accent),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              maxLines: maxLines ?? 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: scheme.onSurface,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (actionLabel != null) ...[
            const SizedBox(width: 8),
            TextButton(onPressed: onAction, child: Text(actionLabel!)),
          ],
        ],
      ),
    );
    if (context.tokens.useNativeGlass) {
      return NativeGlass(
        borderRadius: context.tokens.radius(28),
        child: content,
      );
    }
    return HyperBlendSurface(
      material: HyperBlendSurface.bar(context),
      borderRadius: context.tokens.radius(28),
      bloom: HyperBlendSurface.barBloom(context),
      child: content,
    );
  }
}

/// Toast content: an expressive-shape icon block + text. Public so tests can
/// find it by type.
class ToastContent extends StatelessWidget {
  final String message;
  final IconData icon;
  final ToastTone tone;

  /// Max text lines, two by default; can be raised for long text (together
  /// with a wrapping action button).
  final int? maxLines;

  /// Button below the text on the right ([ToastActionPlacement.bottomEnd]):
  /// the text fills the row and the button gets its own row.
  /// Like [SnackBarAction]: tapping runs the action and dismisses the toast.
  final String? actionLabel;
  final VoidCallback? onAction;

  const ToastContent({
    super.key,
    required this.message,
    required this.icon,
    required this.tone,
    this.maxLines,
    this.actionLabel,
    this.onAction,
  });

  /// Below this available width the icon is hidden and all space goes to the
  /// text (a fallback; normal layouts never trigger it).
  static const double _iconMinWidth = 160;
  static const double _badgeSize = 38;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    // The toast background is an inverse surface (dark in light themes), so
    // the accent must use the dark-scheme value to be bright enough
    final darkSurface =
        ThemeData.estimateBrightnessForColor(colorScheme.inverseSurface) ==
        Brightness.dark;
    final accent = tone == ToastTone.error
        ? (darkSurface ? const Color(0xFFFFB4AB) : colorScheme.error)
        : colorScheme.inversePrimary;

    final text = Text(
      message,
      maxLines: maxLines ?? 2,
      overflow: TextOverflow.ellipsis,
    );
    Widget content = LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < _iconMinWidth) return text;
        return Row(
          children: [
            _SpringIn(
              child: M3EShapeContainer(
                kind: tone.shape,
                width: _badgeSize,
                height: _badgeSize,
                color: accent.withAlpha(46),
                child: Icon(icon, size: 20, color: accent),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: text),
          ],
        );
      },
    );
    final label = actionLabel;
    final action = onAction;
    if (label != null && action != null) {
      content = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          content,
          const SizedBox(height: 4),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: SnackBarAction(label: label, onPressed: action),
          ),
        ],
      );
    }
    return content;
  }
}

/// Icon block entry: springs up from 0.5x with a slight spin, echoing MD3E
/// shape motion. Shown directly when reduced motion is on.
class _SpringIn extends StatelessWidget {
  final Widget child;

  const _SpringIn({required this.child});

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 650),
      curve: Curves.elasticOut,
      builder: (context, t, child) => Transform.rotate(
        angle: (1 - t) * -0.5,
        child: Transform.scale(scale: 0.5 + 0.5 * t, child: child),
      ),
      child: child,
    );
  }
}
