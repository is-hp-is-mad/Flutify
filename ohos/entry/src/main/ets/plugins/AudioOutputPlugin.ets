import { common } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Handles MethodChannel `flutify/audio_output` on HarmonyOS: opens the system
 * audio route picker (speaker, Bluetooth, cast devices) through
 * `AVCastPickerHelper`. Replies false when the system has no picker, and the
 * Dart side then says so.
 */
export class AudioOutputPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/audio_output';

  private context: common.UIAbilityContext | null = null;

  register(messenger: BinaryMessenger, context: common.UIAbilityContext): void {
    this.context = context;
    const channel = new MethodChannel(messenger, AudioOutputPlugin.CHANNEL);
    channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'showSystemOutputSwitcher') {
      this.showPicker().then((shown: boolean) => result.success(shown));
      return;
    }
    result.notImplemented();
  }

  private async showPicker(): Promise<boolean> {
    if (this.context === null) {
      return false;
    }
    try {
      const picker = new avSession.AVCastPickerHelper(this.context);
      await picker.select({ sessionType: 'audio' });
      return true;
    } catch {
      return false;
    }
  }
}
