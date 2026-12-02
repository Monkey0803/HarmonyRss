import { WidgetConstants } from '../common/constants/WidgetConstants';
import { DeepLinkParams } from '../service/DeepLink';
import { WidgetAccentText } from './WidgetAccent';

/** 独立 2×2 互动卡片；提供方与普通卡片共用只读数据。 */
@Entry
@ComponentV2
struct RssInteractiveCard {
  @Local unread: number = 0;
  @Local t1: string = '';
  @Local i1: string = '';
  @Local themeAccentLight: string = '';
  @Local themeAccentDark: string = '';



  private animate(): void {
    const params: Record<string, Object> = {};
    params[WidgetConstants.PARAM_EVENT] = WidgetConstants.EVENT_ANIMATE;
    postCardAction(this, { action: 'message', params: params });
  }

  private openArticle(): void {
    const params: Record<string, Object> = {};
    if (this.i1.length > 0) {
      params[DeepLinkParams.ARTICLE_ID] = this.i1;
    }
    postCardAction(this, { action: 'router', abilityName: 'EntryAbility', params: params });
  }

  build() {
    Column({ space: $r('app.float.space_s') }) {
      Row() {
        Text($r('app.string.widget_title'))
          .fontSize($r('app.float.font_size_section'))
          .fontColor($r('app.color.hm_text_primary'))
          .fontWeight(FontWeight.Medium)
          .layoutWeight(1)
        WidgetAccentText({
          label: '✦',
          accessibilityLabel: $r('app.string.widget_animate'),
          lightAccent: this.themeAccentLight,
          darkAccent: this.themeAccentDark,
          textSize: $r('app.float.font_size_section')
        })
          .onClick(() => { this.animate(); })
      }
      WidgetAccentText({
        label: $r('app.string.home_unread_count', this.unread),
        accessibilityLabel: $r('app.string.home_unread_count', this.unread),
        lightAccent: this.themeAccentLight,
        darkAccent: this.themeAccentDark
      })
      Text(this.t1.length > 0 ? this.t1 : $r('app.string.widget_empty'))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_primary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .onClick(() => { this.openArticle(); })
    }
    .width('100%')
    .height('100%')
    .padding($r('app.float.space_m'))
    .backgroundColor($r('app.color.hm_card_background'))
  }
}
