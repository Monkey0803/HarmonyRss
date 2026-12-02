/*
 * HighlightsView.ets — 标注聚合页（NavDestination 内容）。
 *
 * 把所有文章的标注汇总成一页：按文章分组，组内按时间倒序；支持导出 Markdown / JSON（走系统分享，
 * 可存文件 / 发到其它 App）。点一条标注会打开对应文章并定位到那条标注。
 */

import { HighlightLibraryItem } from '../model/Highlight';
import { highlightStore } from '../service/ArticleServices';
import { feedViewModel } from '../viewmodel/FeedViewModel';
import { articleActions } from '../service/ArticleActions';
import { toJson, toMarkdown } from '../service/HighlightExport';
import { RouterConstants } from '../common/constants/RouterConstants';
import { safeArea } from '../service/SafeAreaController';
import { Toast } from '@monkey0803/toast-kit';
import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppSheet } from '../common/components/AppSheet';
import { ShareContext } from '../model/Share';
import { shareService } from '../service/ShareService';
import { shareViewModel } from '../viewmodel/ShareViewModel';
import { ShareSheet } from './ShareSheet';
import { themePalette } from '../model/ThemePalette';

const DOMAIN: number = 0x0000;
const TAG: string = 'HighlightsView';

@ComponentV2
export struct HighlightsView {
  private shareRequest: number = 0;
  @Param navPathStack: NavPathStack = new NavPathStack();
  @Param scroller: Scroller = new Scroller();
  @Local items: HighlightLibraryItem[] = [];
  @Local loading: boolean = true;
  /** 统一分享面板显隐（本页只有一个 AppSheet 宿主）。 */
  @Local showShare: boolean = false;

  aboutToAppear(): void {
    this.reload();
  }

  aboutToDisappear(): void {
    this.shareRequest += 1;
  }

  private async reload(): Promise<void> {
    this.loading = true;
    this.items = await highlightStore.listAllHighlights();
    this.loading = false;
  }

  private hostContext(): common.UIAbilityContext {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    return context as common.UIAbilityContext;
  }

  /** 导出并拉起系统分享（分享面板里可存文件 / 发到其它 App）。 */
  private async exportAs(markdown: boolean): Promise<void> {
    const emptyHint: string = this.getUIContext().getHostContext()
      ? '（还没有标注）' : '';
    const text: string = markdown
      ? toMarkdown(this.items, emptyHint)
      : toJson(this.items);
    if (this.items.length === 0) {
      Toast.show($r('app.string.hl_export_empty'));
      return;
    }
    const ok: boolean = await articleActions.shareText(this.hostContext(),
      markdown ? '源见 RSS 标注（Markdown）' : '源见 RSS 标注（JSON）', text);
    if (!ok) {
      hilog.warn(DOMAIN, TAG, 'share export failed');
      Toast.show($r('app.string.toast_action_failed'));
    }
  }

  /**
   * 单条标注分享：上下文 = 引文 + 备注 + 所属文章链接（articleId 取自 highlight.articleId，
   * 让面板里的「稍后读」在文章已被删时也能工作）。
   */
  private async openShare(entry: HighlightLibraryItem): Promise<void> {
    const ctx: ShareContext = shareService.highlightContext(entry);
    const request: number = ++this.shareRequest;
    const opened: boolean = await shareViewModel.open(this.hostContext(), ctx);
    if (opened && request === this.shareRequest) {
      this.showShare = true;
    } else if (opened) {
      shareViewModel.close();
    }
  }

  /** 打开该标注所属文章，并让详情页定位到这条标注。 */
  private openHighlight(entry: HighlightLibraryItem): void {
    const articleId: string = entry.highlight.articleId;
    if (!feedViewModel.hasArticle(articleId)) {
      Toast.show($r('app.string.hl_article_gone'));
      return;
    }
    feedViewModel.pendingHighlightId = entry.highlight.id;
    feedViewModel.openArticleById(articleId).then((ok: boolean) => {
      if (!ok) {
        Toast.show($r('app.string.hl_article_gone'));
        return;
      }
      this.navPathStack.pushPath(new NavPathInfo(RouterConstants.PAGE_ARTICLE, ''));
    }).catch(() => {
      Toast.show($r('app.string.hl_article_gone'));
    });
  }

  @Builder
  Header() {
    Column({ space: $r('app.float.space_m') }) {
      Row().width('100%').height(safeArea.contentTopInsetVp)

      Row({ space: $r('app.float.space_s') }) {
        Column({ space: $r('app.float.space_xs') }) {
          Text($r('app.string.hl_library_title'))
            .fontSize($r('app.float.font_size_section'))
            .fontWeight(FontWeight.Bold)
            .fontColor($r('app.color.hm_text_primary'))
          Text($r('app.string.hl_panel_title', this.items.length))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Button($r('app.string.hl_export_md'))
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontSize($r('app.float.font_size_caption'))
          .fontColor(themePalette.accent())
          .onClick(() => {
            this.exportAs(true);
          })
        Button($r('app.string.hl_export_json'))
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontSize($r('app.float.font_size_caption'))
          .fontColor(themePalette.accent())
          .onClick(() => {
            this.exportAs(false);
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  private colorOf(color: string): ResourceColor {
    if (color === 'green') {
      return $r('app.color.hl_green');
    }
    if (color === 'blue') {
      return $r('app.color.hl_blue');
    }
    if (color === 'pink') {
      return $r('app.color.hl_pink');
    }
    return $r('app.color.hl_yellow');
  }

  build() {
    Stack() {
      this.HighlightsBody()

      // 统一分享面板（上下文已在 openShare 里写入 ShareViewModel）。
      AppSheet({
        visible: this.showShare,
        initialSize: SheetSize.LARGE,
        onDismiss: () => {
          this.showShare = false;
          shareViewModel.close();
        }
      }) {
        this.SharePanel()
      }
    }
    .width('100%')
    .height('100%')
  }

  /** 标注列表主体：原先的 build 内容（半模态宿主独立在同级 Stack）。 */
  @Builder
  HighlightsBody() {
    List({ scroller: this.scroller }) {
      ListItem() {
        this.Header()
      }

      if (this.loading) {
        ListItem() {
          Text($r('app.string.home_loading'))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
            .padding($r('app.float.space_2xl'))
        }
      } else if (this.items.length === 0) {
        ListItem() {
          Text($r('app.string.hl_panel_empty'))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
            .padding($r('app.float.space_2xl'))
        }
      } else {
        ForEach(this.items, (entry: HighlightLibraryItem) => {
          ListItem() {
            Column({ space: $r('app.float.space_xs') }) {
              Row({ space: $r('app.float.space_s') }) {
                Row()
                  .width($r('app.float.feed_dot_size'))
                  .height($r('app.float.feed_dot_size'))
                  .backgroundColor(this.colorOf(entry.highlight.color))
                  .borderRadius($r('app.float.feed_dot_size'))
                Text(entry.articleTitle.length > 0 ? entry.articleTitle : entry.highlight.articleId)
                  .fontSize($r('app.float.font_size_caption'))
                  .fontColor(themePalette.accent())
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .layoutWeight(1)

                // 单条分享：打开统一分享面板（子组件的点击优先于整行的「打开文章」）。
                SymbolGlyph($r('sys.symbol.share'))
                  .fontSize($r('app.float.icon_size_small'))
                  .fontColor([$r('app.color.hm_text_secondary')])
                  .padding($r('app.float.space_xs'))
                  .accessibilityText($r('app.string.action_share'))
                  .onClick(() => {
                    this.openShare(entry);
                  })
              }
              .width('100%')

              Text(entry.highlight.quote)
                .fontSize($r('app.float.font_size_body'))
                .fontColor($r('app.color.hm_text_primary'))
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')

              if (entry.highlight.note.length > 0) {
                Text(entry.highlight.note)
                  .fontSize($r('app.float.font_size_caption'))
                  .fontColor($r('app.color.hm_text_secondary'))
                  .maxLines(2)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }

              if (entry.feedTitle.length > 0) {
                Text(entry.feedTitle)
                  .fontSize($r('app.float.font_size_caption'))
                  .fontColor($r('app.color.hm_text_secondary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .width('100%')
              }
            }
            .width('100%')
            .padding($r('app.float.space_m'))
            .backgroundColor($r('app.color.hm_card_background'))
            .borderRadius($r('app.float.radius_card'))
            .alignItems(HorizontalAlign.Start)
          }
          .margin({ bottom: $r('app.float.space_s') })
          .onClick(() => {
            this.openHighlight(entry);
          })
        }, (entry: HighlightLibraryItem) => entry.highlight.id)
      }

      ListItem() {
        Row().width('100%').height(safeArea.bottomInsetVp)
      }
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .clip(false)
    .cachedCount(3, true)
    .padding({ left: $r('app.float.space_l'), right: $r('app.float.space_l') })
    .backgroundColor($r('app.color.hm_page_transparent'))
  }

  /** 统一分享面板（三处入口复用同一个 ShareSheet）。 */
  @Builder
  SharePanel() {
    ShareSheet({
      ability: this.hostContext(),
      onClose: () => {
        this.showShare = false;
        shareViewModel.close();
      }
    })
  }
}
