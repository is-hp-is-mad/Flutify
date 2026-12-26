import { deviceInfo } from '@kit.BasicServicesKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Provides the local HarmonyOS device display name for Spotify Connect via
 * MethodChannel `flutify/device_info`.
 */
export class DeviceInfoPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/device_info';

  register(messenger: BinaryMessenger): void {
    const channel = new MethodChannel(messenger, DeviceInfoPlugin.CHANNEL);
    channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'getDeviceName') {
      result.notImplemented();
      return;
    }
    const marketName = (deviceInfo.marketName ?? '').trim();
    if (marketName.length > 0) {
      result.success(marketName);
      return;
    }
    const brand = (deviceInfo.brand ?? '').trim();
    const model = (deviceInfo.productModel ?? '').trim();
    if (model.toLowerCase().startsWith(brand.toLowerCase()) || brand.length === 0) {
      result.success(model);
    } else {
      result.success(`${brand} ${model}`);
    }
  }
}
