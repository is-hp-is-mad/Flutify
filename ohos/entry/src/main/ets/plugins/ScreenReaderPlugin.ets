import { accessibility } from '@kit.AccessibilityKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Reports HarmonyOS screen reader (accessibility) state to Dart via
 * MethodChannel `flutify/screen_reader`, matching `ScreenReaderPlugin.kt`.
 */
export class ScreenReaderPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/screen_reader';

  private channel: MethodChannel | null = null;
  private listenerRegistered = false;

  private readonly stateCallback = (enabled: boolean): void => {
    this.channel?.invokeMethod('touchExplorationChanged', enabled);
  };

  register(messenger: BinaryMessenger): void {
    this.channel = new MethodChannel(messenger, ScreenReaderPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
    if (!this.listenerRegistered) {
      try {
        accessibility.on('accessibilityStateChange', this.stateCallback);
        this.listenerRegistered = true;
      } catch {
        // Ignore on devices without accessibility listener support.
      }
    }
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'isTouchExplorationEnabled') {
      result.notImplemented();
      return;
    }
    try {
      result.success(accessibility.isOpenAccessibilitySync());
    } catch {
      result.success(false);
    }
  }

  dispose(): void {
    if (this.listenerRegistered) {
      try {
        accessibility.off('accessibilityStateChange', this.stateCallback);
      } catch {
        // Ignore cleanup failures.
      }
      this.listenerRegistered = false;
    }
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }
}
