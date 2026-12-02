/** 系统字体变化驱动的控件几何；字体继续使用fp，不通过限制字号回避重排。 */
import { common } from '@kit.AbilityKit';
import { UIContext } from '@kit.ArkUI';

@ObservedV2
export class UiMetrics {
  @Trace largeFont: boolean = false;
  @Trace controlHeight: number = 44;
  @Trace chipHeight: number = 32;
  @Trace filterHeight: number = 40;
  @Trace filterBarHeight: number = 48;

  refresh(context: common.Context, scale: number, uiContext: UIContext): void {
    const fontScale: number = Number.isFinite(scale) && scale > 0 ? scale : 1;
    const resources = context.resourceManager;
    const body: number = uiContext.px2vp(resources.getNumber($r('app.float.font_size_body').id));
    const caption: number = uiContext.px2vp(resources.getNumber($r('app.float.font_size_caption').id));
    const padding: number = resources.getNumber($r('app.float.space_s').id);
    // 输入和按钮共享字体自适应几何，同时尊重各自的语义最小高度。
    const minimum: number = Math.max(
      resources.getNumber($r('app.float.input_field_min_height').id),
      resources.getNumber($r('app.float.button_min_height').id));
    const chip: number = resources.getNumber($r('app.float.value_chip_height').id);
    // 1.4倍行盒 + 文字上下留白，尺寸为vp；fp资源的getNumber返回px，先用窗口UIContext还原vp基准，再应用字体倍率。
    this.largeFont = fontScale > 1.5;
    this.controlHeight = Math.max(minimum, Math.ceil(body * fontScale * 1.4 + padding * 2));
    this.chipHeight = Math.max(chip, Math.ceil(caption * fontScale * 1.4));
    this.filterHeight = this.chipHeight + padding;
    this.filterBarHeight = this.filterHeight + padding;
  }
}

export const uiMetrics: UiMetrics = new UiMetrics();
