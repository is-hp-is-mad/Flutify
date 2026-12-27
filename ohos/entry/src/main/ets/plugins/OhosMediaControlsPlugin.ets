import { common, wantAgent } from '@kit.AbilityKit';
import { avSession } from '@kit.AVSessionKit';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Bridges HarmonyOS AVSession (Control Center, lock screen media card,
 * Bluetooth / headset media keys) and audio background continuous tasks to
 * Dart via MethodChannel `flutify/media_controls`.
 */
export class OhosMediaControlsPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/media_controls';

  private channel: MethodChannel | null = null;
  private context: common.UIAbilityContext | null = null;
  private session: avSession.AVSession | null = null;
  private pendingSession: Promise<avSession.AVSession> | null = null;
  private bgTaskRunning = false;

  register(messenger: BinaryMessenger, context: common.UIAbilityContext): void {
    this.context = context;
    this.channel = new MethodChannel(messenger, OhosMediaControlsPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
    // An ability can hold only one AVSession, and the just_audio port creates
    // an unnamed one for itself with its first player. Claim the slot before
    // Dart starts, or the media card would stay empty and its buttons dead.
    this.createSession().catch(() => {
      // Retried when the first track is set.
    });
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'setTrack':
        this.handleSetTrack(call.args as Map<string, Object> | null)
          .then(() => result.success(null))
          .catch((err: Error) => result.error('AVSESSION_ERROR', err.message, null));
        break;
      case 'setPlayback':
        this.handleSetPlayback(call.args as Map<string, Object> | null)
          .then(() => result.success(null))
          .catch((err: Error) => result.error('AVSESSION_ERROR', err.message, null));
        break;
      default:
        result.notImplemented();
        break;
    }
  }

  private async ensureSession(): Promise<avSession.AVSession | null> {
    const session = await this.createSession();
    if (session !== null) {
      await session.activate();
    }
    return session;
  }

  /** Creates the session once, without showing it in the system yet. */
  private async createSession(): Promise<avSession.AVSession | null> {
    if (this.session !== null) {
      return this.session;
    }
    if (this.context === null) {
      return null;
    }
    if (this.pendingSession === null) {
      this.pendingSession = avSession.createAVSession(this.context, 'Flutify', 'audio');
    }
    let created: avSession.AVSession;
    try {
      created = await this.pendingSession;
    } finally {
      this.pendingSession = null;
    }
    if (this.session !== null) {
      return this.session;
    }
    this.session = created;
    created.on('play', () => this.sendButton('play'));
    created.on('pause', () => this.sendButton('pause'));
    created.on('stop', () => this.sendButton('stop'));
    created.on('playNext', () => this.sendButton('next'));
    created.on('playPrevious', () => this.sendButton('previous'));
    created.on('seek', (time: number) => {
      this.channel?.invokeMethod('seek', Math.max(0, Math.round(time)));
    });
    return created;
  }

  private sendButton(name: string): void {
    this.channel?.invokeMethod('button', name);
  }

  private async handleSetTrack(args: Map<string, Object> | null): Promise<void> {
    if (args === null || args === undefined) {
      await this.stopBackgroundTask();
      // Hidden, not destroyed: see `register` for why the slot is kept.
      if (this.session !== null) {
        await this.session.deactivate();
      }
      return;
    }
    const session = await this.ensureSession();
    if (session === null) {
      return;
    }
    const id = this.readString(args, 'id') || 'flutify-track';
    const title = this.readString(args, 'title');
    const artist = this.readString(args, 'artist');
    const album = this.readString(args, 'album');
    const artUrl = this.readString(args, 'artUrl');
    const durationMs = this.readNumber(args, 'durationMs');

    const metadata: avSession.AVMetadata = {
      assetId: id,
      title: title,
      artist: artist,
      album: album,
      mediaImage: artUrl,
      duration: durationMs,
    };
    await session.setAVMetadata(metadata);
  }

  private async handleSetPlayback(args: Map<string, Object> | null): Promise<void> {
    if (args === null || args === undefined) {
      return;
    }
    const session = await this.ensureSession();
    if (session === null) {
      return;
    }
    const playing = this.readBool(args, 'playing');
    const buffering = this.readBool(args, 'buffering');
    const positionMs = this.readNumber(args, 'positionMs');

    let state = avSession.PlaybackState.PLAYBACK_STATE_PAUSE;
    if (buffering) {
      state = avSession.PlaybackState.PLAYBACK_STATE_BUFFERING;
    } else if (playing) {
      state = avSession.PlaybackState.PLAYBACK_STATE_PLAY;
    }

    const playbackState: avSession.AVPlaybackState = {
      state: state,
      speed: playing ? 1.0 : 0.0,
      position: {
        elapsedTime: positionMs,
        updateTime: Date.now(),
      },
    };
    await session.setAVPlaybackState(playbackState);

    if (playing) {
      await this.startBackgroundTask();
    } else {
      await this.stopBackgroundTask();
    }
  }

  private async startBackgroundTask(): Promise<void> {
    if (this.bgTaskRunning || this.context === null) {
      return;
    }
    try {
      const info: wantAgent.WantAgentInfo = {
        wants: [
          {
            bundleName: this.context.abilityInfo.bundleName,
            abilityName: this.context.abilityInfo.name,
          },
        ],
        actionType: wantAgent.OperationType.START_ABILITY,
        requestCode: 0,
        wantAgentFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG],
      };
      const agent = await wantAgent.getWantAgent(info);
      await backgroundTaskManager.startBackgroundRunning(
        this.context,
        backgroundTaskManager.BackgroundMode.AUDIO_PLAYBACK,
        agent,
      );
      this.bgTaskRunning = true;
    } catch {
      // Background task is best-effort and must not disrupt foreground playback.
    }
  }

  private async stopBackgroundTask(): Promise<void> {
    if (!this.bgTaskRunning || this.context === null) {
      return;
    }
    try {
      await backgroundTaskManager.stopBackgroundRunning(this.context);
    } catch {
      // Ignore cleanup failures.
    }
    this.bgTaskRunning = false;
  }

  private readString(args: Map<string, Object>, key: string): string {
    const val = args.get(key);
    return typeof val === 'string' ? val : '';
  }

  private readNumber(args: Map<string, Object>, key: string): number {
    const val = args.get(key);
    return typeof val === 'number' ? val : 0;
  }

  private readBool(args: Map<string, Object>, key: string): boolean {
    const val = args.get(key);
    return val === true;
  }

  dispose(): void {
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
    this.stopBackgroundTask();
    if (this.session !== null) {
      this.session.deactivate().catch(() => {});
      this.session.destroy().catch(() => {});
      this.session = null;
    }
  }
}
