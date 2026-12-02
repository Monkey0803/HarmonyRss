/**
 * 卡片仅支持有限的环境接口。直接绑定深浅色限定资源的透明度，
 * 让宿主更新两层显示；不把资源读取成常量，不依赖提供方进程或轮询。
 */
@ComponentV2
export struct WidgetAccentText {
  @Param label: ResourceStr = '';
  @Require @Param accessibilityLabel: Resource;
  @Param lightAccent: string = '';
  @Param darkAccent: string = '';
  @Param textSize: Resource = $r('app.float.font_size_caption');

  @Builder
  Label(dark: boolean) {
    Text(this.label)
      .fontSize(this.textSize)
      .fontColor(dark
        ? (this.darkAccent.length > 0 ? this.darkAccent : $r('app.color.hm_brand'))
        : (this.lightAccent.length > 0 ? this.lightAccent : $r('app.color.hm_brand')))
      .opacity(dark ? $r('app.float.widget_dark_layer_opacity') : $r('app.float.widget_light_layer_opacity'))
      .accessibilityLevel('no')
  }

  build() {
    Stack() {
      this.Label(false)
      this.Label(true)
    }
    .accessibilityGroup(true)
    .accessibilityLevel('yes')
    .accessibilityText(this.accessibilityLabel)
  }
}

@ComponentV2
export struct WidgetAccentLine {
  @Param lightAccent: string = '';
  @Param darkAccent: string = '';

  @Builder
  Line(dark: boolean) {
    Divider()
      .vertical(true)
      .strokeWidth(2)
      .height($r('app.float.space_m'))
      .color(dark
        ? (this.darkAccent.length > 0 ? this.darkAccent : $r('app.color.hm_brand'))
        : (this.lightAccent.length > 0 ? this.lightAccent : $r('app.color.hm_brand')))
      .opacity(dark ? $r('app.float.widget_dark_layer_opacity') : $r('app.float.widget_light_layer_opacity'))
  }

  build() {
    Stack() {
      this.Line(false)
      this.Line(true)
    }
    .accessibilityLevel('no-hide-descendants')
  }
}
