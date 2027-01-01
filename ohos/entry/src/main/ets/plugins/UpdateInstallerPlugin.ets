import { common } from '@kit.AbilityKit';
import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { fileIo, fileUri, picker } from '@kit.CoreFileKit';
import { preferences } from '@kit.ArkData';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/** ohos/native/installer, see its types/libflutify_installer/Index.d.ts. */
interface InstallerLibrary {
  inspect(p12: string, cer: string, p7b: string, password: string, keyPassword: string,
    bundleName: string): Promise<string>;
  sign(p12: string, cer: string, p7b: string, alias: string, password: string, keyPassword: string,
    input: string, output: string): Promise<string>;
  connect(keyPath: string, hap: string, port: number,
    listener: (event: string, value: number) => void): Promise<string>;
  cancel(): void;
}

interface Report {
  code: string;
  alias?: string;
  keyId?: string;
  validUntil?: number;
}

interface ConnectionAnswer {
  code: string;
  detail: string;
}

/** Kept as one secret, so that both always belong together. */
interface Secret {
  password: string;
  keyPassword: string;
}

/** What a build made by hand may have left in files/signing. */
interface EarlierMeta {
  password?: string;
  p12?: string;
  cer?: string;
  p7b?: string;
}

const STORE = 'update_signing';
const STAGING = 'update_signing.new';
const EARLIER = 'signing';
const KEY_STORE = 'app.p12';
const CERTIFICATE = 'app.cer';
const PROFILE = 'app.p7b';
const PARTS: Array<string> = [KEY_STORE, CERTIFICATE, PROFILE];
const SECRET_ALIAS = 'flutify_update_signing';
const DEFAULT_PORT = 36825;
const MAX_FILE_SIZE = 1024 * 1024;

/** Codes after which the files are whole and only the dates are wrong. */
const COMPLETE_CODES: Array<string> = ['ok', 'expired', 'notYetValid'];

/**
 * In-app updates on HarmonyOS, over the MethodChannel `flutify/update_installer`.
 *
 * The system only installs what is signed for this device, so the person brings
 * the signing files they made the app's first installation with. They stay on
 * this device: the files in the app's own storage, the password in the system's
 * key store. An update is signed with them and handed to the device's own
 * debugging service, which the person has to switch on and trust.
 *
 * Signing files can be picked, or put into a folder under Downloads that the
 * file manager shows. That folder holds a copy, because the system does not
 * let an app show its own storage.
 */
export class UpdateInstallerPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/update_installer';

  private channel: MethodChannel | null = null;
  private context: common.UIAbilityContext | null = null;
  private library: InstallerLibrary | null = null;
  private loaded: boolean = false;
  // One call at a time: each of them may move the stored files.
  private queue: Promise<void> = Promise.resolve();

  register(messenger: BinaryMessenger, context: common.UIAbilityContext): void {
    this.context = context;
    this.channel = new MethodChannel(messenger, UpdateInstallerPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
  }

  dispose(): void {
    this.library?.cancel();
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'cancel') {
      this.library?.cancel();
      result.success(null);
      return;
    }
    this.queue = this.queue.then(async () => {
      try {
        const answer = await this.handle(call);
        if (answer === undefined) {
          result.notImplemented();
        } else {
          result.success(answer);
        }
      } catch (err) {
        result.error('FAILED', `${err}`, null);
      }
    });
  }

  private async handle(call: MethodCall): Promise<Object | null | undefined> {
    switch (call.method) {
      case 'status':
        return await this.status();
      case 'pick':
        return await this.pick('');
      case 'store':
        return await this.storeStaged(call.argument('password') as string | null,
          call.argument('keyPassword') as string, call.argument('replaceKey') === true);
      case 'discard':
        this.removeFolder(this.path(STAGING));
        return null;
      case 'openFolder':
        return await this.openFolder();
      case 'setPort':
        await this.setSetting('port', call.args as number);
        return null;
      case 'remove':
        await this.remove();
        return null;
      case 'check':
        return await this.connect('');
      case 'install':
        return await this.install(call.args as string);
      default:
        return undefined;
    }
  }

  // --- The library ---

  private async installer(): Promise<InstallerLibrary | null> {
    if (!this.loaded) {
      this.loaded = true;
      try {
        // Missing in builds made without tool/ohos/build_installer.sh.
        const module: ESObject = await import('libflutify_installer.so');
        this.library = module.default as InstallerLibrary;
      } catch {
        this.library = null;
      }
    }
    return this.library ?? null;
  }

  private bundleName(): string {
    return this.context!.abilityInfo.bundleName;
  }

  private path(name: string): string {
    return this.context!.filesDir + '/' + name;
  }

  private async inspect(folder: string, secret: Secret): Promise<Report> {
    const library = await this.installer();
    if (library === null) {
      return { code: 'unavailable' };
    }
    return JSON.parse(await library.inspect(folder + '/' + KEY_STORE, folder + '/' + CERTIFICATE,
      folder + '/' + PROFILE, secret.password, secret.keyPassword, this.bundleName())) as Report;
  }

  // --- Status ---

  private async status(): Promise<Map<string, Object | null>> {
    const answer = new Map<string, Object | null>();
    answer.set('port', await this.port());
    answer.set('folder', await this.folderPath());
    if (await this.installer() === null) {
      answer.set('code', 'unavailable');
      return answer;
    }
    await this.takeEarlierFiles();
    answer.set('folderCode', await this.takeFolderFiles());
    const secret = await this.readSecret();
    if (!this.complete(this.path(STORE)) || secret === null) {
      answer.set('code', 'none');
      return answer;
    }
    const report = await this.inspect(this.path(STORE), secret);
    answer.set('code', report.code);
    answer.set('alias', report.alias ?? null);
    answer.set('validUntil', report.validUntil ?? null);
    return answer;
  }

  private async setting(name: string, fallback: preferences.ValueType): Promise<preferences.ValueType> {
    const store = await preferences.getPreferences(this.context!, 'flutify_update_installer');
    return await store.get(name, fallback);
  }

  private async setSetting(name: string, value: preferences.ValueType): Promise<void> {
    const store = await preferences.getPreferences(this.context!, 'flutify_update_installer');
    await store.put(name, value);
    await store.flush();
  }

  private async port(): Promise<number> {
    return await this.setting('port', DEFAULT_PORT) as number;
  }

  // --- The signing files ---

  private complete(folder: string): boolean {
    return PARTS.every((name) => fileIo.accessSync(folder + '/' + name));
  }

  private removeFolder(folder: string): void {
    if (fileIo.accessSync(folder)) {
      fileIo.rmdirSync(folder);
    }
  }

  private makeStaging(): string {
    const folder = this.path(STAGING);
    this.removeFolder(folder);
    fileIo.mkdirSync(folder);
    return folder;
  }

  private partOf(name: string): string | null {
    const lower = name.toLowerCase();
    if (lower.endsWith('.p12') || lower.endsWith('.pfx')) {
      return KEY_STORE;
    }
    if (lower.endsWith('.cer') || lower.endsWith('.crt') || lower.endsWith('.pem')) {
      return CERTIFICATE;
    }
    return lower.endsWith('.p7b') ? PROFILE : null;
  }

  private copyFile(from: string, to: string): void {
    const source = fileIo.openSync(from, fileIo.OpenMode.READ_ONLY);
    try {
      if (fileIo.statSync(source.fd).size > MAX_FILE_SIZE) {
        throw new Error('not a signing file');
      }
      const target = fileIo.openSync(to, fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC | fileIo.OpenMode.READ_WRITE);
      try {
        fileIo.copyFileSync(source.fd, target.fd);
        fileIo.fsyncSync(target.fd);
      } finally {
        fileIo.closeSync(target);
      }
    } finally {
      fileIo.closeSync(source);
    }
  }

  private sameFile(one: string, other: string): boolean {
    const contents: Array<Uint8Array> = [];
    for (const path of [one, other]) {
      const file = fileIo.openSync(path, fileIo.OpenMode.READ_ONLY);
      try {
        const size = fileIo.statSync(file.fd).size;
        if (size > MAX_FILE_SIZE) {
          return false;
        }
        const buffer = new ArrayBuffer(size);
        fileIo.readSync(file.fd, buffer);
        contents.push(new Uint8Array(buffer));
      } finally {
        fileIo.closeSync(file);
      }
    }
    return contents[0].length === contents[1].length &&
      contents[0].every((value, index) => value === contents[1][index]);
  }

  /** Opens the system's file picker and stages what was chosen. */
  private async pick(folder: string): Promise<Map<string, Object>> {
    const options = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 10;
    options.selectMode = picker.DocumentSelectMode.FILE;
    options.fileSuffixFilters = ['p12, cer, p7b|.p12,.pfx,.cer,.crt,.pem,.p7b'];
    if (folder !== '') {
      options.defaultFilePathUri = folder;
    }
    const uris = await new picker.DocumentViewPicker(this.context!).select(options);
    const answer = new Map<string, Object>();
    if (uris === undefined || uris.length === 0) {
      answer.set('code', 'cancelled');
      return answer;
    }
    const staging = this.makeStaging();
    for (const uri of uris) {
      const part = this.partOf(new fileUri.FileUri(uri).name);
      if (part !== null) {
        this.copyFile(uri, staging + '/' + part);
      }
    }
    // A renewed certificate or profile may come alone: the rest stays.
    const missing: Array<string> = [];
    for (const name of PARTS) {
      if (fileIo.accessSync(staging + '/' + name)) {
        continue;
      }
      if (fileIo.accessSync(this.path(STORE) + '/' + name)) {
        this.copyFile(this.path(STORE) + '/' + name, staging + '/' + name);
      } else {
        missing.push(name.substring(name.lastIndexOf('.')));
      }
    }
    if (missing.length > 0) {
      this.removeFolder(staging);
      answer.set('code', 'incomplete');
      answer.set('missing', missing.join(' '));
      return answer;
    }
    answer.set('code', await this.storeWithKnownPassword(staging));
    return answer;
  }

  /** Saves asking for a password that is already there. */
  private async storeWithKnownPassword(staging: string): Promise<string> {
    const secret = await this.readSecret();
    if (secret === null) {
      return 'needPassword';
    }
    const report = await this.inspect(staging, secret);
    if (report.code === 'passwordWrong' || report.code === 'keyPasswordWrong') {
      return 'needPassword';
    }
    if (report.code === 'ok') {
      if (await this.isOtherKey(report)) {
        return 'keyChanged';
      }
      await this.commit(staging, secret, report);
    } else {
      this.removeFolder(staging);
    }
    return report.code;
  }

  /**
   * The system refuses to install over an app signed with another key, and
   * removing that app would take its data along. So nobody changes the key
   * without having been told.
   */
  private async isOtherKey(report: Report): Promise<boolean> {
    const known = await this.setting('keyId', '') as string;
    return known !== '' && known !== report.keyId && this.complete(this.path(STORE));
  }

  /** Without a password, the one already stored is used. */
  private async storeStaged(password: string | null, keyPassword: string, replaceKey: boolean): Promise<string> {
    const staging = this.path(STAGING);
    if (!this.complete(staging)) {
      return 'incomplete';
    }
    const secret: Secret | null = typeof password === 'string'
      ? { password: password, keyPassword: keyPassword } : await this.readSecret();
    if (secret === null) {
      return 'needPassword';
    }
    const report = await this.inspect(staging, secret);
    if (report.code === 'ok') {
      if (!replaceKey && await this.isOtherKey(report)) {
        return 'keyChanged';
      }
      await this.commit(staging, secret, report);
    } else if (report.code !== 'passwordWrong' && report.code !== 'keyPasswordWrong') {
      this.removeFolder(staging);
    }
    return report.code;
  }

  /** What is stored is only replaced by files that were checked before. */
  private async commit(staging: string, secret: Secret, report: Report): Promise<void> {
    await this.writeSecret(secret);
    await this.setSetting('keyId', report.keyId ?? '');
    this.removeFolder(this.path(STORE));
    fileIo.renameSync(staging, this.path(STORE));
    await this.fillFolder();
  }

  private async remove(): Promise<void> {
    await this.emptyFolder();
    this.removeFolder(this.path(STAGING));
    this.removeFolder(this.path(STORE));
    await this.removeSecret();
    await this.setSetting('keyId', '');
    if (fileIo.accessSync(this.path('update_hdc_key'))) {
      fileIo.unlinkSync(this.path('update_hdc_key'));
    }
  }

  /**
   * A build someone made for themselves keeps signing files and a readable
   * password in files/signing. Taken over once, then that folder goes.
   */
  private async takeEarlierFiles(): Promise<void> {
    const earlier = this.path(EARLIER);
    if (!fileIo.accessSync(earlier + '/meta.json') || this.complete(this.path(STORE))) {
      return;
    }
    try {
      const meta = JSON.parse(fileIo.readTextSync(earlier + '/meta.json')) as EarlierMeta;
      if (meta.p12 === undefined || meta.p7b === undefined || meta.password === undefined) {
        return;
      }
      const staging = this.makeStaging();
      this.copyFile(earlier + '/' + meta.p12, staging + '/' + KEY_STORE);
      this.copyFile(earlier + '/' + (meta.cer ?? meta.p12.replace('.p12', '.cer')), staging + '/' + CERTIFICATE);
      this.copyFile(earlier + '/' + meta.p7b, staging + '/' + PROFILE);
      const secret: Secret = { password: meta.password, keyPassword: '' };
      const report = await this.inspect(staging, secret);
      if (COMPLETE_CODES.includes(report.code)) {
        await this.commit(staging, secret, report);
        this.removeFolder(earlier);
      } else {
        this.removeFolder(staging);
      }
    } catch {
      this.removeFolder(this.path(STAGING));
    }
  }

  // --- The password ---

  private encode(text: string): Uint8Array {
    return new util.TextEncoder().encodeInto(text);
  }

  private async writeSecret(secret: Secret): Promise<void> {
    const entry: asset.AssetMap = new Map();
    entry.set(asset.Tag.ALIAS, this.encode(SECRET_ALIAS));
    entry.set(asset.Tag.SECRET, this.encode(JSON.stringify(secret)));
    entry.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_FIRST_UNLOCKED);
    entry.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
    entry.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    await asset.add(entry);
  }

  private async readSecret(): Promise<Secret | null> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.encode(SECRET_ALIAS));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const found = await asset.query(query);
      if (found.length === 0) {
        return null;
      }
      const bytes = found[0].get(asset.Tag.SECRET) as Uint8Array;
      return JSON.parse(util.TextDecoder.create('utf-8').decodeToString(bytes)) as Secret;
    } catch {
      return null;
    }
  }

  private async removeSecret(): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, this.encode(SECRET_ALIAS));
    try {
      await asset.remove(query);
    } catch {
      // There was none.
    }
  }

  // --- The folder the file manager shows ---

  private async folderUri(): Promise<string> {
    return await this.setting('folder', '') as string;
  }

  private async folderPath(): Promise<string | null> {
    const uri = await this.folderUri();
    if (uri === '') {
      return null;
    }
    const path = new fileUri.FileUri(uri).path;
    return fileIo.accessSync(path) ? path : null;
  }

  /** Makes the folder on first use, which needs no permission of its own. */
  private async openFolder(): Promise<Map<string, Object>> {
    if (await this.folderPath() === null) {
      const options = new picker.DocumentSaveOptions();
      options.pickerMode = picker.DocumentPickerMode.DOWNLOAD;
      const uris = await new picker.DocumentViewPicker(this.context!).save(options);
      if (uris === undefined || uris.length === 0) {
        const answer = new Map<string, Object>();
        answer.set('code', 'cancelled');
        return answer;
      }
      await this.setSetting('folder', uris[0]);
      await this.fillFolder();
    }
    return await this.pick(await this.folderUri());
  }

  /** The files of each kind in the folder. */
  private async folderFiles(): Promise<Map<string, Array<string>>> {
    const files = new Map<string, Array<string>>();
    const folder = await this.folderPath();
    if (folder === null) {
      return files;
    }
    for (const name of fileIo.listFileSync(folder)) {
      const part = this.partOf(name);
      if (part !== null) {
        const known = files.get(part) ?? [];
        known.push(folder + '/' + name);
        files.set(part, known);
      }
    }
    return files;
  }

  private newest(paths: Array<string>): string {
    return paths.reduce((best, path) =>
      fileIo.statSync(path).mtime > fileIo.statSync(best).mtime ? path : best);
  }

  /** Puts a copy of what is in use into the folder, if there is one. */
  private async fillFolder(): Promise<void> {
    try {
      const folder = await this.folderPath();
      if (folder === null || !this.complete(this.path(STORE))) {
        return;
      }
      const files = await this.folderFiles();
      for (const name of PARTS) {
        const stored = this.path(STORE) + '/' + name;
        const present = files.get(name) ?? [];
        if (!present.some((path) => this.sameFile(path, stored))) {
          this.copyFile(stored, present.length === 0 ? folder + '/' + name : this.newest(present));
        }
      }
    } catch {
      // The folder is a convenience: signing uses the app's own files.
    }
  }

  /** Takes out the copies, and nothing the person put there themselves. */
  private async emptyFolder(): Promise<void> {
    try {
      const files = await this.folderFiles();
      for (const name of PARTS) {
        const stored = this.path(STORE) + '/' + name;
        for (const path of files.get(name) ?? []) {
          if (fileIo.accessSync(stored) && this.sameFile(path, stored)) {
            fileIo.unlinkSync(path);
          }
        }
      }
    } catch {
      // See fillFolder.
    }
  }

  /**
   * Picks up files that were put into the folder by hand. Returns null when
   * there is nothing new, or what came of them.
   */
  private async takeFolderFiles(): Promise<string | null> {
    try {
      const files = await this.folderFiles();
      const chosen = new Map<string, string>();
      let changed = false;
      for (const name of PARTS) {
        const stored = this.path(STORE) + '/' + name;
        const present = files.get(name) ?? [];
        if (present.length > 0) {
          const path = this.newest(present);
          chosen.set(name, path);
          changed = changed || !fileIo.accessSync(stored) || !this.sameFile(path, stored);
        } else if (fileIo.accessSync(stored)) {
          chosen.set(name, stored);
        }
      }
      if (!changed || chosen.size < PARTS.length) {
        return null;
      }
      const staging = this.makeStaging();
      chosen.forEach((from, name) => this.copyFile(from, staging + '/' + name));
      return await this.storeWithKnownPassword(staging);
    } catch {
      return null;
    }
  }

  // --- Installing ---

  private tell(stage: string, value: number): void {
    const event = new Map<string, Object>();
    event.set('stage', stage);
    event.set('value', value);
    this.channel?.invokeMethod('stage', event);
  }

  /** With an empty path, only checks that the device lets the app in. */
  private async connect(hap: string): Promise<Map<string, Object>> {
    const library = await this.installer();
    const answer = new Map<string, Object>();
    if (library === null) {
      answer.set('code', 'unavailable');
      return answer;
    }
    const result = JSON.parse(await library.connect(this.path('update_hdc_key'), hap, await this.port(),
      (event: string, value: number) => this.tell(event, value))) as ConnectionAnswer;
    answer.set('code', result.code);
    answer.set('detail', result.detail);
    return answer;
  }

  private async install(hap: string): Promise<Map<string, Object>> {
    const answer = new Map<string, Object>();
    const library = await this.installer();
    const secret = await this.readSecret();
    if (library === null || secret === null || !this.complete(this.path(STORE))) {
      answer.set('code', library === null ? 'unavailable' : 'none');
      return answer;
    }
    const report = await this.inspect(this.path(STORE), secret);
    if (report.code !== 'ok') {
      answer.set('code', report.code);
      return answer;
    }
    this.tell('signing', 0);
    const signed = hap + '.signed.hap';
    try {
      const store = this.path(STORE) + '/';
      const code = await library.sign(store + KEY_STORE, store + CERTIFICATE, store + PROFILE, report.alias!,
        secret.password, secret.keyPassword, hap, signed);
      if (code !== 'ok') {
        answer.set('code', code);
        return answer;
      }
      this.tell('connecting', 0);
      // On success the system ends this app to replace it.
      return await this.connect(signed);
    } finally {
      if (fileIo.accessSync(signed)) {
        fileIo.unlinkSync(signed);
      }
    }
  }
}
