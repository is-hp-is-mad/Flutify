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

/**
 * What the native layer shows, written by ImmersiveGlassPlugin and read by
 * ImmersiveLayer. This file uses nothing newer than API 17, so it can be
 * loaded on every system the app runs on.
 */
@ObservedV2
export class ImmersiveModel {
  static readonly instance: ImmersiveModel = new ImmersiveModel();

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

  private menuResult: ((id: number) => void) | null = null;

  openMenu(items: ImmersiveMenuItem[], anchor: AnchorRect, done: (id: number) => void): void {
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
    this.menuGroups = groups;
    this.menuX = anchor.x;
    this.menuY = anchor.y;
    this.menuWidth = Math.max(1, anchor.width);
    this.menuHeight = Math.max(1, anchor.height);
    this.menuResult = done;
    this.menuShown = true;
  }

  /** Reports the choice once; -1 means the menu was dismissed. */
  finishMenu(id: number): void {
    const done = this.menuResult;
    this.menuResult = null;
    this.menuShown = false;
    done?.(id);
  }
}
