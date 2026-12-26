import { connection } from '@kit.NetworkKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Exposes HarmonyOS system HTTP proxy settings via MethodChannel
 * `flutify/system_proxy` using `@kit.NetworkKit`'s `getDefaultHttpProxy`.
 */
export class SystemProxyPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/system_proxy';

  register(messenger: BinaryMessenger): void {
    const channel = new MethodChannel(messenger, SystemProxyPlugin.CHANNEL);
    channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method !== 'getSystemProxy') {
      result.notImplemented();
      return;
    }
    connection.getDefaultHttpProxy()
      .then((proxy) => {
        if (!proxy || !proxy.host || proxy.port <= 0) {
          result.success(null);
          return;
        }
        const map = new Map<string, Object>();
        map.set('host', proxy.host);
        map.set('port', proxy.port);
        map.set('exclusionList', proxy.exclusionList ?? []);
        result.success(map);
      })
      .catch(() => {
        result.success(null);
      });
  }
}
