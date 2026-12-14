import 'package:flutter/widgets.dart';

/// Hooks that let an external driver (the self-test E2E runner) observe the
/// running app.
///
/// The UI layer only knows this interface, so production widgets never depend
/// on the self-test code that implements it.
abstract interface class AppAutomation {
  /// Called once, after the first frame of the root widget has been drawn.
  void onAppStarted();

  /// Wraps the routed app content (everything below the [MaterialApp]
  /// builder), for example to capture screenshots of it.
  Widget wrapContent(Widget child);
}
