import { display } from '@kit.ArkUI';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Enumerates the main display, foldable outer/cover display (when exposed as a
 * secondary display), and external displays on HarmonyOS for Super Lyrics via
 * `@kit.ArkUI`'s `display` module (MethodChannel `flutify/super_screen`).
 */
export class SuperScreenPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/super_screen';
  private static readonly REAR_KEY = 'rear';

  private channel: MethodChannel | null = null;
  private listening = false;

  private readonly onDisplayChanged = (_id: number): void => {
    this.channel?.invokeMethod('displaysChanged', null);
  };

  private readonly onFoldChanged = (_value: number): void => {
    this.channel?.invokeMethod('displaysChanged', null);
  };

  register(messenger: BinaryMessenger): void {
    this.channel = new MethodChannel(messenger, SuperScreenPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
    if (!this.listening) {
      try {
        display.on('add', this.onDisplayChanged);
        display.on('remove', this.onDisplayChanged);
        display.on('change', this.onDisplayChanged);
        if (display.isFoldable()) {
          display.on('foldStatusChange', this.onFoldChanged);
          display.on('foldDisplayModeChange', this.onFoldChanged);
        }
        this.listening = true;
      } catch {
        // Ignore if display change callbacks are unavailable.
      }
    }
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'displays':
        this.listDisplays()
          .then((list) => result.success(list))
          .catch(() => result.success([]));
        break;
      case 'open':
        // Independent secondary-display FlutterEngine mirror is not yet wired on OHOS.
        result.success(false);
        break;
      case 'close':
      case 'send':
        result.success(null);
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private async listDisplays(): Promise<Array<Map<string, Object>>> {
    const out: Array<Map<string, Object>> = [];
    const defaultDisplay = display.getDefaultDisplaySync();
    const foldable = this.isFoldableSafe();

    const main = new Map<string, Object>();
    main.set('id', 'main');
    main.set('name', defaultDisplay.name ?? '');
    main.set('width', defaultDisplay.width);
    main.set('height', defaultDisplay.height);
    main.set('current', true);
    main.set('rear', false);
    out.push(main);

    const all = await display.getAllDisplays();
    let hasRear = false;
    for (const d of all) {
      if (d.id === defaultDisplay.id) {
        continue;
      }
      const name = d.name && d.name.length > 0 ? d.name : `Display ${d.id}`;
      // On foldable HarmonyOS devices, a built-in secondary display (sub /
      // cover panel) is reported as `rear: true` so Super Lyrics treats it as
      // the phone's outer screen; HDMI/USB-C/Cast displays remain external.
      const isCoverPanel = foldable && !hasRear && this.looksLikeBuiltInCover(name);
      if (isCoverPanel) {
        hasRear = true;
      }
      const item = new Map<string, Object>();
      item.set('id', isCoverPanel ? SuperScreenPlugin.REAR_KEY : `external:${name}#${d.id}`);
      item.set('name', name);
      item.set('width', d.width);
      item.set('height', d.height);
      item.set('current', false);
      item.set('rear', isCoverPanel);
      out.push(item);
    }
    return out;
  }

  private isFoldableSafe(): boolean {
    try {
      return display.isFoldable();
    } catch {
      return false;
    }
  }

  private looksLikeBuiltInCover(name: string): boolean {
    const lower = name.toLowerCase();
    return (
      lower.includes('builtin') ||
      lower.includes('built-in') ||
      lower.includes('sub') ||
      lower.includes('cover') ||
      lower.includes('outer') ||
      lower.includes('screen')
    );
  }

  dispose(): void {
    if (this.listening) {
      try {
        display.off('add', this.onDisplayChanged);
        display.off('remove', this.onDisplayChanged);
        display.off('change', this.onDisplayChanged);
        display.off('foldStatusChange', this.onFoldChanged);
        display.off('foldDisplayModeChange', this.onFoldChanged);
      } catch {
        // Ignore cleanup failures.
      }
      this.listening = false;
    }
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }
}
