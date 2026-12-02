import { uiMetrics } from '../model/UiMetrics';
/*
 * SearchView.ets — 全局全文检索页（纯展示 + 事件上报）。
 *
 * 输入框 + 历史 chips + 状态 chips + 结果列表（标题 / 来源 / 时间 / 命中片段）+ 触底续页。
 * 命中词在片段中用 Span 强调；点击结果打开文章并定位到正文首个命中（见 FeedViewModel.openSearchHit）。
 */

import { common } from '@kit.AbilityKit';
import { SearchHit, SearchState } from '../model/Search';
import { searchViewModel } from '../viewmodel/SearchViewModel';
import { smartFolderViewModel } from '../viewmodel/SmartFolderViewModel';
import { SmartFolder } from '../model/Tag';
import { SmartFolderError, validateSmartFolder } from '../service/SmartFolderStore';
import { DateUtil } from '../common/utils/DateUtil';
import { safeArea } from '../service/SafeAreaController';
import { RouterConstants } from '../common/constants/RouterConstants';
import { Toast } from '@monkey0803/toast-kit';
import { AppSheet } from '../common/components/AppSheet';
import { SHEET_SAVE_FOLDER_HEIGHT } from '../common/components/SheetDetents';
import { FilterCapsule } from './FilterCapsule';
import { themePalette } from '../model/ThemePalette';
import { ClearInputButton } from '../common/components/ClearInputButton';
import { SnippetText } from './SearchSnippetText';

@ComponentV2
export struct SearchView {
  @Param navPathStack: NavPathStack = new NavPathStack();
  @Param scroller: Scroller = new Scroller();
  /** 输入框草稿（受控）。 */
  @Local draft: string = '';
  /** 打开命中在途（避免连点重复 push）。 */
  @Local opening: boolean = false;
  /** 「保存为智能文件夹」面板显隐与名称草稿。 */
  @Local showSaveSheet: boolean = false;
  @Local folderName: string = '';
  @Local saveError: string = SmartFolderError.NONE;

  async aboutToAppear(): Promise<void> {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context !== undefined) {
      try {
        await searchViewModel.init(context);
      } catch (err) {
        // 偏好库打不开时检索仍可用（历史为空），不因初始化失败挡住 pendingQuery 的执行。
      }
    }
    // 智能文件夹跳转过来：取出待执行查询（读后即清空），填进输入框并自动提交。
    const pending: string = searchViewModel.takePendingQuery();
    if (pending.length > 0) {
      this.draft = pending;
      this.submit(pending);
      return;
    }
    if (searchViewModel.raw.length > 0) {
      this.draft = searchViewModel.raw;
    }
  }

  /** 校验失败原因 → 界面文案。 */
  private saveErrorText(): ResourceStr {
    if (this.saveError === SmartFolderError.NAME_EMPTY || this.saveError === SmartFolderError.NAME_TOO_LONG) {
      return $r('app.string.smart_folder_name_invalid');
    }
    if (this.saveError === SmartFolderError.QUERY_TOO_LONG) {
      return $r('app.string.smart_folder_query_too_long');
    }
    if (this.saveError === SmartFolderError.LIMIT_REACHED) {
      return $r('app.string.smart_folder_limit_reached');
    }
    return $r('app.string.smart_folder_query_empty');
  }

  /** 打开保存面板：查询为空先提示，不弹面板。 */
  private openSaveSheet(): void {
    if (searchViewModel.currentRaw().length === 0) {
      Toast.show($r('app.string.smart_folder_query_empty'));
      return;
    }
    this.folderName = '';
    this.saveError = SmartFolderError.NONE;
    this.showSaveSheet = true;
  }

  /** 保存当前查询为智能文件夹（校验名称 / 查询 / 数量上限，失败给具体提示）。 */
  private async saveFolder(): Promise<void> {
    const query: string = searchViewModel.currentRaw();
    const error: string = validateSmartFolder(this.folderName, query,
      smartFolderViewModel.folders.length, true);
    if (error !== SmartFolderError.NONE) {
      this.saveError = error;
      return;
    }
    const created: SmartFolder | undefined = await smartFolderViewModel.create(this.folderName, query);
    if (created === undefined) {
      this.saveError = smartFolderViewModel.lastError;
      return;
    }
    this.showSaveSheet = false;
    Toast.show($r('app.string.smart_folder_saved'));
  }

  /** 保存面板内容（宿主为统一 AppSheet）。 */
  @Builder
  SaveFolderSheet() {
    Scroll() {
      Column({ space: $r('app.float.space_l') }) {
        Text($r('app.string.smart_folder_save_current'))
          .fontSize($r('app.float.font_size_title'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.hm_text_primary'))
          .width('100%')

        Text(searchViewModel.currentRaw())
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
          .maxLines(3)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
          .padding($r('app.float.space_m'))
          .backgroundColor($r('app.color.hm_value_chip_background'))
          .borderRadius($r('app.float.radius_menu_item'))

        Stack({ alignContent: Alignment.End }) {
          TextInput({ text: this.folderName, placeholder: $r('app.string.smart_folder_name_hint') })
            .type(InputType.Normal)
            .fontSize($r('app.float.font_size_body'))
            .width('100%')
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .padding({ left: $r('app.float.input_clear_text_inset'), right: $r('app.float.input_clear_inset') })
            .onChange((value: string) => {
              this.folderName = value;
              this.saveError = SmartFolderError.NONE;
            })
          ClearInputButton({
            visible: this.folderName.length > 0,
            onClear: () => {
              this.folderName = '';
              this.saveError = SmartFolderError.NONE;
            }
          })
        }
        .width('100%')

        if (this.saveError !== SmartFolderError.NONE) {
          Text(this.saveErrorText())
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_danger'))
            .width('100%')
        }

        Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row }) {
          if (!uiMetrics.largeFont) {
            Blank()
          }
          Button($r('app.string.dialog_cancel'))
            .width(uiMetrics.largeFont ? '100%' : undefined)
            .margin({ bottom: uiMetrics.largeFont ? $r('app.float.space_s') : 0 })
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .buttonStyle(ButtonStyleMode.TEXTUAL)
            .fontSize($r('app.float.font_size_action'))
            .fontColor($r('app.color.hm_text_secondary'))
            .onClick(() => {
              this.showSaveSheet = false;
            })
          Button($r('app.string.dialog_save'))
            .width(uiMetrics.largeFont ? '100%' : undefined)
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .buttonStyle(ButtonStyleMode.NORMAL)
            .fontSize($r('app.float.font_size_body'))
            .fontColor($r('app.color.hm_on_brand'))
            .backgroundColor(themePalette.fill())
            .onClick(() => {
              this.saveFolder();
            })
        }
        .width('100%')
      }
      .width('100%')
      .padding($r('app.float.space_l'))
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
  }

  private submit(text: string): void {
    this.draft = text;
    if (text.trim().length === 0) {
      searchViewModel.clearResults();
      return;
    }
    searchViewModel.submit(text);
  }

  private async openHit(hit: SearchHit): Promise<void> {
    if (this.opening) {
      return;
    }
    this.opening = true;
    try {
      const ok: boolean = await searchViewModel.openHit(hit);
      if (ok) {
        this.navPathStack.pushPath(new NavPathInfo(RouterConstants.PAGE_ARTICLE, ''));
      }
    } finally {
      this.opening = false;
    }
  }

  /** 状态筛选的定义：值 + 文案（顺序一致，直接交给 FilterCapsule）。 */
  private stateOptions(): string[] {
    return [SearchState.ALL, SearchState.UNREAD, SearchState.STARRED, SearchState.SAVED];
  }

  private stateLabels(): ResourceStr[] {
    return [
      $r('app.string.search_filter_all'),
      $r('app.string.search_filter_unread'),
      $r('app.string.search_filter_starred'),
      $r('app.string.search_filter_saved')
    ];
  }

  @Builder
  SearchHeader() {
    Column({ space: $r('app.float.space_s') }) {
      Row({ space: $r('app.float.space_s') }) {
        Stack({ alignContent: Alignment.End }) {
          TextInput({ text: this.draft, placeholder: $r('app.string.search_hint') })
            .type(InputType.Normal)
            .fontSize($r('app.float.font_size_body'))
            .width('100%')
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .padding({ left: $r('app.float.input_clear_text_inset'), right: $r('app.float.input_clear_inset') })
            .enterKeyType(EnterKeyType.Search)
            .onChange((value: string) => {
              this.draft = value;
              if (value.trim().length === 0) {
                searchViewModel.clearResults();
              }
            })
            .onSubmit((enterKey: EnterKeyType) => {
              this.submit(this.draft);
            })
          ClearInputButton({
            visible: this.draft.length > 0,
            onClear: () => {
              this.draft = '';
              searchViewModel.clearResults();
            }
          })
        }
        .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize($r('app.float.icon_size'))
          .fontColor([themePalette.accent()])
          .width($r('app.float.icon_button_hit_size'))
          .height($r('app.float.icon_button_hit_size'))
          .accessibilityText($r('app.string.search_hint'))
          .onClick(() => {
            this.submit(this.draft);
          })
      }
      .width('100%')

      Text($r('app.string.search_syntax_hint'))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_secondary'))
        .width('100%')

      if (!searchViewModel.indexed) {
        Text($r('app.string.search_index_fallback'))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
          .width('100%')
      }

      if (searchViewModel.history.length > 0) {
        Row() {
          Text($r('app.string.search_history'))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
          Blank()
          Text($r('app.string.search_clear_history'))
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .fontSize($r('app.float.font_size_action'))
            .fontColor(themePalette.accent())
            .onClick(() => {
              searchViewModel.clearHistory();
            })
        }
        .width('100%')

        Flex({ wrap: FlexWrap.Wrap }) {
          ForEach(searchViewModel.history, (item: string) => {
            Text(item)
              .fontSize($r('app.float.font_size_caption'))
              .fontColor($r('app.color.hm_text_primary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .padding({
                left: $r('app.float.space_m'),
                right: $r('app.float.space_m'),
                top: $r('app.float.space_xs'),
                bottom: $r('app.float.space_xs')
              })
              .margin({ right: $r('app.float.space_s'), bottom: $r('app.float.space_s') })
              .backgroundColor($r('app.color.hm_value_chip_background'))
              .borderRadius($r('app.float.radius_chip'))
              .onClick(() => {
                this.submit(item);
              })
          }, (item: string) => item)
        }
        .width('100%')
      }

      Row({ space: $r('app.float.space_s') }) {
        // 与阅读页标题栏同一个筛选胶囊（views/FilterCapsule.ets），这里用内容区平底色样式
        Row() {
          FilterCapsule({
            options: this.stateOptions(),
            labels: this.stateLabels(),
            active: searchViewModel.activeState,
            onTitleBar: false,
            onSelect: (value: string) => {
              searchViewModel.setState(value);
            }
          })
        }
        .layoutWeight(1)

        if (searchViewModel.total > 0) {
          Text($r('app.string.search_result_count', searchViewModel.total))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
            .maxLines(1)
            .flexShrink(0)
        }
      }
      .width('100%')

      // 结果区入口：把当前查询存成智能文件夹（不改变搜索历史行为）。
      if (searchViewModel.currentRaw().length > 0) {
        Row({ space: $r('app.float.space_xs') }) {
          SymbolGlyph($r('sys.symbol.folder_fill'))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor([themePalette.accent()])
          Text($r('app.string.smart_folder_save_current'))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor(themePalette.accent())
        }
        .width('100%')
        .constraintSize({ minHeight: uiMetrics.controlHeight })
        .padding({ top: $r('app.float.space_xs'), bottom: $r('app.float.space_xs') })
        .onClick(() => {
          this.openSaveSheet();
        })
      }
    }
    .width('100%')
    .padding($r('app.float.space_m'))
    .backgroundColor($r('app.color.hm_card_background'))
    .borderRadius($r('app.float.radius_card'))
  }

  /** 一条结果：标题 + 来源/时间 + 命中片段。 */
  @Builder
  HitRow(hit: SearchHit) {
    Column({ space: $r('app.float.space_xs') }) {
      Text(hit.title.length > 0 ? hit.title : hit.snippet)
        .fontSize($r('app.float.font_size_body'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.hm_text_primary'))
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      Row({ space: $r('app.float.space_s') }) {
        Text(hit.feedTitle)
          .fontSize($r('app.float.font_size_caption'))
          .fontColor(themePalette.accent())
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        if (hit.publishedAt > 0) {
          Text(DateUtil.format(hit.publishedAt))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
        }
        if (hit.starred) {
          SymbolGlyph($r('sys.symbol.star_fill'))
            .fontSize($r('app.float.icon_size_tiny'))
            .fontColor([themePalette.accent()])
        }
      }
      .width('100%')

      if (hit.snippet.length > 0) {
        SnippetText({ text: hit.snippet, term: searchViewModel.currentTerm })
      }
    }
    .width('100%')
    .padding($r('app.float.space_m'))
    .margin({ bottom: $r('app.float.space_s') })
    .backgroundColor($r('app.color.hm_card_background'))
    .borderRadius($r('app.float.radius_card'))
    .alignItems(HorizontalAlign.Start)
    .onClick(() => {
      this.openHit(hit);
    })
  }

  /** 空态：未输入 / 无结果 / 失败。 */
  @Builder
  EmptyState() {
    Column({ space: $r('app.float.space_s') }) {
      if (searchViewModel.failed) {
        Text($r('app.string.search_error'))
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_danger'))
      } else if (searchViewModel.searching) {
        Text($r('app.string.search_searching'))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
      } else if (searchViewModel.showEmpty()) {
        Text($r('app.string.search_no_result'))
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_text_secondary'))
      } else if (searchViewModel.showHint()) {
        Text($r('app.string.search_empty'))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
          .textAlign(TextAlign.Center)
      }
    }
    .width('100%')
    .padding({ top: $r('app.float.space_2xl'), bottom: $r('app.float.space_2xl') })
    .alignItems(HorizontalAlign.Center)
  }

  build() {
    Stack() {
      this.SearchBody()

      // 保存到文件夹：短面板保持原 360vp 首挡，仍可向上扩展。
      AppSheet({
        visible: this.showSaveSheet,
        initialSize: SHEET_SAVE_FOLDER_HEIGHT,
        onDismiss: () => {
          this.showSaveSheet = false;
        }
      }) {
        this.SaveFolderSheet()
      }
    }
    .width('100%')
    .height('100%')
  }

  /** 搜索主体：原先的 build 内容（半模态宿主独立在同级 Stack）。 */
  @Builder
  SearchBody() {
    Scroll(this.scroller) {
      Column() {
        Row().width('100%').height(safeArea.contentTopInsetVp)

        this.SearchHeader()

        Column() {
          if (searchViewModel.hits.length === 0) {
            this.EmptyState()
          } else {
            ForEach(searchViewModel.hits, (hit: SearchHit) => {
              this.HitRow(hit)
            }, (hit: SearchHit) => hit.articleId)

            if (searchViewModel.hasMore) {
              Text(searchViewModel.searching
                ? $r('app.string.search_searching')
                : $r('app.string.list_load_more'))
                .fontSize($r('app.float.font_size_caption'))
                .fontColor($r('app.color.hm_text_secondary'))
                .width('100%')
                .textAlign(TextAlign.Center)
                .padding($r('app.float.space_l'))
            }
          }
        }
        .width('100%')
        .margin({ top: $r('app.float.space_m') })

        Blank().height(safeArea.contentBottomInsetVp)
      }
      .width('100%')
      .padding({ left: $r('app.float.space_l'), right: $r('app.float.space_l') })
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    // Scroll 默认会把「内容比视口短」的内容整体居中，首屏顶部会多出一条空白；固定从顶部排。
    .align(Alignment.TopStart)
    .clip(false)
    // 触底续页
    .onReachEnd(() => {
      searchViewModel.loadMore();
    })
    .backgroundColor($r('app.color.hm_page_transparent'))
  }
}
