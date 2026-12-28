import { AbilityConstant, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { FlutterAbility, FlutterEngine } from '@ohos/flutter_ohos';
import { AppRestartPlugin } from '../plugins/AppRestartPlugin';
import { AudioOutputPlugin } from '../plugins/AudioOutputPlugin';
import { DeviceInfoPlugin } from '../plugins/DeviceInfoPlugin';
import { GeneratedPluginRegistrant } from '../plugins/GeneratedPluginRegistrant';
import { ImmersiveGlassPlugin } from '../plugins/ImmersiveGlassPlugin';
import { MotionVideoPlugin } from '../plugins/MotionVideoPlugin';
import { OhosDisplayPlugin } from '../plugins/OhosDisplayPlugin';
import { OhosMediaControlsPlugin } from '../plugins/OhosMediaControlsPlugin';
import { ScreenAwakePlugin } from '../plugins/ScreenAwakePlugin';
import { ScreenReaderPlugin } from '../plugins/ScreenReaderPlugin';
import { SpotifyLinkPlugin } from '../plugins/SpotifyLinkPlugin';
import { SuperScreenPlugin } from '../plugins/SuperScreenPlugin';
import { SystemProxyPlugin } from '../plugins/SystemProxyPlugin';

/**
 * Main HarmonyOS entry ability for Flutify.
 *
 * Registers all non-DRM native platform channels (AVSession media controls,
 * screen awake, screen reader, deep links, system proxy, device info, app
 * restart, audio output routing, and external display detection). DRM audio
 * decryption is intentionally omitted on HarmonyOS.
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

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.spotifyLinkPlugin.consumeWant(want);
    super.onCreate(want, launchParam);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    super.onNewWant(want, launchParam);
    this.spotifyLinkPlugin.consumeWant(want);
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
  }

  onDestroy(): void {
    this.mediaControlsPlugin.dispose();
    this.displayPlugin.dispose();
    this.screenReaderPlugin.dispose();
    this.superScreenPlugin.dispose();
    this.immersiveGlassPlugin.dispose();
    super.onDestroy();
  }
}
