import { common } from '@kit.AbilityKit';
import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { formBindingData, formInfo, formProvider } from '@kit.FormKit';
import { resourceManager } from '@kit.LocalizationKit';
import { BLURRED, CardLabels, CardState, emptyState, toCardData } from './CardModel';

/** First version that can list the cards on the home screen. */
const API_RUNNING_FORMS = 20;
/** The system no longer knows this card. */
const ERROR_NO_FORM = 16501001;

/** The app's languages as the system names them. */
const LOCALES: Record<string, string> = {
  'zh-CN': 'zh_Hans_CN',
  'zh-TW': 'zh_Hant_TW',
  'en': 'en_Latn_US',
  'ja': 'ja_Jpan_JP',
};

/**
 * Cards on the home screen and what they show, in files that the app and the
 * card extension share: they are separate processes, and either may run alone.
 *
 * The extension must not load the audio or background task modules, so this
 * file must not import them either.
 */
export class CardStore {
  readonly folder: string;
  readonly bundleName: string;
  private readonly idFolder: string;
  private readonly stateFile: string;
  private readonly context: common.Context;

  constructor(context: common.Context) {
    this.context = context;
    this.bundleName = context.applicationInfo.name;
    this.folder = context.getApplicationContext().filesDir + '/cards';
    this.idFolder = this.folder + '/ids';
    this.stateFile = this.folder + '/state.json';
    try {
      fileIo.mkdirSync(this.idFolder, true);
    } catch {
      // Already there.
    }
  }

  // --- State ---

  load(): CardState {
    const state = emptyState();
    try {
      const saved = JSON.parse(fileIo.readTextSync(this.stateFile)) as Record<string, Object>;
      const target = state as Object as Record<string, Object>;
      Object.keys(state).forEach((key: string) => {
        if (saved[key] !== undefined && typeof saved[key] === typeof target[key]) {
          target[key] = saved[key];
        }
      });
    } catch {
      // Nothing saved yet.
    }
    return state;
  }

  save(state: CardState): void {
    // Replaced in one step: the other process may be reading it.
    const draft = this.stateFile + '.new';
    try {
      const file = fileIo.openSync(draft,
        fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.WRITE_ONLY);
      fileIo.writeSync(file.fd, JSON.stringify(state));
      fileIo.closeSync(file);
      fileIo.renameSync(draft, this.stateFile);
    } catch {
      // Cards that are updated now still get it.
    }
  }

  // --- Which cards there are ---

  add(formId: string): void {
    try {
      fileIo.closeSync(fileIo.openSync(this.idFolder + '/' + formId, fileIo.OpenMode.CREATE));
    } catch {
      // From API 20 on the system lists it as well.
    }
  }

  remove(formId: string): void {
    try {
      fileIo.unlinkSync(this.idFolder + '/' + formId);
    } catch {
      // Not there.
    }
  }

  private async ids(): Promise<Array<string>> {
    if (deviceInfo.sdkApiVersion >= API_RUNNING_FORMS) {
      try {
        const forms = await formProvider.getPublishedRunningFormInfos();
        return forms.map((form: formInfo.RunningFormInfo): string => form.formId);
      } catch {
        // The files know too.
      }
    }
    try {
      return fileIo.listFileSync(this.idFolder);
    } catch {
      return [];
    }
  }

  // --- Showing it ---

  /** What the cards show, to find out whether anything changed. */
  describe(state: CardState): string {
    return JSON.stringify(this.cardData(state));
  }

  private cardData(state: CardState): Object {
    const resources = this.resources(state.locale);
    const text = (name: string): string => resources.getStringByNameSync(name);
    const labels: CardLabels = {
      playPause: text('card_play_pause'),
      previous: text('card_previous'),
      next: text('card_next'),
      openApp: text('card_open_app'),
      empty: text('card_empty'),
      upNext: text('card_up_next'),
      queueEmpty: text('card_queue_empty'),
    };
    const from = resources.getStringByNameSync('card_playing_from', state.contextName);
    return toCardData(state, labels, from, Date.now());
  }

  /** The app can be in another language than the system. */
  private resources(locale: string): resourceManager.ResourceManager {
    const system = this.context.resourceManager;
    const name = LOCALES[locale];
    if (name === undefined) {
      return system;
    }
    try {
      const configuration = system.getOverrideConfiguration();
      configuration.locale = name;
      return system.getOverrideResourceManager(configuration);
    } catch {
      return system;
    }
  }

  /**
   * Data for one card. The cover is a file that the system reads after this
   * returns, so the caller closes `files` once it is done.
   */
  binding(state: CardState, withCover: boolean, files: Array<fileIo.File>): formBindingData.FormBindingData {
    const data: Record<string, Object> = { 'card': this.cardData(state) };
    if (withCover && state.cover !== '') {
      try {
        const images: Record<string, number> = {};
        for (const name of [state.cover, state.cover + BLURRED]) {
          const file = fileIo.openSync(this.folder + '/' + name, fileIo.OpenMode.READ_ONLY);
          files.push(file);
          images[name] = file.fd;
        }
        data['formImages'] = images;
      } catch {
        // The card draws its placeholder.
      }
    }
    return formBindingData.createFormBindingData(data);
  }

  async show(state: CardState, withCover: boolean): Promise<void> {
    for (const formId of await this.ids()) {
      await this.showOn(formId, state, withCover);
    }
  }

  async showOn(formId: string, state: CardState, withCover: boolean): Promise<void> {
    const files: Array<fileIo.File> = [];
    try {
      await formProvider.updateForm(formId, this.binding(state, withCover, files));
    } catch (error) {
      if ((error as Record<string, Object>)['code'] === ERROR_NO_FORM) {
        this.remove(formId);
      }
    } finally {
      files.forEach((file: fileIo.File) => fileIo.closeSync(file));
    }
  }
}
