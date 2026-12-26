import { Want } from '@kit.AbilityKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Forwards `spotify:` and `https://open.spotify.com` deep links from
 * EntryAbility's `onCreate` / `onNewWant` to Dart via MethodChannel
 * `flutify/protocol`.
 */
export class SpotifyLinkPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/protocol';

  private channel: MethodChannel | null = null;
  private initialLink: string | null = null;

  register(messenger: BinaryMessenger): void {
    this.channel = new MethodChannel(messenger, SpotifyLinkPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
  }

  consumeWant(want: Want | undefined): void {
    const uri = want?.uri?.trim();
    if (!uri) {
      return;
    }
    if (
      !uri.startsWith('spotify:') &&
      !uri.startsWith('https://open.spotify.com') &&
      !uri.startsWith('http://open.spotify.com')
    ) {
      return;
    }
    if (this.channel !== null) {
      this.channel.invokeMethod('openLink', uri);
    } else {
      this.initialLink = uri;
    }
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'initialLink') {
      const link = this.initialLink;
      this.initialLink = null;
      result.success(link);
      return;
    }
    result.notImplemented();
  }
}
