import { common } from '@kit.AbilityKit';
import { FlutterPage } from '@ohos/flutter_ohos';
import { ImmersiveGlassPlugin } from '../plugins/ImmersiveGlassPlugin';

let storage = LocalStorage.getShared();
const EVENT_BACK_PRESS = 'EVENT_BACK_PRESS';

@Entry(storage)
@Component
struct Index {
  private context = getContext(this) as common.UIAbilityContext;
  @LocalStorageLink('viewId') viewId: string = '';
  // The native bar and menus of the immersive light theme, over the Flutter
  // page. Stays empty where the system or the device doesn't have it.
  @State immersiveLayer: WrappedBuilder<[]> | undefined = undefined;

  aboutToAppear(): void {
    ImmersiveGlassPlugin.uiContext = this.getUIContext();
    ImmersiveGlassPlugin.load().then((module) => {
      this.immersiveLayer = module?.immersiveLayer;
    });
  }

  aboutToDisappear(): void {
    ImmersiveGlassPlugin.uiContext = null;
  }

  build() {
    Stack() {
      FlutterPage({ viewId: this.viewId })
      if (this.immersiveLayer !== undefined) {
        this.immersiveLayer.builder()
      }
    }
    .width('100%')
    .height('100%')
  }

  // Hands the system back gesture to Flutter; without this the system handles
  // it and leaves the app instead of closing the current page.
  onBackPress(): boolean {
    this.context.eventHub.emit(EVENT_BACK_PRESS);
    return true;
  }
}
