/*
 * SafeAreaController.ets — 底部避让尺寸（Model 层：屏蔽窗口能力）。
 *
 * 应用在 EntryAbility 里调用了 setWindowLayoutFullScreen(true)，布局不做系统栏避让。
 * 顶部由 HDS 标题栏的 enableComponentSafeArea / avoidLayoutSafeArea 处理，界面无需自己估算；
 * 这里提供「内容要为浮层让出多少」：
 *   - contentTopInsetVp：可滚动内容顶部预留量（= 系统状态栏 + 标题栏高度），
 *     供把占位块放进滚动内容里的页面使用（标题栏是浮层，内容从其下方穿过）。
 *     注意：这个值只有在滚动内容**从顶部开始排**时才是准的 —— Scroll 默认会把短内容整体居中，
 *     会让首屏顶部凭空多出一条空白，所以各页都显式设置了 `.align(Alignment.TopStart)`。
 *   - contentBottomInsetVp：可滚动内容底部预留量（= 悬浮页签栏高度 + 间距 + 系统导航条高度）；
 *   - bottomInsetVp：系统导航条高度，用于底部没有悬浮栏的页面内缩。
 *
 * 单位统一换算成 vp，方便直接用于布局；旋转 / 分屏 / 折叠时由 avoidAreaChange 刷新。
 *
 * 宽度断点（分栏 / 侧栏）不在这里：由 service/DeviceService 用 mediaquery 独占维护
 * （见 common/constants/BreakpointConstants），避免同一件事有两个数据源。
 */

import { window } from '@kit.ArkUI';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { CommonConstants } from '../common/constants/CommonConstants';

const DOMAIN: number = 0x0000;
const TAG: string = 'SafeAreaController';

@ObservedV2
export class SafeAreaController {
  /** 顶部系统状态栏高度（vp）。 */
  @Trace topInsetVp: number = 0;
  /** 底部系统导航条高度（vp）。 */
  @Trace bottomInsetVp: number = 0;
  /** 当前键盘高度和窗口下边界（vp），供半模态计算真实可视视口。 */
  @Trace keyboardInsetVp: number = 0;
  @Trace keyboardTopVp: number = 0;
  @Trace windowBottomVp: number = 0;
  @Trace windowTopVp: number = 0;
  /** 可滚动内容顶部预留量（vp）= 系统状态栏 + HDS 紧凑标题栏高度。 */
  @Trace contentTopInsetVp: number = 0;
  /** 页签栏实际高度（vp），由文字测量更新，默认56。 */
  @Trace tabBarHeightVp: number = CommonConstants.TAB_BAR_HEIGHT_VP;

  /** 可滚动内容底部预留量包含字体缩放后新增的栏高。 */
  @Computed
  get contentBottomInsetVp(): number {
    return this.tabClearanceVp + this.bottomInsetVp +
      Math.max(0, this.tabBarHeightVp - CommonConstants.TAB_BAR_HEIGHT_VP);
  }

  private mainWindow: window.Window | undefined = undefined;
  @Trace private tabClearanceVp: number = 0;
  private keyboardHeightChanged: (height: number) => void = (height: number): void => {
    const currentWindow: window.Window | undefined = this.mainWindow;
    if (currentWindow === undefined) {
      return;
    }
    this.keyboardInsetVp = currentWindow.getUIContext().px2vp(Math.max(0, height));
    this.refresh();
  };

  /** 绑定主窗口：读一次尺寸，并监听旋转 / 分屏 / 折叠带来的变化。 */
  attach(context: common.Context, mainWindow: window.Window): void {
    this.tabClearanceVp = this.readFloat(context, $r('app.float.tab_clearance'));
    this.mainWindow = mainWindow;
    this.refresh();
    mainWindow.on('keyboardHeightChange', this.keyboardHeightChanged);
    try {
      mainWindow.on('avoidAreaChange', () => {
        this.refresh();
      });
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'avoidAreaChange listen failed: %{public}d', error.code);
    }
  }

  /** 解绑监听（窗口销毁时调用）。 */
  detach(): void {
    const mainWindow: window.Window | undefined = this.mainWindow;
    if (mainWindow === undefined) {
      return;
    }
    try {
      mainWindow.off('keyboardHeightChange', this.keyboardHeightChanged);
      mainWindow.off('avoidAreaChange');
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'avoidAreaChange off failed: %{public}d', error.code);
    }
    this.mainWindow = undefined;
    this.keyboardInsetVp = 0;
    this.keyboardTopVp = 0;
    this.windowBottomVp = 0;
    this.windowTopVp = 0;
  }

  /** 界面尺寸不硬编码在 .ets 里：从 resources 的 float 读取。 */
  private readFloat(context: common.Context, res: Resource): number {
    try {
      return context.resourceManager.getNumber(res.id);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'read float failed: %{public}d', error.code);
      return 0;
    }
  }

  private refresh(): void {
    const mainWindow: window.Window | undefined = this.mainWindow;
    if (mainWindow === undefined) {
      return;
    }
    try {
      const bounds: window.Rect = mainWindow.getWindowProperties().windowRect;
      this.windowBottomVp = mainWindow.getUIContext().px2vp(bounds.height);
      this.windowTopVp = mainWindow.getUIContext().px2vp(bounds.top);
    } catch (err) {
      this.windowBottomVp = 0;
      this.windowTopVp = 0;
    }
    try {
      const keyboard: window.AvoidArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD);
      this.keyboardTopVp = keyboard.visible && keyboard.bottomRect.height > 0
        ? mainWindow.getUIContext().px2vp(keyboard.bottomRect.top) : 0;
      hilog.debug(DOMAIN, TAG, 'keyboard viewport: inset=%{public}s top=%{public}s bottom=%{public}s origin=%{public}s',
        String(this.keyboardInsetVp), String(this.keyboardTopVp), String(this.windowBottomVp), String(this.windowTopVp));
    } catch (err) {
      this.keyboardTopVp = 0;
    }
    try {
      const statusBar: window.AvoidArea = mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      this.topInsetVp = statusBar.visible
        ? mainWindow.getUIContext().px2vp(statusBar.topRect.height)
        : 0;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'getWindowAvoidArea(TYPE_SYSTEM) failed: %{public}d', error.code);
      this.topInsetVp = 0;
    }
    try {
      const indicator: window.AvoidArea =
        mainWindow.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      // 用窗口自己的 UIContext 做 px→vp 换算：全局 px2vp 已废弃。
      this.bottomInsetVp = indicator.visible
        ? mainWindow.getUIContext().px2vp(indicator.bottomRect.height)
        : 0;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'getWindowAvoidArea(TYPE_NAVIGATION_INDICATOR) failed: %{public}d', error.code);
      this.bottomInsetVp = 0;
    }
    this.contentTopInsetVp = this.topInsetVp + CommonConstants.TITLE_BAR_HEIGHT_VP;
  }
}

/** 全局唯一实例。 */
export const safeArea: SafeAreaController = new SafeAreaController();
