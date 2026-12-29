import { AbilityConstant, common, Want, wantConstant } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';
import { OhosMediaControlsPlugin } from './OhosMediaControlsPlugin';

/** API version that brought each feature; older systems must not reach it. */
const API_STAND_MODE = 18;
const API_HOLDING_HAND = 20;
const API_DESKTOP_LYRICS = 23;

/** Keys of what one device hands to another. */
const HANDOVER_SESSION = 'flutifySession';
const HANDOVER_POSITION = 'flutifyPositionMs';
const HANDOVER_PLAYING = 'flutifyPlaying';

/**
 * Features only HarmonyOS has, via MethodChannel `flutify/ohos_features`:
 * the hand holding the phone, standing the phone up, lyrics in the system's
 * playback controls and floating on the desktop, and continuing the current
 * track on another device.
 *
 * The app runs from API 17 on, and most of this came later. `supported`
 * therefore reports only what this system and device really do, by trying it,
 * and nothing newer than the running system is touched otherwise. The
 * awareness modules are loaded on demand: importing one at the top of the
 * file would load it on systems that don't have it.
 */
export class OhosFeaturesPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/ohos_features';

  private channel: MethodChannel | null = null;
  private context: common.UIAbilityContext | null = null;
  private readonly mediaControls: OhosMediaControlsPlugin;

  // Wanted by Dart, and registered with the system. The system is only asked
  // while the app is in the foreground.
  private foreground = true;
  private handWanted = false;
  private handWatched = false;
  private handQueue: Promise<boolean> = Promise.resolve(false);
  private standWanted = false;
  private standWatched = false;
  private standQueue: Promise<boolean> = Promise.resolve(false);

  private session = '';
  private handover: Map<string, Object> | null = null;

  private readonly onHand = (status: number): void => {
    this.channel?.invokeMethod('holdingHand', status);
  };

  private readonly onStand = (status: number): void => {
    this.channel?.invokeMethod('stand', status === 1);
  };

  constructor(mediaControls: OhosMediaControlsPlugin) {
    this.mediaControls = mediaControls;
  }

  register(messenger: BinaryMessenger, context: common.UIAbilityContext): void {
    this.context = context;
    this.channel = new MethodChannel(messenger, OhosFeaturesPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
    // Nothing to continue until Dart says so.
    this.setContinuable(false);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'supported':
        this.supported()
          .then((names) => result.success(names))
          .catch(() => result.success([]));
        break;
      case 'watchHoldingHand':
        this.handWanted = call.args === true;
        this.syncHand().then((watching) => result.success(watching));
        break;
      case 'watchStand':
        this.standWanted = call.args === true;
        this.syncStand().then((watching) => result.success(watching));
        break;
      case 'setLyrics': {
        const args = call.args as Map<string, Object>;
        this.mediaControls.setLyrics(args.get('id') as string, args.get('lrc') as string)
          .then(() => result.success(null))
          .catch(() => result.success(null));
        break;
      }
      case 'setDesktopLyrics':
        this.mediaControls.setDesktopLyrics(call.args === true)
          .then(() => result.success(null))
          .catch(() => result.success(null));
        break;
      case 'setHandover':
        this.session = typeof call.args === 'string' ? call.args : '';
        this.setContinuable(this.session !== '');
        result.success(null);
        break;
      case 'takeHandover': {
        const handover = this.handover;
        this.handover = null;
        result.success(handover);
        break;
      }
      default:
        result.notImplemented();
        break;
    }
  }

  // --- What this device can do ---

  private async supported(): Promise<Array<string>> {
    const names: Array<string> = ['controlCenterLyrics', 'continuation'];
    // Subscribing is the only way to ask: a device without the sensors has
    // the API as well, and answers with an error.
    if (await this.setHandWatch(true)) {
      names.push('holdingHand');
      await this.setHandWatch(false);
    }
    if (await this.setStandWatch(true)) {
      names.push('standMode');
      await this.setStandWatch(false);
    }
    if (await this.desktopLyricsSupported()) {
      names.push('desktopLyrics');
    }
    return names;
  }

  private async desktopLyricsSupported(): Promise<boolean> {
    if (deviceInfo.sdkApiVersion < API_DESKTOP_LYRICS) {
      return false;
    }
    try {
      return await avSession.isDesktopLyricSupported();
    } catch {
      return false;
    }
  }

  // --- Holding hand and stand ---

  /** Called by EntryAbility: the sensors rest while the app is hidden. */
  setForeground(foreground: boolean): void {
    this.foreground = foreground;
    this.syncHand();
    this.syncStand();
  }

  // One change at a time: each step waits for a module to load, and going to
  // the background and back must not overtake itself.
  private syncHand(): Promise<boolean> {
    this.handQueue = this.handQueue.then(async (): Promise<boolean> => {
      const watch = this.handWanted && this.foreground;
      if (watch !== this.handWatched) {
        this.handWatched = await this.setHandWatch(watch) && watch;
      }
      return this.handWatched;
    });
    return this.handQueue;
  }

  private syncStand(): Promise<boolean> {
    this.standQueue = this.standQueue.then(async (): Promise<boolean> => {
      const watch = this.standWanted && this.foreground;
      if (watch !== this.standWatched) {
        this.standWatched = await this.setStandWatch(watch) && watch;
      }
      return this.standWatched;
    });
    return this.standQueue;
  }

  /** Returns whether the system accepted. */
  private async setHandWatch(watch: boolean): Promise<boolean> {
    if (deviceInfo.sdkApiVersion < API_HOLDING_HAND) {
      return false;
    }
    try {
      const module = await import('@ohos.multimodalAwareness.motion');
      if (watch) {
        module.default.on('holdingHandChanged', this.onHand);
      } else {
        module.default.off('holdingHandChanged', this.onHand);
      }
      return true;
    } catch {
      return false;
    }
  }

  private async setStandWatch(watch: boolean): Promise<boolean> {
    if (deviceInfo.sdkApiVersion < API_STAND_MODE) {
      return false;
    }
    try {
      const module = await import('@ohos.multimodalAwareness.deviceStatus');
      if (watch) {
        module.default.on('steadyStandingDetect', this.onStand);
      } else {
        module.default.off('steadyStandingDetect', this.onStand);
      }
      return true;
    } catch {
      return false;
    }
  }

  // --- Continuing on another device ---

  private setContinuable(continuable: boolean): void {
    this.context?.setMissionContinueState(
      continuable ? AbilityConstant.ContinueState.ACTIVE : AbilityConstant.ContinueState.INACTIVE,
    ).catch(() => {
      // Without it the system may offer to continue; onContinue then refuses.
    });
  }

  /**
   * The user moves the app to another device. Answers at once, because API 17
   * has no asynchronous form: Dart keeps `session` up to date, and the
   * position comes from the playback controls.
   */
  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    if (this.session === '') {
      return AbilityConstant.OnContinueResult.REJECT;
    }
    wantParam[HANDOVER_SESSION] = this.session;
    wantParam[HANDOVER_POSITION] = this.mediaControls.positionMs();
    wantParam[HANDOVER_PLAYING] = this.mediaControls.isPlaying();
    // Flutter builds its own page on the other device, and this one stays
    // open with the track paused.
    wantParam[wantConstant.Params.SUPPORT_CONTINUE_PAGE_STACK_KEY] = false;
    wantParam[wantConstant.Params.SUPPORT_CONTINUE_SOURCE_EXIT_KEY] = false;
    this.channel?.invokeMethod('handedOver', null);
    return AbilityConstant.OnContinueResult.AGREE;
  }

  /** Keeps what another device handed over; true when there was something. */
  consumeWant(want: Want, launchParam: AbilityConstant.LaunchParam): boolean {
    if (launchParam.launchReason !== AbilityConstant.LaunchReason.CONTINUATION) {
      return false;
    }
    const session = want.parameters?.[HANDOVER_SESSION];
    if (typeof session === 'string' && session !== '') {
      const handover = new Map<string, Object>();
      handover.set('session', session);
      handover.set('positionMs', want.parameters?.[HANDOVER_POSITION] ?? 0);
      handover.set('playing', want.parameters?.[HANDOVER_PLAYING] === true);
      this.handover = handover;
      this.channel?.invokeMethod('handover', null);
    }
    return true;
  }

  dispose(): void {
    this.handWanted = false;
    this.standWanted = false;
    this.syncHand();
    this.syncStand();
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }
}
