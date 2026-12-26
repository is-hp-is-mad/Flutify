import { window } from '@kit.ArkUI';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Keeps the screen awake while viewing lyrics on HarmonyOS via
 * `window.setWindowKeepScreenOn`, matching `ScreenAwakePlugin.kt`.
 */
export class ScreenAwakePlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/screen_awake';

  private mainWindow: window.Window | null = null;
  private keepOn = false;

  attachWindow(win: window.Window): void {
    this.mainWindow = win;
    if (this.keepOn) {
      win.setWindowKeepScreenOn(true).catch(() => {});
    }
  }

  register(messenger: BinaryMessenger): void {
    const channel = new MethodChannel(messenger, ScreenAwakePlugin.CHANNEL);
    channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'setKeepScreenOn') {
      result.notImplemented();
      return;
    }
    this.keepOn = call.args === true;
    const win = this.mainWindow;
    if (win === null) {
      result.success(null);
      return;
    }
    win.setWindowKeepScreenOn(this.keepOn)
      .then(() => result.success(null))
      .catch((err: Error) => result.error('WINDOW_ERROR', err.message, null));
  }
}
