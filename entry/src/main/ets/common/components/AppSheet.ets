/*
 * AppSheet.ets — 全 App 统一的半模态宿主（纯状态管理 V2）。
 *
 * 两件事固定在这里，调用方只写「面板内容」：
 *   1. 系统材质：复用 MaterialController.overlayMaterial（官方「半模态设置系统材质」示例），
 *      并把背板色让位为透明；API < 26 / 设备不支持时自动退回普通背板；
 *   2. 三挡高度：detents 由 sheetDetentsFor 生成（官方「设置三个不同高度的挡位」示例），
 *      面板可上下拖动吸附到初始挡 / 展开挡 / 紧凑挡。
 *
 * 用法（必须在 Stack 内与页面内容同级，不要把宿主放进 List / Refresh / Scroll）：
 *   Stack() {
 *     // ...页面内容...
 *     AppSheet({ visible: this.showSheet, initialSize: SheetSize.LARGE, onDismiss: () => { ... } }) {
 *       this.SheetContent()
 *     }
 *   }
 *
 * 注意：bindSheet 在拖拽关闭时不会回写 isShow，所以宿主用 onDisappear 触发 onDismiss，
 * 由父组件复位 show / mode 等状态。
 */

import { safeArea } from '../../service/SafeAreaController';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FrameNode } from '@kit.ArkUI';
import { uiMetrics } from '../../model/UiMetrics';
import { appSettings } from '../../model/AppSettings';
import { MaterialController } from '../../service/MaterialController';
import { AppSheetDetents, sheetDetentsFor } from './SheetDetents';

let sheetViewportSequence: number = 0;

function nextSheetViewportId(): string {
  sheetViewportSequence += 1;
  return `rss-sheet-viewport-${sheetViewportSequence}`;
}

@ComponentV2
export struct AppSheet {
  /** 半模态显隐：父组件的 @Local 直接传进来。 */
  @Param visible: boolean = false;
  /** 首挡高度：SheetSize 或固定 vp（保持各面板迁移前的初始高度）。 */
  @Param initialSize: SheetSize | Length = SheetSize.MEDIUM;
  /** 是否显示系统关闭按钮（自绘关闭按钮的面板传 false）。 */
  @Param showClose: boolean = true;
  /** 是否显示控制条。 */
  @Param dragBar: boolean = true;
  @Local contentTopVp: number = 0;
  @Local hostHeightVp: number = 0;
  private viewportId: string = nextSheetViewportId();
  /** 下滑 / 点遮罩 / 关闭按钮关闭后回调：父组件在这里复位 show 与 mode。 */
  @Event onDismiss: () => void = () => {
  };

  /** @BuilderParam 的默认值必须是 @Builder 方法（不能是箭头函数）。 */
  @Builder
  emptyContent() {
  }

  @BuilderParam content: () => void = this.emptyContent;

  /** 首挡不变时复用同一个三元组，避免页面刷新时反复下发新的 detents。 */
  @Computed
  get sheetDetents(): AppSheetDetents {
    return sheetDetentsFor(this.initialSize);
  }

  /** bindSheet 的 builder 参数必须来自 @Builder 方法，不能直接传 @BuilderParam 的调用结果。 */
  @Builder
  sheetContent() {
    Stack({ alignContent: Alignment.TopStart }) {
      Stack({ alignContent: Alignment.TopStart }) {
        this.content()
      }
      .width('100%')
      .height(this.contentViewportHeight())
      .clip(true)
    }
    .width('100%')
    .height('100%')
    .id(this.viewportId)
    .onAreaChange((_previous: Area, current: Area) => {
      const top: number = Number(current.globalPosition.y);
      const extent: number = Number(current.height);
      if (Math.abs(this.contentTopVp - top) > 0.5) {
        this.contentTopVp = top;
      }
      if (extent > 0 && Math.abs(this.hostHeightVp - extent) > 0.5) {
        this.hostHeightVp = extent;
      }
    })
  }

  private measuredContentTop(): number {
    try {
      const context: UIContext = this.getUIContext();
      // 系统Sheet通过祖先变换定位，Inspector矩形不包含该变换；必须读取真实屏幕位置。
      // 首次onArea发生在系统定位前，键盘出现时重新查询已定位的节点。
      const node: FrameNode | null = context.getFrameNodeById(this.viewportId);
      if (node !== null) {
        const position: Position = node.getPositionToScreenWithTransform();
        return Number(position.y) - safeArea.windowTopVp;
      }
      return this.contentTopVp;
    } catch (_) {
      return this.contentTopVp;
    }
  }

  /** 平台可能只裁剪bounds而未缩小origBounds；显式约束子视口，内部Scroll才能滚至提交。 */
  private contentViewportHeight(): Length {
    if ((safeArea.keyboardInsetVp <= 0 && safeArea.keyboardTopVp <= 0) ||
      safeArea.windowBottomVp <= 0 || this.hostHeightVp <= 0) {
      return '100%';
    }
    const heightBottom: number = safeArea.windowBottomVp - safeArea.keyboardInsetVp;
    const keyboardBottom: number = safeArea.keyboardTopVp > 0
      ? Math.min(heightBottom, safeArea.keyboardTopVp) : heightBottom;
    const top: number = this.measuredContentTop();
    const visible: number = keyboardBottom - top;
    hilog.debug(0x0000, 'AppSheet', 'keyboard content top=%{public}s bottom=%{public}s host=%{public}s',
      String(top), String(keyboardBottom), String(this.hostHeightVp));
    return Math.min(this.hostHeightVp, Math.max(uiMetrics.controlHeight, visible));
  }

  private options(): SheetOptions {
    const options: SheetOptions = {
      detents: this.sheetDetents,
      dragBar: this.dragBar,
      showClose: this.showClose,
      // 默认TRANSLATE_AND_SCROLL可能只裁剪可见区域，内部Scroll仍按全高计算而滚不到提交按钮。
      keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
      onDisappear: () => {
        this.onDismiss();
      }
    };
    // 系统材质：内部会在可用时设置 systemMaterial 并把背板色改成 Transparent。
    return MaterialController.sheetOptions(options, appSettings.immersiveOn);
  }

  build() {
    // 满尺寸透明宿主、不参与命中测试：
    //   - bindSheet 必须挂在已上树节点上；
    //   - 宽屏 preferType=POPUP 时弹层相对宿主定位，满尺寸与原先「挂在页面根节点」一致，位置不漂移；
    //   - HitTestMode.None 让页面触摸直接透传，不影响下层内容。
    Stack()
      .width('100%')
      .height('100%')
      .hitTestBehavior(HitTestMode.None)
      .bindSheet(this.visible, this.sheetContent(), this.options())
  }
}
