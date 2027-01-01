import { AbilityConstant, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { FlutterAbility, FlutterEngine } from '@ohos/flutter_ohos';
import { AppRestartPlugin } from '../plugins/AppRestartPlugin';
import { AudioOutputPlugin } from '../plugins/AudioOutputPlugin';
import { DeviceInfoPlugin } from '../plugins/DeviceInfoPlugin';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import { HomeCardsPlugin } from '../plugins/HomeCardsPlugin';
import { ImmersiveGlassPlugin } from '../plugins/ImmersiveGlassPlugin';
import { MotionVideoPlugin } from '../plugins/MotionVideoPlugin';
import { OhosDisplayPlugin } from '../plugins/OhosDisplayPlugin';
import { OhosFeaturesPlugin } from '../plugins/OhosFeaturesPlugin';
import { OhosMediaControlsPlugin } from '../plugins/OhosMediaControlsPlugin';
import { ScreenAwakePlugin } from '../plugins/ScreenAwakePlugin';
import { ScreenReaderPlugin } from '../plugins/ScreenReaderPlugin';
import { SpotifyLinkPlugin } from '../plugins/SpotifyLinkPlugin';
import { SuperScreenPlugin } from '../plugins/SuperScreenPlugin';
import { SystemProxyPlugin } from '../plugins/SystemProxyPlugin';
import { UpdateInstallerPlugin } from '../plugins/UpdateInstallerPlugin';

/**
 * Main HarmonyOS entry ability for Flutify.
 *
 * Registers all non-DRM native platform channels (AVSession media controls,
 * screen awake, screen reader, deep links, system proxy, device info, app
 * restart, audio output routing, external display detection, and home screen
 * cards). DRM audio decryption is intentionally omitted on HarmonyOS.
 */
export default class EntryAbility extends FlutterAbility {
  private readonly mediaControlsPlugin = new OhosMediaControlsPlugin();
  private readonly displayPlugin = new OhosDisplayPlugin();
  private readonly screenAwakePlugin = new ScreenAwakePlugin();
  private readonly screenReaderPlugin = new ScreenReaderPlugin();
  private readonly spotifyLinkPlugin = new SpotifyLinkPlugin();
  private readonly systemProxyPlugin = new SystemProxyPlugin();
  private readonly deviceInfoPlugin = new DeviceInfoPlugin();
  private readonly appRestartPlugin = new AppRestartPlugin();
  private readonly audioOutputPlugin = new AudioOutputPlugin();
  private readonly superScreenPlugin = new SuperScreenPlugin();
  private readonly immersiveGlassPlugin = new ImmersiveGlassPlugin();
  private readonly homeCardsPlugin = new HomeCardsPlugin();
  private readonly updateInstallerPlugin = new UpdateInstallerPlugin();
  private readonly featuresPlugin = new OhosFeaturesPlugin(this.mediaControlsPlugin);

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.homeCardsPlugin.listen(this.callee, this.context);
    this.spotifyLinkPlugin.consumeWant(want);
    const continued = this.featuresPlugin.consumeWant(want, launchParam);
    if (launchParam.launchReason === AbilityConstant.LaunchReason.CALL) {
      // Started by a button on a home screen card, in the background: the
      // sensors rest until the app is opened.
      this.featuresPlugin.setForeground(false);
    }
    super.onCreate(want, launchParam);
    if (continued) {
      // Required before this returns; onWindowStageRestore follows
      this.context.restoreWindowStage(new LocalStorage());
    }
  }

  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    return this.featuresPlugin.onContinue(wantParam);
  }

  // The system calls this instead of onWindowStageCreate when the app was
  // started by moving it from another device. The Flutter page is the same.
  onWindowStageRestore(windowStage: window.WindowStage): void {
    this.onWindowStageCreate(windowStage);
  }

  onForeground(): void {
    super.onForeground();
    this.featuresPlugin.setForeground(true);
  }

  onBackground(): void {
    super.onBackground();
    this.featuresPlugin.setForeground(false);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    super.onNewWant(want, launchParam);
    this.spotifyLinkPlugin.consumeWant(want);
    if (this.featuresPlugin.consumeWant(want, launchParam)) {
      this.context.restoreWindowStage(new LocalStorage());
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    super.onWindowStageCreate(windowStage);
    windowStage.getMainWindow().then((mainWindow) => {
      this.screenAwakePlugin.attachWindow(mainWindow);
    }).catch(() => {
      // Window may be unavailable in headless or background launches.
    });
  }

  configureFlutterEngine(flutterEngine: FlutterEngine): void {
    super.configureFlutterEngine(flutterEngine);
    GeneratedPluginRegistrant.registerWith(flutterEngine);
    flutterEngine.getPlugins()?.add(new MotionVideoPlugin(this.context));

    const messenger = flutterEngine.dartExecutor.getBinaryMessenger();
    this.mediaControlsPlugin.register(messenger, this.context);
    this.displayPlugin.register(messenger);
    this.screenAwakePlugin.register(messenger);
    this.screenReaderPlugin.register(messenger);
    this.spotifyLinkPlugin.register(messenger);
    this.systemProxyPlugin.register(messenger);
    this.deviceInfoPlugin.register(messenger);
    this.appRestartPlugin.register(messenger, this.context);
    this.audioOutputPlugin.register(messenger, this.context);
    this.superScreenPlugin.register(messenger);
    this.immersiveGlassPlugin.register(messenger, this.context);
    this.featuresPlugin.register(messenger, this.context);
    this.homeCardsPlugin.register(messenger);
    this.updateInstallerPlugin.register(messenger, this.context);
  }

  onDestroy(): void {
    this.mediaControlsPlugin.dispose();
    this.displayPlugin.dispose();
    this.screenReaderPlugin.dispose();
    this.superScreenPlugin.dispose();
    this.immersiveGlassPlugin.dispose();
    this.featuresPlugin.dispose();
    this.homeCardsPlugin.dispose(this.callee);
    this.updateInstallerPlugin.dispose();
    super.onDestroy();
  }
}
