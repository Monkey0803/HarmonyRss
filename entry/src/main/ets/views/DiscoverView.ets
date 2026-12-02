import { uiMetrics } from '../model/UiMetrics';
/*
 * DiscoverView.ets — 「发现与推荐」页（NavDestination 内容，纯状态管理 V2）。
 *
 * 能力：
 *   - 本项目维护的精选目录：分类 / 热门榜 / 关键词筛选，在线更新并回退本地目录；
 *   - 相似源推荐：基于已订阅源的主题标签在本地打分，不联网、不上传订阅列表；
 *   - 通过链接添加及目录订阅统一交给宿主的添加面板。
 *
 * 本页负责目录展示、健康检查与事件上报。
 */

import { DiscoverCategory, DiscoverFeed } from '../model/Discover';
import { displayHost, DiscoverSections, DiscoverService } from '../service/DiscoverService';
import { feedViewModel } from '../viewmodel/FeedViewModel';
import { appSettings } from '../model/AppSettings';
import { safeArea } from '../service/SafeAreaController';
import { Toast } from '@monkey0803/toast-kit';
import { Keyboard } from '@monkey0803/keyboard-kit';
import { FeedErrorText } from '../common/utils/FeedErrorText';
import { feedAvatarColor, feedInitial } from '../common/utils/FeedAvatar';
import { discoverCatalogService } from '../service/DiscoverCatalogService';
import { DateUtil } from '../common/utils/DateUtil';
import { common } from '@kit.AbilityKit';
import { themePalette } from '../model/ThemePalette';
import { DiscoverSearchField } from './DiscoverSearchField';
import { AppMenu } from '../common/components/AppMenu';
import { MenuItemSpec, MenuSpec } from '../common/components/MenuSpec';
import { MaterialController } from '../service/MaterialController';
import { discoverHealthService, DiscoverHealthState, DiscoverHealthResult } from '../service/DiscoverHealthService';

/** 页面顶部的分类顺序（all / hot 固定在前）。 */
const CHIP_ORDER: string[] = [
  DiscoverCategory.ALL,
  DiscoverCategory.HOT,
  DiscoverCategory.TECH,
  DiscoverCategory.DESIGN,
  DiscoverCategory.BUSINESS,
  DiscoverCategory.SCIENCE,
  DiscoverCategory.INDIE,
  DiscoverCategory.CN
];

@ComponentV2
export struct DiscoverView {
  @Param scroller: Scroller = new Scroller();

  @Local category: string = DiscoverCategory.ALL;
  @Local keyword: string = '';
  @Event onAddFeedRequest: (text: string) => void = (text: string) => {};
  @Local deleteDialogOpen: boolean = false;

  aboutToAppear(): void {
    this.loadCatalog();
  }

  private loadCatalog(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context !== undefined) {
      discoverCatalogService.open(context);
      discoverHealthService.open(context);
    }
  }

  aboutToDisappear(): void {
    discoverHealthService.stop();
  }

  private confirmHideSource(feed: DiscoverFeed): void {
    if (this.deleteDialogOpen || discoverCatalogService.removing || DiscoverService.isDeleted(feed.feedUrl)) {
      return;
    }
    this.deleteDialogOpen = true;
    const cancelButton: AlertDialogButtonBaseOptions = {
      value: $r('app.string.dialog_cancel'),
      action: (): void => { this.deleteDialogOpen = false; }
    };
    const removeButton: AlertDialogButtonBaseOptions = {
      value: $r('app.string.discover_hide'),
      fontColor: $r('app.color.hm_danger'),
      action: (): void => {
        this.deleteDialogOpen = false;
        this.hideCatalogSource(feed);
      }
    };
    const params: AlertDialogParamWithButtons = {
      title: $r('app.string.discover_hide_title'),
      message: $r('app.string.discover_hide_message', feed.title),
      autoCancel: true,
      cancel: (): void => { this.deleteDialogOpen = false; },
      primaryButton: cancelButton,
      secondaryButton: removeButton
    };
    this.getUIContext().showAlertDialog(MaterialController.dialogParams(params, appSettings.immersiveOn));
  }

  private async hideCatalogSource(feed: DiscoverFeed): Promise<void> {
    if (discoverCatalogService.removing) {
      return;
    }
    discoverHealthService.stop();
    const saved: boolean = await discoverCatalogService.removeSource(feed.feedUrl);
    if (!saved) {
      Toast.show($r('app.string.discover_hide_failed'));
      return;
    }
    Toast.show($r('app.string.discover_hide_success'));
  }

  private async restoreHiddenSources(): Promise<void> {
    const restored: boolean = await discoverCatalogService.restoreHiddenSources();
    Toast.show(restored ? $r('app.string.discover_restore_success') : $r('app.string.discover_restore_failed'));
  }

  @Builder
  SourceMenu(feed: DiscoverFeed) {
    AppMenu(MenuSpec.fromItems([
      new MenuItemSpec('check', $r('app.string.discover_health_validate'), (): void => {
        this.checkSource(feed.feedUrl);
      }).withEnabled(discoverCatalogService.ready && !discoverCatalogService.removing &&
        !discoverHealthService.running && !this.deleteDialogOpen),
      new MenuItemSpec('hide', $r('app.string.discover_hide'), (): void => {
        this.confirmHideSource(feed);
      }).withEnabled(!discoverCatalogService.removing)
    ]))
  }

  @Builder
  CatalogLoading() {
    Text(discoverCatalogService.loadFailed ? $r('app.string.discover_deleted_load_failed') :
      $r('app.string.discover_catalog_loading'))
      .fontSize($r('app.float.font_size_caption'))
      .fontColor($r('app.color.hm_text_secondary'))
      .width('100%')
    if (discoverCatalogService.loadFailed) {
      Button($r('app.string.discover_health_retry'))
        .buttonStyle(ButtonStyleMode.TEXTUAL)
        .onClick(() => { this.loadCatalog(); })
    }
  }

  private checkSource(address: string): void {
    if (!discoverCatalogService.ready || discoverCatalogService.removing || discoverHealthService.running ||
      this.deleteDialogOpen || DiscoverService.isDeleted(address)) {
      return;
    }
    discoverHealthService.start([address]);
  }

  private checkCatalog(): void {
    if (!discoverCatalogService.ready || discoverCatalogService.removing) {
      return;
    }
    const urls: string[] = [];
    this.sections.recommended.forEach((feed: DiscoverFeed): void => { urls.push(feed.feedUrl); });
    this.sections.catalog.forEach((feed: DiscoverFeed): void => { urls.push(feed.feedUrl); });
    discoverHealthService.start(urls);
  }

  private healthText(address: string): ResourceStr {
    const result: DiscoverHealthResult = discoverHealthService.result(address);
    if (result.state === DiscoverHealthState.CHECKING) {
      return $r('app.string.discover_health_checking');
    }
    if (result.state === DiscoverHealthState.AVAILABLE) {
      return $r('app.string.discover_health_available');
    }
    if (result.state === DiscoverHealthState.FAILED) {
      if (result.httpStatus > 0) {
        return $r('app.string.discover_health_http', result.httpStatus);
      }
      return FeedErrorText.of(result.error);
    }
    return $r('app.string.discover_health_unknown');
  }

  @Builder
  HealthControls() {
    Column({ space: $r('app.float.space_xs') }) {
      Row({ space: $r('app.float.space_s') }) {
        Button(discoverHealthService.running ? $r('app.string.discover_health_stop') :
          $r('app.string.discover_health_check'))
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontSize($r('app.float.font_size_caption'))
          .fontColor(themePalette.accent())
          .enabled(discoverCatalogService.ready && !discoverCatalogService.removing)
          .onClick(() => {
            if (discoverHealthService.running) {
              discoverHealthService.stop();
            } else {
              this.checkCatalog();
            }
          })
        if (discoverHealthService.total > 0) {
          Text($r('app.string.discover_health_progress', discoverHealthService.completed,
            discoverHealthService.total))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
        }
      }
      .width('100%')
      Text($r('app.string.discover_health_hint'))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_secondary'))
        .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .padding({ bottom: $r('app.float.space_s') })
  }

  @Builder
  FeedHealth(address: string) {
    if (discoverHealthService.result(address).state === DiscoverHealthState.FAILED) {
      Text($r('app.string.discover_health_failed'))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_danger'))
    }
    Text(this.healthText(address))
      .fontSize($r('app.float.font_size_caption'))
      .fontColor($r('app.color.hm_text_secondary'))
      .width('100%')
    if (discoverHealthService.result(address).checkedAt > 0) {
      Text($r('app.string.discover_health_checked_at',
        new Date(discoverHealthService.result(address).checkedAt).toLocaleTimeString()))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_secondary'))
        .width('100%')
    }
    if (discoverHealthService.result(address).state === DiscoverHealthState.FAILED) {
      Button($r('app.string.discover_health_retry'))
        .buttonStyle(ButtonStyleMode.TEXTUAL)
        .fontSize($r('app.float.font_size_caption'))
        .fontColor(themePalette.accent())
        .enabled(!discoverHealthService.running && !discoverCatalogService.removing)
        .onClick(() => { this.checkSource(address); })
    }
  }

  /** 推荐与目录一次算完，保证同一订阅源不会同时出现在两段里。 */
  @Computed
  get sections(): DiscoverSections {
    const revision: number = discoverCatalogService.revision;
    return discoverCatalogService.ready
      ? DiscoverService.sections(this.category, this.keyword, feedViewModel.feeds, 6)
      : new DiscoverSections([], []);
  }

  private isSubscribed(feedUrl: string): boolean {
    return DiscoverService.isSubscribed(feedUrl, feedViewModel.feeds);
  }

  private categoryLabel(id: string): ResourceStr {
    if (id === DiscoverCategory.HOT) {
      return $r('app.string.discover_cat_hot');
    }
    if (id === DiscoverCategory.TECH) {
      return $r('app.string.discover_cat_tech');
    }
    if (id === DiscoverCategory.DESIGN) {
      return $r('app.string.discover_cat_design');
    }
    if (id === DiscoverCategory.BUSINESS) {
      return $r('app.string.discover_cat_business');
    }
    if (id === DiscoverCategory.SCIENCE) {
      return $r('app.string.discover_cat_science');
    }
    if (id === DiscoverCategory.INDIE) {
      return $r('app.string.discover_cat_indie');
    }
    if (id === DiscoverCategory.CN) {
      return $r('app.string.discover_cat_cn');
    }
    return $r('app.string.discover_category_all');
  }

  /** 目录区块标题：热门 / 精选 / 具体主题。 */
  private sectionTitle(): ResourceStr {
    if (this.category === DiscoverCategory.HOT) {
      return $r('app.string.discover_section_popular');
    }
    if (this.category === DiscoverCategory.ALL) {
      return $r('app.string.discover_section_catalog');
    }
    return this.categoryLabel(this.category);
  }

  /** 目录更新时间存在时才显示副标题；同时读取修订号，目录加载完成后刷新。 */
  private hasCatalogCaption(): boolean {
    const revision: number = discoverCatalogService.revision;
    return discoverCatalogService.updatedAt > 0;
  }

  @Builder
  CategoryChip(id: string) {
    Text(this.categoryLabel(id))
      .fontSize($r('app.float.font_size_caption'))
      .fontWeight(this.category === id ? FontWeight.Medium : FontWeight.Regular)
      .fontColor(this.category === id
        ? themePalette.accent()
        : $r('app.color.hm_text_primary'))
      .height(uiMetrics.chipHeight)
      .padding({
        left: $r('app.float.space_l'),
        right: $r('app.float.space_l')
      })
      .borderRadius($r('app.float.radius_chip'))
      .backgroundColor(this.category === id
        ? $r('app.color.hm_card_background')
        : $r('app.color.hm_page_transparent'))
      .onClick(() => {
        Keyboard.dismiss();
        this.category = id;
      })
  }

  @Builder
  CategoryBar() {
    Stack({ alignContent: Alignment.End }) {
      Scroll() {
        Row({ space: $r('app.float.space_xs') }) {
          ForEach(CHIP_ORDER, (id: string) => {
            this.CategoryChip(id)
          }, (id: string) => id)
        }
        .height('100%')
        .alignItems(VerticalAlign.Center)
        .padding({
          left: $r('app.float.space_xs'),
          right: $r('app.float.space_xs')
        })
      }
      .width('100%')
      .height('100%')
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)

      Row()
        .width($r('app.float.space_3xl'))
        .height('100%')
        .linearGradient({
          angle: 90,
          colors: [[$r('app.color.hm_web_surface_clear'), 0.0],
            [$r('app.color.hm_web_surface'), 1.0]]
        })
        .hitTestBehavior(HitTestMode.None)
    }
    .width('100%')
    .height(uiMetrics.filterHeight)
    .backgroundColor($r('app.color.hm_value_chip_background'))
    .borderRadius(uiMetrics.filterHeight / 2)
    .clip(true)
    .margin({ top: $r('app.float.space_m') })
  }

  @Builder
  AddFeedEntry() {
    Column({ space: $r('app.float.space_xs') }) {
      if (discoverCatalogService.hiddenCount > 0) {
        Button($r('app.string.discover_restore_hidden'))
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontSize($r('app.float.font_size_action'))
          .fontColor(themePalette.accent())
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .enabled(!discoverCatalogService.removing)
          .onClick(() => { this.restoreHiddenSources(); })
      }
      Text($r('app.string.discover_add_prompt'))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_secondary'))
      Button($r('app.string.discover_add_link'))
        .buttonStyle(ButtonStyleMode.TEXTUAL)
        .fontSize($r('app.float.font_size_body'))
        .fontColor(themePalette.accent())
        .enabled(!discoverCatalogService.removing && !this.deleteDialogOpen)
        .onClick(() => {
          Keyboard.dismiss();
          this.onAddFeedRequest('');
        })
    }
    .width('100%')
    .padding({ top: $r('app.float.space_l'), bottom: $r('app.float.space_m') })
  }

  @Builder
  SectionHeader(title: ResourceStr) {
    Text(title)
      .fontSize($r('app.float.font_size_body'))
      .fontWeight(FontWeight.Medium)
      .fontColor($r('app.color.hm_text_primary'))
      .width('100%')
      .margin({
        top: $r('app.float.space_2xl'),
        bottom: $r('app.float.space_s')
      })
  }

  @Builder
  RecommendedHeader() {
    Column({ space: $r('app.float.space_xs') }) {
      Text($r('app.string.discover_section_recommended'))
        .fontSize($r('app.float.font_size_body'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.hm_text_primary'))
        .width('100%')
      Text($r('app.string.discover_recommend_hint'))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_secondary'))
        .width('100%')
        .maxLines(2)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({
      top: $r('app.float.space_2xl'),
      bottom: $r('app.float.space_m')
    })
  }

  @Builder
  CatalogHeader() {
    Column({ space: $r('app.float.space_xs') }) {
      Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row,
        alignItems: uiMetrics.largeFont ? ItemAlign.Start : ItemAlign.Center }) {
        Text(this.sectionTitle())
          .fontSize($r('app.float.font_size_body'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.hm_text_primary'))
          .flexGrow(uiMetrics.largeFont ? 0 : 1)
          .width(uiMetrics.largeFont ? '100%' : 'auto')
        Button(discoverCatalogService.refreshing ? $r('app.string.discover_refreshing') :
          $r('app.string.discover_refresh'))
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontSize($r('app.float.font_size_action'))
          .fontColor(themePalette.accent())
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .enabled(discoverCatalogService.ready && !discoverCatalogService.refreshing)
          .onClick(() => { discoverCatalogService.refresh(true); })
      }
      .width('100%')
      if (discoverCatalogService.updatedAt > 0) {
        Text($r('app.string.discover_catalog_updated',
          DateUtil.format(discoverCatalogService.updatedAt)))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
          .width('100%')
          .maxLines(2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      if (discoverCatalogService.refreshFailed) {
        Text($r('app.string.discover_refresh_failed'))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
          .width('100%')
      }
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
    .margin({
      top: $r('app.float.space_2xl'),
      bottom: $r('app.float.space_m')
    })
  }

  @Builder
  FeedRow(feed: DiscoverFeed, index: number) {
    Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row,
      alignItems: uiMetrics.largeFont ? ItemAlign.Start : ItemAlign.Center }) {
      if (this.category === DiscoverCategory.HOT) {
        Text((index + 1).toString())
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
          .width($r('app.float.space_l'))
          .textAlign(TextAlign.Center)
          .flexShrink(0)
      }

      Text(feedInitial(feed.title))
        .fontSize($r('app.float.font_size_section'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.hm_on_brand'))
        .width($r('app.float.discover_avatar_size'))
        .height($r('app.float.discover_avatar_size'))
        .textAlign(TextAlign.Center)
        .borderRadius($r('app.float.subs_avatar_radius'))
        .backgroundColor(feedAvatarColor(feed.title))
        .flexShrink(0)
        .accessibilityLevel('no')

      Column({ space: $r('app.float.space_xxs') }) {
        Text(feed.title)
          .fontSize($r('app.float.font_size_body'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.hm_text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Row({ space: $r('app.float.space_xs') }) {
          Text(displayHost(feed.siteUrl, feed.feedUrl))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .flexShrink(1)
          if (this.category === DiscoverCategory.ALL || this.category === DiscoverCategory.HOT) {
            Text('·')
              .fontSize($r('app.float.font_size_caption'))
              .fontColor($r('app.color.hm_text_secondary'))
              .flexShrink(0)
            Text(this.categoryLabel(feed.category))
              .fontSize($r('app.float.font_size_caption'))
              .fontColor($r('app.color.hm_text_secondary'))
              .flexShrink(0)
          }
        }
        .width('100%')
        this.FeedHealth(feed.feedUrl)
      }
      .flexGrow(uiMetrics.largeFont ? 0 : 1)
      .flexShrink(1)
      .width(uiMetrics.largeFont ? '100%' : 'auto')
      .alignItems(HorizontalAlign.Start)

      if (this.isSubscribed(feed.feedUrl)) {
        Row({ space: $r('app.float.space_xs') }) {
          SymbolGlyph($r('sys.symbol.checkmark_circle'))
            .fontSize($r('app.float.font_size_section'))
            .fontColor([$r('app.color.hm_text_secondary')])
          Text($r('app.string.discover_subscribed'))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
        }
        .flexShrink(0)
      } else {
        Button($r('app.string.discover_subscribe'))
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize($r('app.float.font_size_action'))
          .fontColor(themePalette.accent())
          .backgroundColor(themePalette.tint())
          .constraintSize({ minHeight: uiMetrics.controlHeight, minWidth: 64 })
          .padding({
            left: $r('app.float.space_m'),
            right: $r('app.float.space_m')
          })
          .enabled(!discoverCatalogService.removing && !this.deleteDialogOpen)
          .flexShrink(0)
          .accessibilityText($r('app.string.discover_subscribe_a11y', feed.title))
          .onClick(() => {
            Keyboard.dismiss();
            this.onAddFeedRequest(feed.feedUrl);
          })
      }
      Button() {
        SymbolGlyph($r('sys.symbol.ellipsis_circle'))
          .fontSize($r('app.float.icon_size'))
          .fontColor([$r('app.color.hm_text_secondary')])
          .accessibilityLevel('no')
      }
      .buttonStyle(ButtonStyleMode.TEXTUAL)
      .width($r('app.float.icon_button_hit_size'))
      .height($r('app.float.icon_button_hit_size'))
      .padding($r('app.float.space_xs'))
      .flexShrink(0)
      .enabled(!discoverCatalogService.removing)
      .accessibilityText($r('app.string.discover_source_more', feed.title))
      .bindMenu(this.SourceMenu(feed), MaterialController.menuOptions({}, appSettings.immersiveOn))
    }
    .width('100%')
    .padding({
      left: $r('app.float.space_l'),
      right: $r('app.float.space_m'),
      top: $r('app.float.space_m'),
      bottom: $r('app.float.space_m')
    })
  }

  @Builder
  RecommendedList() {
    Column() {
      ForEach(this.sections.recommended, (feed: DiscoverFeed, index: number) => {
        this.FeedRow(feed, index)
        if (index < this.sections.recommended.length - 1) {
          Divider()
            .strokeWidth(1)
            .color($r('app.color.hm_divider'))
            .margin({
              left: $r('app.float.space_l'),
              right: $r('app.float.space_l')
            })
        }
      }, (feed: DiscoverFeed) => feed.feedUrl)
    }
    .width('100%')
    .backgroundColor($r('app.color.hm_card_background'))
    .borderRadius($r('app.float.radius_card'))
    .clip(true)
  }

  @Builder
  CatalogList() {
    Column() {
      ForEach(this.sections.catalog, (feed: DiscoverFeed, index: number) => {
        this.FeedRow(feed, index)
        if (index < this.sections.catalog.length - 1) {
          Divider()
            .strokeWidth(1)
            .color($r('app.color.hm_divider'))
            .margin({
              left: $r('app.float.space_l'),
              right: $r('app.float.space_l')
            })
        }
      }, (feed: DiscoverFeed) => feed.feedUrl)
    }
    .width('100%')
    .backgroundColor($r('app.color.hm_card_background'))
    .borderRadius($r('app.float.radius_card'))
    .clip(true)
  }

  @Builder
  EmptyState() {
    Row({ space: $r('app.float.space_s') }) {
      SymbolGlyph($r('sys.symbol.magnifyingglass'))
        .fontSize($r('app.float.icon_size_small'))
        .fontColor([$r('app.color.hm_text_secondary')])
        .flexShrink(0)
      Text($r('app.string.discover_empty'))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_secondary'))
        .layoutWeight(1)
      Button($r('app.string.discover_clear'))
        .buttonStyle(ButtonStyleMode.TEXTUAL)
        .fontSize($r('app.float.font_size_body'))
        .fontColor(themePalette.accent())
        .height(uiMetrics.controlHeight)
        .flexShrink(0)
        .onClick(() => {
          Keyboard.dismiss();
          this.keyword = '';
          this.category = DiscoverCategory.ALL;
        })
    }
    .width('100%')
    .padding({
      left: $r('app.float.space_l'),
      right: $r('app.float.space_l'),
      top: $r('app.float.space_m'),
      bottom: $r('app.float.space_m')
    })
    .backgroundColor($r('app.color.hm_card_background'))
    .borderRadius($r('app.float.radius_card'))
    .alignItems(VerticalAlign.Center)
  }

  build() {
    Scroll(this.scroller) {
      Column() {
        Row().width('100%').height(safeArea.contentTopInsetVp)

        Text($r('app.string.discover_desc'))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
          .width('100%')
          .padding({
            top: $r('app.float.space_s'),
            bottom: $r('app.float.space_m')
          })

        DiscoverSearchField({ keyword: this.keyword, onKeyword: (value: string) => { this.keyword = value; } })
        this.CategoryBar()
        this.HealthControls()

        if (this.sections.recommended.length > 0) {
          this.RecommendedHeader()
          this.RecommendedList()
        }

        this.CatalogHeader()
        if (!discoverCatalogService.ready) {
          this.CatalogLoading()
        } else if (this.sections.catalog.length === 0) {
          this.EmptyState()
        } else {
          this.CatalogList()
        }

        this.AddFeedEntry()

        Blank().height(safeArea.contentBottomInsetVp + 24)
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
    .backgroundColor($r('app.color.hm_page_transparent'))

  }
}
