import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Handles MethodChannel `flutify/audio_output` on HarmonyOS.
 *
 * HarmonyOS renders its system audio route picker (`AVCastPicker`) as an
 * inline ArkUI component rather than an imperative dialog, so an imperative
 * `showSystemOutputSwitcher` request returns false until an embedded
 * AVCastPicker PlatformView is wired.
 */
export class AudioOutputPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/audio_output';

  register(messenger: BinaryMessenger): void {
    const channel = new MethodChannel(messenger, AudioOutputPlugin.CHANNEL);
    channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'showSystemOutputSwitcher') {
      result.success(false);
      return;
    }
    result.notImplemented();
  }
}
