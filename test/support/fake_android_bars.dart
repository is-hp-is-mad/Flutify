import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// The status and navigation bar as Flutter's Android side (PlatformPlugin)
/// treats them: immersive mode hides them, a list of overlays shows or hides
/// them, and edge-to-edge changes the layout only and leaves them as they are.
class FakeAndroidBars {
  bool visible = true;
  bool edgeToEdge = false;

  /// Answers the system UI calls until the end of the test.
  static FakeAndroidBars install() {
    final bars = FakeAndroidBars();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, bars._handle);
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );
    return bars;
  }

  Future<Object?> _handle(MethodCall call) async {
    switch (call.method) {
      case 'SystemChrome.setEnabledSystemUIMode':
        edgeToEdge = call.arguments == 'SystemUiMode.edgeToEdge';
        if (!edgeToEdge) visible = false;
      case 'SystemChrome.setEnabledSystemUIOverlays':
        edgeToEdge = false;
        visible = (call.arguments as List).length == 2;
    }
    return null;
  }
}
