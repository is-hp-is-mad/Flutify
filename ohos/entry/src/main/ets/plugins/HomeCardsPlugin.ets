import { Callee, common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { formInfo, formProvider } from '@kit.FormKit';
import { rpc } from '@kit.IPCKit';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';
import { removeOldCovers, setCover } from '../cards/CardArtwork';
import {
  CARD_METHOD,
  CardState,
  CardTrack,
  emptyState,
  hasTrack,
  setTrack,
  showsPause,
  togglePlaying,
} from '../cards/CardModel';
import { CardStore } from '../cards/CardStore';

/** First version where an app can open the page that adds its cards. */
const API_FORM_MANAGER = 18;

/** The size each card starts with, as in `form_config.json`. */
const DEFAULT_SIZES: Record<string, formInfo.FormDimension> = {
  'nowPlaying': formInfo.FormDimension.Dimension_1_2,
  'albumCard': formInfo.FormDimension.Dimension_2_4,
  'cover': formInfo.FormDimension.Dimension_2_2,
  'upNext': formInfo.FormDimension.Dimension_4_4,
};

/** The system takes a call from a card as failed without an answer. */
class EmptyAnswer implements rpc.Parcelable {
  marshalling(_: rpc.MessageSequence): boolean {
    return true;
  }

  unmarshalling(_: rpc.MessageSequence): boolean {
    return true;
  }
}

/** What was pressed on a card. */
interface CardPress {
  command: string;
  index: number;
  id: string;
}

/**
 * Home screen cards, over the same MethodChannel `flutify/widget_bridge` as
 * the widgets on Android and iOS: Dart sends the track, the playback state and
 * the up next list; the buttons and rows of the cards go back to Dart.
 *
 * A button reaches the app through the system's `call` event, which starts it
 * in the background when it isn't running. Dart then isn't listening yet, so
 * the press waits until it says `ready`.
 */
export class HomeCardsPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/widget_bridge';

  private channel: MethodChannel | null = null;
  private store: CardStore | null = null;
  private state: CardState = emptyState();
  private shown = '';
  private shownCover = '';
  /** One change at a time: preparing a cover takes a moment. */
  private work: Promise<void> = Promise.resolve();
  private dartReady = false;
  private pending: CardPress | null = null;

  /** Called in `onCreate`: a press that started the app comes right after. */
  listen(callee: Callee, context: common.UIAbilityContext): void {
    this.store = new CardStore(context);
    this.state = this.store.load();
    try {
      callee.on(CARD_METHOD, (data: rpc.MessageSequence): rpc.Parcelable => {
        this.onPress(JSON.parse(data.readString()) as CardPress);
        return new EmptyAnswer();
      });
    } catch {
      // The cards still show what plays and open the app.
    }
  }

  register(messenger: BinaryMessenger): void {
    this.channel = new MethodChannel(messenger, HomeCardsPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    switch (call.method) {
      case 'update': {
        const args = call.args as Map<string, Object>;
        this.change((state: CardState) => this.applyUpdate(state, args));
        break;
      }
      case 'queue': {
        const args = call.args as Map<string, Object>;
        this.change(async (state: CardState): Promise<void> => {
          state.contextName = this.text(args, 'context');
          state.queue = (args.get('items') as Array<Map<string, Object>>).map(
            (item: Map<string, Object>): CardTrack => {
              return { id: this.text(item, 'id'), title: this.text(item, 'title'), artist: this.text(item, 'artist') };
            });
        });
        break;
      }
      case 'clear':
        this.change(async (state: CardState): Promise<void> => {
          const locale = state.locale;
          this.state = emptyState();
          this.state.locale = locale;
        });
        break;
      case 'setLocale': {
        const locale = typeof call.args === 'string' ? call.args : '';
        this.change(async (state: CardState): Promise<void> => {
          state.locale = locale;
        });
        break;
      }
      case 'ready': {
        this.dartReady = true;
        const press = this.pending;
        this.pending = null;
        if (press !== null) {
          this.send(press);
        }
        break;
      }
      case 'requestPin':
        result.success(this.openFormManager(call.args as string));
        return;
      default:
        result.notImplemented();
        return;
    }
    result.success(null);
  }

  // --- From Dart to the cards ---

  private change(apply: (state: CardState) => Promise<void>): void {
    this.work = this.work.then(async (): Promise<void> => {
      await apply(this.state);
      await this.show();
    }).catch(() => {
      // The cards are an extra; the next change tries again.
    });
  }

  private async applyUpdate(state: CardState, args: Map<string, Object>): Promise<void> {
    const duration = args.get('durationMs');
    setTrack(state, this.text(args, 'id'), this.text(args, 'title'), this.text(args, 'artist'),
      typeof duration === 'number' ? duration : 0);
    state.isPlaying = args.get('isPlaying') === true;
    state.isBuffering = args.get('isBuffering') === true;
    state.updatedAt = Date.now();
    const path = this.text(args, 'coverPath');
    if (this.store !== null && path !== state.coverPath) {
      await setCover(state, path, this.store.folder);
    }
  }

  private async show(): Promise<void> {
    const store = this.store;
    if (store === null) {
      return;
    }
    store.save(this.state);
    removeOldCovers(store.folder, this.state.cover);
    // Dart also reports jumps within a track, which no card shows.
    const next = store.describe(this.state);
    if (next === this.shown) {
      return;
    }
    const newCover = this.state.cover !== this.shownCover;
    this.shown = next;
    this.shownCover = this.state.cover;
    await store.show(this.state, newCover);
  }

  private text(args: Map<string, Object>, key: string): string {
    const value = args.get(key);
    return typeof value === 'string' ? value : '';
  }

  // --- From the cards to Dart ---

  private onPress(press: CardPress): void {
    if (press.command === 'toggle') {
      const now = Date.now();
      const pausing = showsPause(this.state, now);
      this.change(async (state: CardState): Promise<void> => {
        if (hasTrack(state)) {
          togglePlaying(state, now);
        }
      });
      if (!this.dartReady && pausing) {
        // The app was closed while the card still said "playing". Passing it
        // on would start the music that was meant to stop.
        this.pending = null;
        return;
      }
    }
    if (this.dartReady) {
      this.send(press);
    } else {
      this.pending = press;
    }
  }

  private send(press: CardPress): void {
    if (press.command === 'playQueueItem') {
      const args = new Map<string, Object>();
      args.set('index', press.index);
      args.set('id', press.id);
      this.channel?.invokeMethod('playQueueItem', args);
      return;
    }
    this.channel?.invokeMethod('button', press.command);
  }

  // --- Adding a card ---

  /** Opens the system's page for the card `style`; false where there is none. */
  private openFormManager(style: string): boolean {
    const size = DEFAULT_SIZES[style];
    if (deviceInfo.sdkApiVersion < API_FORM_MANAGER || size === undefined || this.store === null) {
      return false;
    }
    try {
      const parameters: Record<string, Object> = {};
      parameters[formInfo.FormParam.DIMENSION_KEY] = size;
      parameters[formInfo.FormParam.NAME_KEY] = style;
      parameters[formInfo.FormParam.MODULE_NAME_KEY] = 'entry';
      formProvider.openFormManager({
        bundleName: this.store.bundleName,
        abilityName: 'CardAbility',
        parameters: parameters,
      });
      return true;
    } catch {
      return false;
    }
  }

  /** The app closes: nothing plays any more. */
  dispose(callee: Callee): void {
    try {
      callee.off(CARD_METHOD);
    } catch {
      // Was never on.
    }
    this.change(async (state: CardState): Promise<void> => {
      state.isPlaying = false;
      state.isBuffering = false;
    });
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }
}
