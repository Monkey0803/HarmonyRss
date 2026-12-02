/** 明确测量菜单文字高度：保留MenuItem所需的确定行高，同时让长文案完整换行。 */
import { MenuItemSpec } from './MenuSpec';
import { themePalette } from '../../model/ThemePalette';

@ComponentV2
export struct AppMenuRow {
  @Require @Param item: MenuItemSpec = new MenuItemSpec('', '', () => {});
  @Local labelWidthVp: number = 0;

  private rowHeight(): number {
    const context = this.getUIContext();
    const resources = context.getHostContext()?.resourceManager;
    const minimum: number = resources?.getNumber($r('app.float.menu_item_height').id) ?? 48;
    const side: number = resources?.getNumber($r('app.float.space_m').id) ?? 12;
    const vertical: number = resources?.getNumber($r('app.float.space_s').id) ?? 8;
    const icon: number = this.item.icon === undefined ? 0 :
      (resources?.getNumber($r('app.float.icon_size').id) ?? 22) + vertical;
    const fallbackWidth: number = (resources?.getNumber($r('app.float.menu_width').id) ?? 220) - side * 2 - icon;
    const measured: SizeOptions = context.getMeasureUtils().measureTextSize({
      textContent: this.item.label,
      fontSize: $r('app.float.font_size_body'),
      fontWeight: this.item.selected ? FontWeight.Medium : FontWeight.Regular,
      constraintWidth: Math.max(1, this.labelWidthVp > 0 ? this.labelWidthVp : fallbackWidth)
    });
    return Math.max(minimum, Math.ceil(context.px2vp(Number(measured.height))) + vertical * 2);
  }

  build() {
    Row({ space: $r('app.float.space_s') }) {
      if (this.item.icon !== undefined) {
        SymbolGlyph(this.item.icon)
          .fontSize($r('app.float.icon_size'))
          .fontColor([this.item.danger ? $r('app.color.hm_danger') : themePalette.accent()])
          .flexShrink(0)
      }
      Text(this.item.label)
        .fontSize($r('app.float.font_size_body'))
        .fontWeight(this.item.selected ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.item.selected ? themePalette.accent() :
          (this.item.danger ? $r('app.color.hm_danger') : $r('app.color.hm_text_primary')))
        .layoutWeight(1)
        .onAreaChange((_previous: Area, current: Area) => {
          const nextWidth: number = Number(current.width);
          if (nextWidth > 0 && Math.abs(this.labelWidthVp - nextWidth) > 0.5) {
            this.labelWidthVp = nextWidth;
          }
        })
    }
    .width('100%')
    .height(this.rowHeight())
    .padding({ left: $r('app.float.space_m'), right: $r('app.float.space_m') })
    .alignItems(VerticalAlign.Center)
    .backgroundColor(this.item.selected ? themePalette.tint() : $r('app.color.hm_page_transparent'))
    .borderRadius($r('app.float.radius_card'))
    .onClick(() => {
      if (this.item.enabled) {
        this.item.action();
      }
    })
  }
}
