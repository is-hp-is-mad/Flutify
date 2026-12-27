import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { media } from '@kit.MediaKit';
import {
  FlutterPlugin,
  FlutterPluginBinding,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
  SurfaceTextureEntry,
  TextureRegistry,
} from '@ohos/flutter_ohos';

/** One playing clip: a native player drawing into one Flutter texture. */
class MotionVideo {
  readonly id: number;
  readonly entry: SurfaceTextureEntry;
  playing: boolean;
  released = false;
  player: media.AVPlayer | null = null;
  file: fileIo.File | null = null;
  path = '';

  constructor(id: number, entry: SurfaceTextureEntry, playing: boolean) {
    this.id = id;
    this.entry = entry;
    this.playing = playing;
  }
}

/**
 * Animated artist headers and track covers (MethodChannel
 * `com.flutify/motion_video`), matching `MotionVideoPlugin.kt`: AVPlayer
 * decodes into a Flutter texture, muted and looping.
 *
 * The Dart side keeps the still picture on screen until `ready` arrives and
 * goes back to it on `error` or after a timeout, so a clip that cannot play
 * never leaves an empty area.
 */
export class MotionVideoPlugin implements FlutterPlugin, MethodCallHandler {
  private static readonly CHANNEL = 'com.flutify/motion_video';

  private readonly context: common.Context;
  private readonly videos = new Map<number, MotionVideo>();
  private channel: MethodChannel | null = null;
  private textures: TextureRegistry | null = null;

  constructor(context: common.Context) {
    this.context = context;
  }

  getUniqueClassName(): string {
    return 'FlutifyMotionVideoPlugin';
  }

  onAttachedToEngine(binding: FlutterPluginBinding): void {
    this.textures = binding.getTextureRegistry();
    this.channel = new MethodChannel(binding.getBinaryMessenger(), MotionVideoPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
    // Clips left behind by a previous process that exited abnormally.
    try {
      if (fileIo.accessSync(this.cacheDir())) {
        fileIo.rmdirSync(this.cacheDir());
      }
    } catch {
      // Stale cache files are harmless.
    }
  }

  onDetachedFromEngine(_binding: FlutterPluginBinding): void {
    this.videos.forEach((video: MotionVideo) => {
      this.release(video);
    });
    this.videos.clear();
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
    this.textures = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'create':
        this.create(call, result);
        break;
      case 'setPlaying': {
        const video = this.videos.get(call.argument('id') as number);
        if (video !== undefined) {
          video.playing = call.argument('playing') as boolean;
          this.syncPlaying(video);
        }
        result.success(null);
        break;
      }
      case 'dispose': {
        const id = call.argument('id') as number;
        const video = this.videos.get(id);
        if (video !== undefined) {
          this.videos.delete(id);
          this.release(video);
        }
        result.success(null);
        break;
      }
      default:
        result.notImplemented();
        break;
    }
  }

  private cacheDir(): string {
    return `${this.context.cacheDir}/motion_video`;
  }

  private create(call: MethodCall, result: MethodResult): void {
    const bytes = call.argument('bytes') as Uint8Array | null | undefined;
    const url = call.argument('url') as string | null | undefined;
    const hasBytes = bytes !== null && bytes !== undefined && bytes.length > 0;
    if (this.textures === null || (!hasBytes && !url)) {
      result.error('motion_video_args', 'create needs bytes or url', null);
      return;
    }
    const id = this.textures.getTextureId();
    const entry = this.textures.registerTexture(id);
    const video = new MotionVideo(id, entry, call.argument('playing') as boolean);
    this.videos.set(id, video);
    // Reply first: `size` and `ready` only make sense to Dart once it knows
    // the id.
    result.success(id);
    this.open(video, hasBytes ? bytes as Uint8Array : null, url ?? '').catch((err: Error) => {
      this.fail(video, err.message);
    });
  }

  private async open(video: MotionVideo, bytes: Uint8Array | null, url: string): Promise<void> {
    let source = url;
    if (bytes !== null) {
      if (!fileIo.accessSync(this.cacheDir())) {
        fileIo.mkdirSync(this.cacheDir());
      }
      video.path = `${this.cacheDir()}/${video.id}.mp4`;
      const mode = fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.READ_WRITE;
      const file = fileIo.openSync(video.path, mode);
      video.file = file;
      // The codec may hand over a view into a larger message buffer.
      const data = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
      await fileIo.write(file.fd, data);
      source = `fd://${file.fd}`;
    }
    const player = await media.createAVPlayer();
    if (video.released) {
      await player.release();
      return;
    }
    video.player = player;
    player.on('error', (err: Error) => {
      this.fail(video, err.message);
    });
    player.on('videoSizeChange', (width: number, height: number) => {
      if (width > 0 && height > 0 && !video.released) {
        this.textures?.setTextureBufferSize(video.id, width, height);
        const args = new Map<string, Object>();
        args.set('id', video.id);
        args.set('width', width);
        args.set('height', height);
        this.channel?.invokeMethod('size', args);
      }
    });
    player.on('startRenderFrame', () => {
      if (!video.released) {
        const args = new Map<string, Object>();
        args.set('id', video.id);
        this.channel?.invokeMethod('ready', args);
      }
    });
    player.on('stateChange', (state: string) => {
      this.onState(video, player, state).catch((err: Error) => {
        this.fail(video, err.message);
      });
    });
    player.url = source;
  }

  private async onState(video: MotionVideo, player: media.AVPlayer, state: string): Promise<void> {
    if (video.released) {
      return;
    }
    if (state === 'initialized') {
      player.surfaceId = video.entry.getSurfaceId().toString();
      // Muting through the strategy keeps the clip from taking audio focus, so
      // it never pauses the music, in this app or another one.
      await player.setPlaybackStrategy({ mutedMediaType: media.MediaType.MEDIA_TYPE_AUD });
      await player.prepare();
    } else if (state === 'prepared') {
      player.loop = true;
      this.syncPlaying(video);
    } else if (state === 'playing' || state === 'paused') {
      // `setPlaying` may have changed its mind while this one was under way.
      this.syncPlaying(video);
    }
  }

  private syncPlaying(video: MotionVideo): void {
    const player = video.player;
    if (player === null || video.released) {
      return;
    }
    const state = player.state;
    if (video.playing && (state === 'prepared' || state === 'paused' || state === 'completed')) {
      player.play().catch((err: Error) => this.fail(video, err.message));
    } else if (!video.playing && state === 'playing') {
      player.pause().catch((err: Error) => this.fail(video, err.message));
    }
  }

  private fail(video: MotionVideo, message: string): void {
    if (video.released) {
      return;
    }
    const args = new Map<string, Object>();
    args.set('id', video.id);
    args.set('message', message);
    this.channel?.invokeMethod('error', args);
  }

  private release(video: MotionVideo): void {
    if (video.released) {
      return;
    }
    video.released = true;
    const player = video.player;
    video.player = null;
    const cleanUp = (): void => {
      video.entry.release();
      try {
        if (video.file !== null) {
          fileIo.closeSync(video.file);
          fileIo.unlinkSync(video.path);
        }
      } catch {
        // The cache directory is emptied on the next start.
      }
    };
    // The player has to stop drawing before its texture goes away.
    if (player === null) {
      cleanUp();
    } else {
      player.release().then(cleanUp, cleanUp);
    }
  }
}
