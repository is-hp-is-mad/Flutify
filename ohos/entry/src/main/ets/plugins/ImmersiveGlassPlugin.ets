import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';
import { AnchorRect, ImmersiveMenuItem, ImmersiveModel } from '../immersive/ImmersiveModel';

/** What the API 26 file exports, without importing it. */
interface ImmersiveModule {
  immersiveSupported: () => boolean;
  immersiveLayer: WrappedBuilder<[]>;
  showImmersiveConfirm: (context: UIContext, options: ESObject, done: (confirmed: boolean | null) => void) => void;
  showImmersiveToast: (context: UIContext, message: string, duration: number, bottom: number) => Promise<number>;
}

/**
 * Connects the native theme (`沉浸光感`) to Dart over the MethodChannel
 * `com.flutify/immersive_glass`.
 *
 * On systems before API 26, and on devices without the material, every call
 * answers "not supported" and Dart keeps its own look.
 */
export class ImmersiveGlassPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'com.flutify/immersive_glass';
  /** First system version whose ArkUI has the material. */
  private static readonly MIN_API = 26;

  private static module: Promise<ImmersiveModule | null> | null = null;
  /** The page's context: dialogs and toasts belong to its window. */
  static uiContext: UIContext | null = null;

  private channel: MethodChannel | null = null;
  private context: common.UIAbilityContext | null = null;

  /**
   * Loads the API 26 part once. Null when the system or the device has no
   * such material, or when loading it fails for any other reason.
   */
  static load(): Promise<ImmersiveModule | null> {
    if (ImmersiveGlassPlugin.module === null) {
      ImmersiveGlassPlugin.module = ImmersiveGlassPlugin.loadOnce();
    }
    return ImmersiveGlassPlugin.module;
  }

  private static async loadOnce(): Promise<ImmersiveModule | null> {
    if (deviceInfo.sdkApiVersion < ImmersiveGlassPlugin.MIN_API) {
      return null;
    }
    try {
      const loaded: ESObject = await import('../immersive/ImmersiveLayer');
      const module = loaded as ImmersiveModule;
      return module.immersiveSupported() ? module : null;
    } catch (e) {
      console.warn('[immersive] not available: ' + JSON.stringify(e));
      return null;
    }
  }

  register(messenger: BinaryMessenger, context: common.UIAbilityContext): void {
    this.context = context;
    this.channel = new MethodChannel(messenger, ImmersiveGlassPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
    const model = ImmersiveModel.instance;
    model.onTab = (index: number): void => this.channel?.invokeMethod('tab', index);
    model.onBarShown = (shown: boolean): void => this.channel?.invokeMethod('barShown', shown);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    ImmersiveGlassPlugin.load().then((module) => {
      if (module === null) {
        result.success(call.method === 'isSupported' ? false : null);
        return;
      }
      this.handle(call, result, module);
    }).catch((e: Object) => {
      result.error('immersive', String(e), null);
    });
  }

  private handle(call: MethodCall, result: MethodResult, module: ImmersiveModule): void {
    const model = ImmersiveModel.instance;
    const page = ImmersiveGlassPlugin.uiContext;
    switch (call.method) {
      case 'isSupported':
        result.success(true);
        break;
      case 'showBar':
        model.barLabels = call.argument('labels') as string[];
        model.barIndex = call.argument('index') as number;
        model.barX = call.argument('x') as number;
        model.barY = call.argument('y') as number;
        model.barWidth = call.argument('width') as number;
        model.barHeight = call.argument('height') as number;
        model.accent = call.argument('accent') as string;
        model.foreground = call.argument('foreground') as string;
        model.barVisible = true;
        result.success(null);
        break;
      case 'hideBar':
        model.barVisible = false;
        result.success(null);
        break;
      case 'colorMode':
        // The material and the system menus follow the app's color mode, so
        // the theme chosen in Flutify has to reach the system.
        this.setColorMode(call.args as string);
        result.success(null);
        break;
      case 'showMenu':
        this.showMenu(call, result);
        break;
      case 'confirm':
        if (page === null) {
          result.success(null);
          break;
        }
        module.showImmersiveConfirm(page, {
          title: call.argument('title') as string,
          message: call.argument('message') as string,
          cancel: call.argument('cancel') as string,
          confirm: call.argument('confirm') as string,
          destructive: call.argument('destructive') as boolean
        } as ESObject, (confirmed: boolean | null) => result.success(confirmed));
        break;
      case 'toast':
        if (page === null) {
          result.success(false);
          break;
        }
        module.showImmersiveToast(page, call.argument('message') as string,
          call.argument('duration') as number, call.argument('bottom') as number)
          .then(() => result.success(true))
          .catch(() => result.success(false));
        break;
      default:
        result.notImplemented();
    }
  }

  private showMenu(call: MethodCall, result: MethodResult): void {
    const lines = call.argument('items') as Map<string, Object>[];
    const items = lines.map((line: Map<string, Object>): ImmersiveMenuItem => {
      const item = new ImmersiveMenuItem();
      item.id = line.get('id') as number;
      item.label = line.get('label') as string;
      item.subtitle = line.get('subtitle') as string;
      item.icon = line.get('icon') as string;
      item.checked = line.get('checked') as boolean;
      item.destructive = line.get('destructive') as boolean;
      item.enabled = line.get('enabled') as boolean;
      item.submenu = line.get('submenu') as boolean;
      item.heading = line.get('heading') as boolean;
      return item;
    });
    const anchor: AnchorRect = {
      x: call.argument('x') as number,
      y: call.argument('y') as number,
      width: call.argument('width') as number,
      height: call.argument('height') as number
    };
    ImmersiveModel.instance.openMenu(items, anchor, (id: number | null) => result.success(id));
  }

  private setColorMode(mode: string): void {
    const value = mode === 'dark' ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK :
      mode === 'light' ? ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT :
      ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET;
    try {
      this.context?.getApplicationContext().setColorMode(value);
    } catch (e) {
      console.warn('[immersive] color mode not set: ' + JSON.stringify(e));
    }
  }

  dispose(): void {
    const model = ImmersiveModel.instance;
    model.barVisible = false;
    model.finishMenu(-1);
    model.onTab = null;
    model.onBarShown = null;
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
    this.context = null;
  }
}
