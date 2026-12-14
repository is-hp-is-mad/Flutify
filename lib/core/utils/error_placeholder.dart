import 'package:flutter/material.dart';

/// Global fallback: replaces Flutter's default red screen / gray box
/// ErrorWidget.
///
/// When a widget fails to build, only a subtle placeholder is shown in its
/// place and the rest of the page stays usable; the exception itself is still
/// printed to the console via FlutterError.onError, so debugging is not
/// affected.
///
/// Constraint: ErrorWidget can appear outside MaterialApp / Directionality /
/// Theme / Overlay, so this must not depend on any InheritedWidget (including
/// Tooltip); colors and direction are hard-coded.
void installErrorPlaceholder() {
  ErrorWidget.builder = (_) => const _ErrorPlaceholder();
}

class _ErrorPlaceholder extends StatelessWidget {
  const _ErrorPlaceholder();

  @override
  Widget build(BuildContext context) {
    // Limit the size under unbounded constraints (e.g. horizontal lists,
    // inside a Column) to avoid triggering another layout exception
    return LimitedBox(
      maxWidth: 160,
      maxHeight: 96,
      child: SizedBox.expand(
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: const Color(0x14FFFFFF),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0x1FFFFFFF)),
            ),
            child: const Center(
              child: Icon(
                Icons.hide_image_outlined,
                color: Color(0x66FFFFFF),
                size: 22,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
