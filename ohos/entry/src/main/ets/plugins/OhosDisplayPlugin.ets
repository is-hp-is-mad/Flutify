import { display } from '@kit.ArkUI';
import {
  BinaryMessenger,
  MethodCall,
  MethodCallHandler,
  MethodChannel,
  MethodResult,
} from '@ohos/flutter_ohos';

/**
 * Reports HarmonyOS foldable posture and inner/outer (cover) screen display
 * mode via MethodChannel `flutify/ohos_display`.
 *
 * Covers flip/pocket cover screens (Huawei Pocket 2, Pocket S, Pura X) as well
 * as bi-fold / tri-fold outer displays (Mate X / Mate XT) using `@kit.ArkUI`'s
 * `display` APIs (`isFoldable`, `getFoldStatus`, `getFoldDisplayMode`).
 */
export class OhosDisplayPlugin implements MethodCallHandler {
  private static readonly CHANNEL = 'flutify/ohos_display';

  private channel: MethodChannel | null = null;
  private listening = false;

  private readonly onFoldStatusChanged = (_status: display.FoldStatus): void => {
    this.pushState();
  };

  private readonly onFoldDisplayModeChanged = (_mode: display.FoldDisplayMode): void => {
    this.pushState();
  };

  private readonly onDisplayChanged = (_id: number): void => {
    this.pushState();
  };

  register(messenger: BinaryMessenger): void {
    this.channel = new MethodChannel(messenger, OhosDisplayPlugin.CHANNEL);
    this.channel.setMethodCallHandler(this);
    if (!this.listening) {
      try {
        if (display.isFoldable()) {
          display.on('foldStatusChange', this.onFoldStatusChanged);
          display.on('foldDisplayModeChange', this.onFoldDisplayModeChanged);
        }
        display.on('change', this.onDisplayChanged);
        this.listening = true;
      } catch {
        // Ignore on devices without foldable display callbacks.
      }
    }
  }

  onMethodCall(call: MethodCall, result: MethodResult): void {
    if (call.method === 'getDisplayState') {
      result.success(this.snapshot());
      return;
    }
    result.notImplemented();
  }

  private pushState(): void {
    this.channel?.invokeMethod('displayStateChanged', this.snapshot());
  }

  private snapshot(): Map<string, Object> {
    const map = new Map<string, Object>();
    let foldable = false;
    try {
      foldable = display.isFoldable();
    } catch {
      foldable = false;
    }
    map.set('isFoldable', foldable);
    map.set('foldStatus', foldable ? this.readFoldStatus() : 'unknown');
    map.set('displayMode', foldable ? this.readFoldDisplayMode() : 'unknown');

    try {
      const current = display.getDefaultDisplaySync();
      map.set('width', current.width);
      map.set('height', current.height);
      map.set('densityPixels', current.densityPixels);
    } catch {
      map.set('width', 0);
      map.set('height', 0);
      map.set('densityPixels', 1.0);
    }
    return map;
  }

  private readFoldStatus(): string {
    try {
      switch (display.getFoldStatus()) {
        case display.FoldStatus.FOLD_STATUS_EXPANDED:
          return 'expanded';
        case display.FoldStatus.FOLD_STATUS_FOLDED:
          return 'folded';
        case display.FoldStatus.FOLD_STATUS_HALF_FOLDED:
          return 'halfFolded';
        default:
          return 'unknown';
      }
    } catch {
      return 'unknown';
    }
  }

  private readFoldDisplayMode(): string {
    try {
      switch (display.getFoldDisplayMode()) {
        case display.FoldDisplayMode.FOLD_DISPLAY_MODE_FULL:
          return 'full';
        case display.FoldDisplayMode.FOLD_DISPLAY_MODE_MAIN:
          return 'main';
        case display.FoldDisplayMode.FOLD_DISPLAY_MODE_SUB:
          return 'sub';
        case display.FoldDisplayMode.FOLD_DISPLAY_MODE_COORDINATION:
          return 'coordination';
        default:
          return 'unknown';
      }
    } catch {
      return 'unknown';
    }
  }

  dispose(): void {
    if (this.listening) {
      try {
        display.off('foldStatusChange', this.onFoldStatusChanged);
        display.off('foldDisplayModeChange', this.onFoldDisplayModeChanged);
        display.off('change', this.onDisplayChanged);
      } catch {
        // Ignore cleanup failures.
      }
      this.listening = false;
    }
    this.channel?.setMethodCallHandler(null);
    this.channel = null;
  }
}
