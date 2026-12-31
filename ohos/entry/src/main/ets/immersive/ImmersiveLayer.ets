import { FrameCallback, SymbolGlyphModifier, uiMaterial } from '@kit.ArkUI';
import { ImmersiveMenuItem, ImmersiveModel } from './ImmersiveModel';

/**
 * The part of the native theme that needs API 26: everything that carries the
 * system's immersive light material (`沉浸光感`).
 *
 * The system applies that material only to its own components, such as a
 * floating tab bar, menus, dialogs and toasts. It ignores it on a plain
 * container. So these are real ArkUI components laid over the Flutter page,
 * not a background behind Flutter content.
 *
 * Load this file with a dynamic import and only on API 26 or later: older
 * systems have no `uiMaterial` module.
 */
export function immersiveSupported(): boolean {
  return uiMaterial.isImmersiveMaterialSupported() &&
    uiMaterial.getMaterialInfo().state !== uiMaterial.MaterialState.DISABLE;
}

export interface ConfirmOptions {
  title: string;
  message: string;
  cancel: string;
  confirm: string;
  destructive: boolean;
}

/** How long the system gets to put a dialog on screen, in ms. */
const DIALOG_TIMEOUT = 1000;

/** [done] gets null when the system did not show the dialog. */
export function showImmersiveConfirm(context: UIContext, options: ConfirmOptions,
  done: (confirmed: boolean | null) => void): void {
  let answered = false;
  const answer = (confirmed: boolean | null): void => {
    if (!answered) {
      answered = true;
      done(confirmed);
    }
  };
  const timer = setTimeout(() => {
    console.warn('[immersive] the system did not show the dialog');
    answer(null);
  }, DIALOG_TIMEOUT);
  try {
    context.showAlertDialog({
      title: options.title,
      message: options.message,
      autoCancel: true,
      cancel: () => answer(false),
      onWillAppear: () => clearTimeout(timer),
      onDidAppear: () => clearTimeout(timer),
      onWillDisappear: () => answer(false),
      buttonDirection: DialogButtonDirection.AUTO,
      buttons: [
        { value: options.cancel, action: () => answer(false) },
        {
          value: options.confirm,
          fontColor: options.destructive ? $r('sys.color.warning') : undefined,
          action: () => answer(true)
        }
      ],
      systemMaterial: new uiMaterial.ImmersiveMaterial()
    });
  } catch (e) {
    clearTimeout(timer);
    console.warn('[immersive] dialog failed: ' + JSON.stringify(e));
    answer(null);
  }
}

/** Fails when the system could not show the toast. */
export function showImmersiveToast(context: UIContext, message: string, duration: number,
  bottom: number): Promise<number> {
  return context.getPromptAction().openToast({
    message: message,
    duration: duration,
    bottom: bottom,
    systemMaterial: new uiMaterial.ImmersiveMaterial()
  });
}

@ComponentV2
struct ImmersiveBar {
  @Local model: ImmersiveModel = ImmersiveModel.instance;
  private readonly controller: TabsController = new TabsController();
  // Created once: a new object on every update makes the system compute the
  // material again.
  private readonly material: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial({
    style: uiMaterial.ImmersiveStyle.REGULAR,
    interactive: true,
    lightEffect: {}
  });

  private symbol(index: number, selected: boolean): Resource {
    switch (index) {
      case 0:
        return selected ? $r('sys.symbol.house_fill') : $r('sys.symbol.house');
      case 1:
        return $r('sys.symbol.magnifyingglass');
      default:
        return selected ? $r('sys.symbol.music_note_list_fill') : $r('sys.symbol.music_note_list');
    }
  }

  // The color goes on the symbol itself: iconStyle only colors SVG images.
  private icon(index: number, selected: boolean): SymbolGlyphModifier {
    const icon = new SymbolGlyphModifier(this.symbol(index, selected));
    icon.fontColor([selected ? this.model.accent : this.model.foreground]);
    return icon;
  }

  private tabBar(index: number, label: string): BottomTabBarStyle {
    return BottomTabBarStyle.of({ normal: this.icon(index, false), selected: this.icon(index, true) }, label)
      .labelStyle({ selectedColor: this.model.accent, unselectedColor: this.model.foreground })
      // The icon above its label, like the bar this one covers.
      .layoutMode(LayoutMode.VERTICAL);
  }

  build() {
    // Exactly as large as the bar: the pages belong to Flutter, and a taller
    // Tabs would take their touches.
    Tabs({ barPosition: BarPosition.End, index: this.model.barIndex, controller: this.controller }) {
      ForEach(this.model.barLabels, (label: string, index: number) => {
        TabContent()
          .tabBar(this.tabBar(index, label))
      }, (label: string, index: number) => `${index}-${label}-${this.model.accent}-${this.model.foreground}`)
    }
    .vertical(false)
    .scrollable(false)
    .animationDuration(0)
    .barOverlap(true)
    .barHeight(this.model.barHeight)
    .barFloatingStyle({
      barWidth: {
        smallBarWidth: this.model.barWidth,
        mediumBarWidth: this.model.barWidth,
        largeBarWidth: this.model.barWidth
      },
      barSideMargin: 0,
      barBottomMargin: 0,
      maskHeight: 0,
      systemMaterial: this.material
    })
    .backgroundColor(Color.Transparent)
    .clip(false)
    .width(this.model.barWidth)
    .height(this.model.barHeight)
    .position({ x: this.model.barX, y: this.model.barY })
    .onTabBarClick((index: number) => this.model.onTab?.(index))
    .onAppear(() => {
      // Flutter keeps drawing its own bar until this arrives. Wait for the
      // first frame, so the two bars overlap instead of leaving a gap.
      this.getUIContext().postFrameCallback(new BarShown(this.model));
    })
    .onDisAppear(() => this.model.onBarShown?.(false))
  }
}

class BarShown extends FrameCallback {
  private readonly model: ImmersiveModel;

  constructor(model: ImmersiveModel) {
    super();
    this.model = model;
  }

  onFrame(_time: number): void {
    this.model.onBarShown?.(true);
  }
}

@ComponentV2
struct ImmersiveMenu {
  @Local model: ImmersiveModel = ImmersiveModel.instance;
  private readonly material: uiMaterial.ImmersiveMaterial = new uiMaterial.ImmersiveMaterial();

  private color(item: ImmersiveMenuItem): ResourceColor {
    if (item.destructive) {
      return $r('sys.color.warning');
    }
    return item.checked ? this.model.accent : $r('sys.color.font_primary');
  }

  @Builder
  row(item: ImmersiveMenuItem) {
    Row({ space: 12 }) {
      if (item.icon.length > 0) {
        Image(item.icon)
          .width(20)
          .height(20)
      }
      Column() {
        Text(item.label)
          .fontSize(item.heading ? 13 : 16)
          .fontColor(item.heading ? $r('sys.color.font_secondary') : this.color(item))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        if (item.subtitle.length > 0) {
          Text(item.subtitle)
            .fontSize(13)
            .fontColor($r('sys.color.font_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (item.checked) {
        SymbolGlyph($r('sys.symbol.checkmark'))
          .fontSize(18)
          .fontColor([this.model.accent])
      } else if (item.submenu) {
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(18)
          .fontColor([$r('sys.color.icon_secondary')])
      }
    }
    .width('100%')
    .constraintSize({ minHeight: item.heading ? 32 : (item.subtitle.length > 0 ? 60 : 48) })
    .padding({ left: 12, right: 12 })
    .opacity(item.enabled ? 1 : 0.4)
  }

  @Builder
  menu() {
    Menu() {
      // The system draws a divider between two groups.
      ForEach(this.model.menuGroups, (group: ImmersiveMenuItem[]) => {
        MenuItemGroup() {
          ForEach(group, (item: ImmersiveMenuItem) => {
            // Not `{ builder: ... }`: that makes an empty line whose submenu
            // is the row.
            MenuItem(this.row(item))
              .enabled(item.enabled && !item.heading)
              .onClick(() => this.model.finishMenu(item.id))
          }, (item: ImmersiveMenuItem) => `${item.id}-${item.label}`)
        }
      }, (group: ImmersiveMenuItem[], index: number) => `${index}-${group.length}-${group[0].label}`)
    }
    .width(256)
  }

  build() {
    // Nothing to see: only the place where the menu opens.
    Column()
      .width(this.model.menuWidth)
      .height(this.model.menuHeight)
      .position({ x: this.model.menuX, y: this.model.menuY })
      .hitTestBehavior(HitTestMode.None)
      .bindMenu(this.model.menuShown, this.menu(), {
        systemMaterial: this.material,
        onWillAppear: () => this.model.menuAppeared(),
        onAppear: () => this.model.menuAppeared(),
        onDisappear: () => this.model.menuGone()
      })
  }
}

@ComponentV2
struct ImmersiveRoot {
  @Local model: ImmersiveModel = ImmersiveModel.instance;

  build() {
    Stack() {
      if (this.model.barVisible) {
        ImmersiveBar()
      }
      ImmersiveMenu()
    }
    .width('100%')
    .height('100%')
    // The page below keeps every touch outside the bar and an open menu.
    .hitTestBehavior(HitTestMode.Transparent)
  }
}

@Builder
function buildImmersiveLayer() {
  ImmersiveRoot()
}

export const immersiveLayer: WrappedBuilder<[]> = wrapBuilder(buildImmersiveLayer);
