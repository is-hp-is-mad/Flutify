import { common, Want } from '@kit.AbilityKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Restarts the HarmonyOS application process when requested from the startup
 * failure recovery screen via MethodChannel `flutify/app_restart`.
 */
export class AppRestartPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/app_restart';

  private context: common.UIAbilityContext | null = null;

  register(messenger: BinaryMessenger, context: common.UIAbilityContext): void {
    this.context = context;
    const channel = new MethodChannel(messenger, AppRestartPlugin.CHANNEL);
    channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'restart') {
      result.notImplemented();
      return;
    }
    const ctx = this.context;
    if (ctx === null) {
      result.error('NO_CONTEXT', 'Ability context is unavailable', null);
      return;
    }
    const want: Want = {
      bundleName: ctx.abilityInfo.bundleName,
      abilityName: ctx.abilityInfo.name,
    };
    try {
      ctx.getApplicationContext().restartApp(want);
      result.success(null);
    } catch (err) {
      result.error('RESTART_FAILED', `${err}`, null);
    }
  }
}
