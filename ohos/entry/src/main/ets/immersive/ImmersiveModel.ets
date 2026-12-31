/** Where a menu opens, in vp from the top left corner of the window. */
export interface AnchorRect {
  x: number;
  y: number;
  width: number;
  height: number;
}

/** One line of a native menu. A line without a label is a divider. */
@ObservedV2
export class ImmersiveMenuItem {
  id: number = -1;
  label: string = '';
  subtitle: string = '';
  /** The app's own icon as a `data:image/png;base64,` address, or empty. */
  icon: string = '';
  checked: boolean = false;
  destructive: boolean = false;
  enabled: boolean = true;
  submenu: boolean = false;
  /** A heading or a menu title: shown, but cannot be chosen. */
  heading: boolean = false;
}

/** A menu that is waiting for its turn. */
interface MenuRequest {
  groups: ImmersiveMenuItem[][];
  anchor: AnchorRect;
  done: (id: number | null) => void;
}

/**
 * What the native layer shows, written by ImmersiveGlassPlugin and read by
 * ImmersiveLayer. This file uses nothing newer than API 17, so it can be
 * loaded on every system the app runs on.
 */
@ObservedV2
export class ImmersiveModel {
  private static created: ImmersiveModel | null = null;

  /**
   * Created on first use, never by a static field of this class: static fields
   * are filled in before `@ObservedV2` and `@Trace` are applied. The fields of
   * an object made that early hide the observed ones, so the interface never
   * learns about a change: no menu opens and no bar shows.
   */
  static get instance(): ImmersiveModel {
    if (ImmersiveModel.created === null) {
      ImmersiveModel.created = new ImmersiveModel();
    }
    return ImmersiveModel.created;
  }

  /** How long the system gets to put a menu on screen, in ms. */
  private static readonly OPEN_TIMEOUT = 1000;
  /** How long a closing menu may keep the next one waiting, in ms. */
  private static readonly CLOSE_TIMEOUT = 600;

  @Trace barVisible: boolean = false;
  @Trace barLabels: string[] = [];
  @Trace barIndex: number = 0;
  @Trace barX: number = 0;
  @Trace barY: number = 0;
  @Trace barWidth: number = 0;
  @Trace barHeight: number = 64;
  @Trace accent: string = '#FF1ED760';
  @Trace foreground: string = '#FF000000';

  @Trace menuShown: boolean = false;
  /** The lines between two dividers form a group. */
  @Trace menuGroups: ImmersiveMenuItem[][] = [];
  @Trace menuX: number = 0;
  @Trace menuY: number = 0;
  @Trace menuWidth: number = 1;
  @Trace menuHeight: number = 1;

  /** Set by the plugin. */
  onTab: ((index: number) => void) | null = null;
  onBarShown: ((shown: boolean) => void) | null = null;

  private menuResult: ((id: number | null) => void) | null = null;
  private waiting: MenuRequest | null = null;
  /** From opening a menu until the system has taken it away again. */
  private menuPresent: boolean = false;
  private menuTimer: number | undefined = undefined;

  /**
   * [done] gets the id of the chosen line, -1 when the menu was dismissed, or
   * null when the system did not show it.
   */
  openMenu(items: ImmersiveMenuItem[], anchor: AnchorRect, done: (id: number | null) => void): void {
    const replaced = this.waiting;
    this.waiting = null;
    replaced?.done(-1);
    this.finishMenu(-1);
    const groups: ImmersiveMenuItem[][] = [];
    let group: ImmersiveMenuItem[] = [];
    for (const item of items) {
      if (item.label.length > 0) {
        group.push(item);
      } else if (group.length > 0) {
        groups.push(group);
        group = [];
      }
    }
    if (group.length > 0) {
      groups.push(group);
    }
    this.waiting = { groups: groups, anchor: anchor, done: done };
    if (this.menuPresent) {
      // A submenu opens while its parent is still fading out. The system would
      // ignore it, and then report the parent's end as if it were the new one's.
      this.startTimer(() => this.menuGone(), ImmersiveModel.CLOSE_TIMEOUT);
    } else {
      this.openWaiting();
    }
  }

  private openWaiting(): void {
    const next = this.waiting;
    if (next === null) {
      return;
    }
    this.waiting = null;
    this.menuGroups = next.groups;
    this.menuX = next.anchor.x;
    this.menuY = next.anchor.y;
    this.menuWidth = Math.max(1, next.anchor.width);
    this.menuHeight = Math.max(1, next.anchor.height);
    this.menuResult = next.done;
    this.menuPresent = true;
    this.menuShown = true;
    this.startTimer(() => {
      // Nothing on screen: let Flutter draw this menu instead of leaving the
      // user with a button that does nothing.
      console.warn('[immersive] the system did not show the menu');
      this.menuPresent = false;
      this.finishMenu(null);
    }, ImmersiveModel.OPEN_TIMEOUT);
  }

  /** The system is showing the menu. */
  menuAppeared(): void {
    if (this.menuResult !== null) {
      this.stopTimer();
    }
  }

  /** The system has taken the menu away. */
  menuGone(): void {
    this.menuPresent = false;
    this.finishMenu(-1);
    this.openWaiting();
  }

  /**
   * Closes the menu and reports the choice, once; -1 means it was dismissed,
   * null that it was never shown.
   */
  finishMenu(id: number | null): void {
    this.stopTimer();
    const done = this.menuResult;
    this.menuResult = null;
    this.menuShown = false;
    done?.(id);
  }

  private startTimer(action: () => void, delay: number): void {
    this.stopTimer();
    this.menuTimer = setTimeout(action, delay);
  }

  private stopTimer(): void {
    clearTimeout(this.menuTimer);
    this.menuTimer = undefined;
  }
}
