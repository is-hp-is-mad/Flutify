import 'package:flutter/material.dart';
import 'package:material_3_expressive/material_3_expressive.dart'
    show M3ELoadingIndicator, M3EProgressIndicator;

import '../../theme/flutify_tokens.dart';

/// Inline loading spinner: MD3E circular progress (no track when indeterminate,
/// matching the native look).
///
/// The size is given explicitly (not LayoutBuilder: it doesn't support
/// intrinsic size queries and throws when placed in slots like a button's
/// icon).
class FlutifySpinner extends StatelessWidget {
  final double size;
  final double strokeWidth;
  final Color? color;
  final double? value;
  final String? semanticsLabel;

  const FlutifySpinner({
    super.key,
    this.size = 20,
    this.strokeWidth = 2,
    this.color,
    this.value,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    if (context.tokens.hyperMaterial) {
      return Semantics(
        label: semanticsLabel,
        value: value == null ? null : '${(value! * 100).round()}%',
        child: Center(
          child: SizedBox.square(
            dimension: size,
            child: CircularProgressIndicator(
              value: value,
              strokeWidth: strokeWidth,
              color: color ?? Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
      );
    }
    return Semantics(
      label: semanticsLabel,
      value: value == null ? null : '${(value! * 100).round()}%',
      child: Center(
        child: M3EProgressIndicator.circular(
          value: value,
          size: size,
          strokeWidth: strokeWidth,
          trackStrokeWidth: strokeWidth,
          color: color ?? Theme.of(context).colorScheme.primary,
          trackColor: value == null ? Colors.transparent : null,
        ),
      ),
    );
  }
}

/// Waiting state for a whole page / large area: the MD3E Expressive morphing
/// loading indicator.
class FlutifyLoadingIndicator extends StatelessWidget {
  final String? semanticsLabel;

  const FlutifyLoadingIndicator({super.key, this.semanticsLabel});

  @override
  Widget build(BuildContext context) {
    if (context.tokens.hyperMaterial) {
      return FlutifySpinner(
        size: 32,
        strokeWidth: 3,
        semanticsLabel: semanticsLabel,
      );
    }
    return Semantics(
      label: semanticsLabel,
      child: M3ELoadingIndicator(color: Theme.of(context).colorScheme.primary),
    );
  }
}

/// Linear progress bar: MD3E style (determinate progress has a gap and an end
/// dot); indeterminate when [value] is null.
class FlutifyLinearProgress extends StatelessWidget {
  final double? value;
  final double? thickness;
  final Color? color;
  final Color? trackColor;

  const FlutifyLinearProgress({
    super.key,
    this.value,
    this.thickness,
    this.color,
    this.trackColor,
  });

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (context.tokens.hyperMaterial) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(2),
        child: LinearProgressIndicator(
          value: value?.clamp(0.0, 1.0),
          minHeight: thickness ?? 3,
          color: color ?? colorScheme.primary,
          backgroundColor: trackColor ?? colorScheme.surfaceContainerHighest,
        ),
      );
    }
    return Semantics(
      value: value == null
          ? null
          : '${(value!.clamp(0.0, 1.0) * 100).round()}%',
      child: M3EProgressIndicator.linear(
        value: value?.clamp(0.0, 1.0),
        strokeWidth: thickness,
        trackStrokeWidth: thickness,
        color: color ?? colorScheme.primary,
        trackColor: trackColor ?? colorScheme.surfaceContainerHighest,
      ),
    );
  }
}
