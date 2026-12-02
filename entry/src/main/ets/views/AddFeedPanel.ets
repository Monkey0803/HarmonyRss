import { LengthMetrics } from '@kit.ArkUI';
import { uiMetrics } from '../model/UiMetrics';
/*
 * AddFeedPanel.ets — 「添加订阅源」可复用面板（纯状态管理 V2）。
 *
 * 复用：全局添加面板（含发现页入口）和系统分享页。内部承载两阶段交互：
 *   阶段一 输入：多行地址 + 粘贴 / 添加按钮；
 *   阶段二 预览：可改标题、选分组、看条数与最新几条，确认后才落库。
 * 单地址走「输入 → 预览 → 确认」，多地址先展示列表、确认后批量添加（共享同一分组）。
 */

import { FeedPreview, PreviewItem, BatchResult, BatchFeedItem } from '../model/FeedPreview';
import { BatchFeedImportService } from '../service/BatchFeedImportService';
import { feedViewModel } from '../viewmodel/FeedViewModel';
import { FeedError } from '../common/constants/RssConstants';
import { FeedErrorText } from '../common/utils/FeedErrorText';
import { Toast } from '@monkey0803/toast-kit';
import { UrlText } from '../common/utils/UrlText';
import { DateUtil } from '../common/utils/DateUtil';
import { clipboardService } from '../service/ClipboardService';
import { MaterialController } from '../service/MaterialController';
import { appSettings } from '../model/AppSettings';
import { AppMenu } from '../common/components/AppMenu';
import { MenuItemSpec, MenuSectionSpec, MenuSpec } from '../common/components/MenuSpec';
import { themePalette } from '../model/ThemePalette';
import { ClearInputButton } from '../common/components/ClearInputButton';
import { FeedPreviewItems } from './FeedPreviewItems';
import { DEFAULT_RSSHUB_BASE, normalizeRssHubBase, RssHubKind, RssHubRoutes, RssHubSuggestion } from '../service/RssHubRoutes';
import { settingsStore } from '../service/SettingsStore';
import { Keyboard } from '@monkey0803/keyboard-kit';

@ComponentV2
export struct AddFeedPanel {
  /** 面板标题（默认「添加订阅源」；分享入口可传「添加到 RSS」）。 */
  @Param panelTitle: ResourceStr = $r('app.string.home_add_feed_title');
  /**
   * 是否在面板内画标题。
   * 订阅源页把标题上移成小节标题（与设置页同一套层级），这里传 false；
   * 分享页 / 底部面板保持默认 true，标题仍在面板内。
   */
  @Param showTitle: boolean = true;
  /** 是否在标题行右侧画关闭按钮（底部面板用；页面内嵌时不画）。 */
  @Param showClose: boolean = false;
  /** 关闭回调：由宿主收回弹层（如收起底部面板）。 */
  @Event onClose: () => void = () => {
  };
  /** 分享页或发现目录传入的初始地址；仅预填，不自动提交。 */
  @Param initialText: string = '';
  /** 成功添加一项 / 一批后回调，宿主据此关闭面板或刷新。 */
  @Event onSubmitResult: (added: boolean) => void = () => {
  };

  @Local advancedOpen: boolean = false;
  @Local rsshubBase: string = DEFAULT_RSSHUB_BASE;
  @Local suggestions: RssHubSuggestion[] = [];
  @Local routeCheckingUrl: string = '';
  @Local batchUrls: string[] = [];
  @Local batchItems: BatchFeedItem[] = [];
  private batchImport: BatchFeedImportService = new BatchFeedImportService(
    (url: string): Promise<FeedPreview[]> => feedViewModel.previewFeeds(url),
    (preview: FeedPreview, group: string): Promise<boolean> => feedViewModel.commitFeed(preview, '', group),
    (): FeedError => feedViewModel.errorCode);
  @Local lookupError: FeedError = FeedError.NONE;
  @Local previewViaRssHub: boolean = false;
  private rsshubPreviewUrls: string[] = [];
  private active: boolean = false;
  @Local inputText: string = '';
  @Local submitting: boolean = false;
  /** 是否有待确认的预览（阶段二）。 */
  @Local hasPreview: boolean = false;
  /** 预览展示用的扁平常量（避免观察整棵 ParsedFeed）。 */
  @Local previewUrl: string = '';
  @Local previewCount: number = 0;
  @Local previewItems: PreviewItem[] = [];
  @Local previewDuplicate: string = '';
  @Local previewChoices: FeedPreview[] = [];
  /** 可编辑的标题草稿 / 分组草稿。 */
  @Local draftTitle: string = '';
  @Local draftGroup: string = '';
  /** 是否正在新建分组（就地输入）。 */
  @Local groupEdit: boolean = false;
  @Local draftNewGroup: string = '';
  /** 待确认的预览对象（普通字段，不参与观察；确认落库时复用其已解析结果）。 */
  private pending: FeedPreview | undefined = undefined;
  private previewRequest: number = 0;

  aboutToAppear(): void {
    this.active = true;
    this.rsshubBase = normalizeRssHubBase(appSettings.rsshubBase);
    if (this.initialText.length > 0) {
      this.inputText = this.initialText;
    }
  }

  aboutToDisappear(): void {
    this.persistBase();
    this.active = false;
    this.previewRequest += 1;
  }

  private persistBase(): void {
    const base: string = normalizeRssHubBase(this.rsshubBase);
    this.rsshubBase = base;
    if (appSettings.rsshubBase !== base) {
      appSettings.rsshubBase = base;
      settingsStore.save();
    }
  }

  private changeInput(text: string): void {
    this.previewRequest += 1;
    this.inputText = text;
    this.suggestions = [];
    this.lookupError = FeedError.NONE;
  }

  /** 仅由系统粘贴安全控件授权后调用；不启动抓取或导入。 */
  private async fillFromClipboard(): Promise<void> {
    const request: number = this.previewRequest;
    const text: string = await clipboardService.readText();
    if (!this.active || request !== this.previewRequest || this.submitting) {
      return;
    }
    const urls: string[] = UrlText.extractUrls(text);
    if (urls.length > 0) {
      this.changeInput(urls.join('\n'));
    } else {
      Toast.show($r('app.string.err_empty_url'));
    }
  }

  private async submit(): Promise<void> {
    if (this.submitting) {
      return;
    }
    Keyboard.dismiss();
    const urls: string[] = UrlText.splitUrlLines(this.inputText);
    if (urls.length === 0) {
      this.lookupError = FeedError.EMPTY_URL;
      return;
    }
    this.lookupError = FeedError.NONE;
    if (urls.length > 1) {
      this.batchUrls = urls;
      this.batchItems = urls.map((url: string): BatchFeedItem => new BatchFeedItem(url));
      this.suggestions = [];
      this.submitting = true;
      const request: number = ++this.previewRequest;
      try {
        for (let i = 0; i < this.batchItems.length && this.active && request === this.previewRequest; i += 1) {
          await this.batchImport.inspect(this.batchItems[i], (): boolean =>
            this.active && request === this.previewRequest);
        }
      } finally {
        if (request === this.previewRequest) {
          this.submitting = false;
        }
      }
      return;
    }
    this.persistBase();
    this.suggestions = RssHubRoutes.suggest(urls[0], this.rsshubBase);
    this.rsshubPreviewUrls = [];
    this.submitting = true;
    const request: number = ++this.previewRequest;
    const choices: FeedPreview[] = await feedViewModel.previewFeeds(urls[0]);
    if (!this.active || request !== this.previewRequest) {
      return;
    }
    this.submitting = false;
    this.lookupError = choices.length === 0 ? feedViewModel.errorCode : FeedError.NONE;
    if (choices.length > 0) {
      this.previewChoices = choices;
      this.selectPreview(choices[0]);
    }
  }

  /** 路由仅为候选；通过真实抓取后才可进入确认步骤。 */
  private async inspectRoute(suggestion: RssHubSuggestion): Promise<void> {
    if (this.submitting) {
      return;
    }
    Keyboard.dismiss();
    this.submitting = true;
    this.routeCheckingUrl = suggestion.url;
    this.lookupError = FeedError.NONE;
    const request: number = ++this.previewRequest;
    const choices: FeedPreview[] = await feedViewModel.previewFeeds(suggestion.url);
    if (!this.active || request !== this.previewRequest) {
      return;
    }
    this.submitting = false;
    this.routeCheckingUrl = '';
    if (choices.length === 0) {
      this.lookupError = feedViewModel.errorCode;
      return;
    }
    const combined: FeedPreview[] = this.previewChoices.slice();
    for (let i: number = 0; i < choices.length; i += 1) {
      const choice: FeedPreview = choices[i];
      this.rsshubPreviewUrls.push(choice.resolvedUrl);
      if (!combined.some((existing: FeedPreview): boolean => existing.resolvedUrl === choice.resolvedUrl)) {
        combined.push(choice);
      }
    }
    this.previewChoices = combined;
    this.selectPreview(choices[0]);
  }

  private batchHasSelection(): boolean {
    const ready: BatchFeedItem[] = this.batchItems.filter((item: BatchFeedItem): boolean => item.status === 'ready');
    return ready.length > 0 && ready.every((item: BatchFeedItem): boolean => item.selectedUrl.length > 0);
  }

  private async confirmBatch(): Promise<void> {
    if (this.submitting || !this.batchHasSelection()) {
      return;
    }
    this.submitting = true;
    const request: number = ++this.previewRequest;
    const result: BatchResult = await this.batchImport.commitSelected(this.batchItems, this.draftGroup,
      (): boolean => this.active && request === this.previewRequest);
    if (!this.active || request !== this.previewRequest) {
      return;
    }
    this.submitting = false;
    Toast.show($r('app.string.subs_batch_result', result.added, result.duplicate, result.failed));
    if (this.batchItems.every((item: BatchFeedItem): boolean =>
      item.status === 'added' || item.status === 'duplicate')) {
      const added: boolean = this.batchItems.some((item: BatchFeedItem): boolean => item.status === 'added');
      this.reset();
      this.onSubmitResult(added);
    }
  }

  private async retryBatchItem(item: BatchFeedItem): Promise<void> {
    if (this.submitting) {
      return;
    }
    this.submitting = true;
    const request: number = ++this.previewRequest;
    try {
      await this.batchImport.inspect(item, (): boolean => this.active && request === this.previewRequest);
    } finally {
      if (request === this.previewRequest) {
        this.submitting = false;
      }
    }
  }

  private selectPreview(preview: FeedPreview): void {
    this.pending = preview;
    this.previewViaRssHub = this.rsshubPreviewUrls.indexOf(preview.resolvedUrl) >= 0;
    this.hasPreview = true;
    this.draftTitle = preview.title;
    this.previewUrl = preview.resolvedUrl;
    this.previewCount = preview.itemCount;
    this.previewItems = preview.latest;
    this.previewDuplicate = preview.duplicateSiteTitle;
  }

  private async confirm(): Promise<void> {
    const preview: FeedPreview | undefined = this.pending;
    if (preview === undefined || this.submitting) {
      return;
    }
    this.submitting = true;
    const request: number = ++this.previewRequest;
    const ok: boolean = await feedViewModel.commitFeed(preview, this.draftTitle, this.draftGroup);
    if (!this.active || request !== this.previewRequest) {
      return;
    }
    this.submitting = false;
    this.lookupError = ok ? FeedError.NONE : feedViewModel.errorCode;
    if (ok) {
      this.reset();
      this.onSubmitResult(true);
    }
  }

  private cancelPreview(): void {
    this.previewRequest += 1;
    this.submitting = false;
    this.pending = undefined;
    this.batchUrls = [];
    this.batchItems = [];
    this.suggestions = [];
    this.rsshubPreviewUrls = [];
    this.previewViaRssHub = false;
    this.lookupError = FeedError.NONE;
    this.hasPreview = false;
    this.previewItems = [];
    this.previewChoices = [];
    this.groupEdit = false;
    this.draftNewGroup = '';
  }

  private reset(): void {
    this.previewRequest += 1;
    this.submitting = false;
    this.inputText = '';
    this.pending = undefined;
    this.batchUrls = [];
    this.batchItems = [];
    this.suggestions = [];
    this.rsshubPreviewUrls = [];
    this.previewViaRssHub = false;
    this.lookupError = FeedError.NONE;
    this.hasPreview = false;
    this.previewItems = [];
    this.previewChoices = [];
    this.previewUrl = '';
    this.previewCount = 0;
    this.previewDuplicate = '';
    this.draftTitle = '';
    this.draftGroup = '';
    this.groupEdit = false;
    this.draftNewGroup = '';
  }

  /** 分组显示文案：草稿为空时显示「未分组」。 */
  private groupLabel(): ResourceStr {
    return this.draftGroup.length > 0 ? this.draftGroup : $r('app.string.group_ungrouped');
  }

  /**
   * 分组菜单：两个分区（分区头都是空，靠菜单分组分隔线区分）——
   * 分区 1「未分组 + 已有分组」，分区 2「新建分组」。
   */
  private rssHubKindLabel(kind: string): ResourceStr {
    if (kind === RssHubKind.GITHUB_COMMITS) {
      return $r('app.string.discover_rsshub_kind_commits');
    }
    if (kind === RssHubKind.GITHUB_RELEASES) {
      return $r('app.string.discover_rsshub_kind_releases');
    }
    if (kind === RssHubKind.GITHUB_ISSUES) {
      return $r('app.string.discover_rsshub_kind_issues');
    }
    if (kind === RssHubKind.BILIBILI_VIDEO) {
      return $r('app.string.discover_rsshub_kind_video');
    }
    if (kind === RssHubKind.BILIBILI_USER) {
      return $r('app.string.discover_rsshub_kind_user_video');
    }
    if (kind === RssHubKind.YOUTUBE_CHANNEL) {
      return $r('app.string.discover_rsshub_kind_channel');
    }
    if (kind === RssHubKind.YOUTUBE_USER) {
      return $r('app.string.discover_rsshub_kind_user');
    }
    if (kind === RssHubKind.TWITTER_USER) {
      return $r('app.string.discover_rsshub_kind_timeline');
    }
    if (kind === RssHubKind.WEIBO_USER) {
      return $r('app.string.discover_rsshub_kind_timeline');
    }
    if (kind === RssHubKind.ZHIHU_USER) {
      return $r('app.string.discover_rsshub_kind_activity');
    }
    if (kind === RssHubKind.JIANSHU_USER) {
      return $r('app.string.discover_rsshub_kind_articles');
    }
    if (kind === RssHubKind.INSTAGRAM_USER) {
      return $r('app.string.discover_rsshub_kind_posts');
    }
    if (kind === RssHubKind.DOUYIN_USER) {
      return $r('app.string.discover_rsshub_kind_video');
    }
    if (kind === RssHubKind.MEDIUM_USER) {
      return $r('app.string.discover_rsshub_kind_articles');
    }
    return $r('app.string.discover_rsshub_kind_route');
  }

  @Builder
  GroupMenu() {
    AppMenu(this.groupMenuSpec());
  }

  /**
   * 菜单规格：当前草稿分组对应的项标选中。
   * 动态分组项的 id 必须加 'group:' 前缀，否则会与『未分组』/『新建分组』的固定 id 撞键。
   */
  private groupMenuSpec(): MenuSpec {
    const groupItems: MenuItemSpec[] = [
      new MenuItemSpec('ungrouped', $r('app.string.group_ungrouped'), (): void => {
        this.draftGroup = '';
      })
    ];
    if (this.draftGroup.length === 0) {
      groupItems[0].markSelected();
    }
    feedViewModel.groupNames().forEach((name: string) => {
      const item: MenuItemSpec = new MenuItemSpec('group:' + name, name, (): void => {
        this.draftGroup = name;
      });
      if (name === this.draftGroup) {
        item.markSelected();
      }
      groupItems.push(item);
    });
    const createItems: MenuItemSpec[] = [
      new MenuItemSpec('group_new', $r('app.string.group_new'), (): void => {
        this.groupEdit = true;
      })
    ];
    return MenuSpec.fromSections([
      new MenuSectionSpec(groupItems),
      new MenuSectionSpec(createItems)
    ]);
  }

  /** 分组选择器：默认显示当前分组（点开菜单），或就地新建分组。 */
  @Builder
  GroupPicker() {
    if (this.groupEdit) {
      Row({ space: $r('app.float.space_s') }) {
        Stack({ alignContent: Alignment.End }) {
          TextInput({ text: this.draftNewGroup, placeholder: $r('app.string.group_hint') })
            .type(InputType.Normal)
            .fontSize($r('app.float.font_size_body'))
            .width('100%')
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .padding({ left: $r('app.float.input_clear_text_inset'), right: $r('app.float.input_clear_inset') })
            .onChange((value: string) => {
              this.draftNewGroup = value;
            })
          ClearInputButton({
            visible: this.draftNewGroup.length > 0,
            onClear: () => {
              this.draftNewGroup = '';
            }
          })
        }
        .layoutWeight(1)
        Button($r('app.string.dialog_save'))
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_on_brand'))
          .backgroundColor(themePalette.fill())
          .onClick(() => {
            const name: string = this.draftNewGroup.trim();
            if (name.length > 0) {
              this.draftGroup = name;
            }
            this.groupEdit = false;
            this.draftNewGroup = '';
          })
      }
      .width('100%')
    } else {
      Row({ space: $r('app.float.space_xs') }) {
        SymbolGlyph($r('sys.symbol.folder'))
          .fontSize($r('app.float.icon_size_small'))
          .fontColor([themePalette.accent()])
        Text(this.groupLabel())
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_text_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
        // 明确「可展开」：与设置页取值胶囊同一个视觉语言。
        SymbolGlyph($r('sys.symbol.arrowtriangle_down_fill'))
          .fontSize($r('app.float.icon_size_tiny'))
          .fontColor([$r('app.color.hm_text_primary')])
          .flexShrink(0)
      }
      .height($r('app.float.value_chip_height'))
      .padding({ left: $r('app.float.space_m'), right: $r('app.float.space_m') })
      // 原来用卡片底色，和白卡片同色 → 看起来只是普通文字，点不到。
      .backgroundColor($r('app.color.hm_value_chip_background'))
      .borderRadius($r('app.float.radius_chip'))
      .bindMenu(this.GroupMenu(), MaterialController.menuOptions({}, appSettings.immersiveOn))
    }
  }

  @Builder
  InputPhase() {
    Column({ space: $r('app.float.space_s') }) {
      TextArea({ text: this.inputText, placeholder: $r('app.string.subs_link_hint') })
        .fontSize($r('app.float.font_size_body'))
        // 进入页面时输入框会被默认焦点命中，但不要因此直接弹起软键盘（仅点击时才弹）。
        .enableKeyboardOnFocus(false)
        .maxLines(4)
        .height(uiMetrics.largeFont ? (uiMetrics.controlHeight * 4 - 48) : 88)
        .enabled(!this.submitting)
        .onChange((value: string) => {
          this.changeInput(value);
        })
      Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        // 安全控件：用户点击后临时获得剪贴板读取授权（无需 READ_PASTEBOARD 权限）。
        // 注意：安全控件样式受系统校验约束，不要设置透明度 / 负 padding / 遮挡。
        PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE,
          buttonType: ButtonType.Capsule })
          .fontColor($r('app.color.hm_on_brand'))
          .iconColor($r('app.color.hm_on_brand'))
          .backgroundColor(themePalette.fill())
          .onClick((event: ClickEvent, result: PasteButtonOnClickResult) => {
            if (this.submitting) {
              return;
            }
            if (result !== PasteButtonOnClickResult.SUCCESS) {
              Toast.show($r('app.string.subs_paste_denied'));
              return;
            }
            this.fillFromClipboard();
          })
        if (!uiMetrics.largeFont) {
          Blank()
        }
        Button(this.submitting ? $r('app.string.discover_checking') : $r('app.string.subs_find'))
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_on_brand'))
          .backgroundColor(themePalette.fill())
          .constraintSize({ minWidth: 88, minHeight: uiMetrics.controlHeight })
          .enabled(!this.submitting)
          .onClick(() => {
            this.submit();
          })
      }
      .width('100%')
      // 粘贴（安全控件，高度由系统决定）与添加按钮同一基线，避免一高一矮。

      this.AdvancedSettings()

    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  PreviewPhase() {
    Column({ space: $r('app.float.space_m') }) {
      Text($r('app.string.subs_preview_title'))
        .fontSize($r('app.float.font_size_section'))
        .fontWeight(FontWeight.Medium)
        .fontColor($r('app.color.hm_text_primary'))
        .width('100%')

      if (this.previewChoices.length > 1) {
        Text($r('app.string.subs_choose_feed'))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
          .width('100%')
        Scroll() {
          Column({ space: $r('app.float.space_xs') }) {
            ForEach(this.previewChoices, (choice: FeedPreview) => {
              Column() {
                Text(choice.title)
                  .fontSize($r('app.float.font_size_body'))
                  .fontColor($r('app.color.hm_text_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                if (this.rsshubPreviewUrls.indexOf(choice.resolvedUrl) >= 0) {
                  Text($r('app.string.subs_via_rsshub'))
                    .fontSize($r('app.float.font_size_caption'))
                    .fontColor($r('app.color.hm_text_secondary'))
                }
                Text(choice.resolvedUrl)
                  .fontSize($r('app.float.font_size_caption'))
                  .fontColor($r('app.color.hm_text_secondary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)
              .padding($r('app.float.space_s'))
              .backgroundColor(this.pending?.resolvedUrl === choice.resolvedUrl ?
                themePalette.tint() : $r('app.color.hm_value_chip_background'))
              .borderRadius($r('app.float.radius_chip'))
              .enabled(!this.submitting)
              .onClick(() => { this.selectPreview(choice); })
            }, (choice: FeedPreview) => choice.resolvedUrl)
          }
        }
        .width('100%')
        .constraintSize({ maxHeight: 180 })
      }

      if (this.previewViaRssHub) {
        Text($r('app.string.subs_via_rsshub'))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
      }

      // 标题可改写（留空则用 feed 自身标题）。
      Stack({ alignContent: Alignment.End }) {
        TextInput({ text: this.draftTitle, placeholder: $r('app.string.subs_rename_hint') })
          .type(InputType.Normal)
          .enabled(!this.submitting)
          .fontSize($r('app.float.font_size_body'))
          .width('100%')
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .padding({ left: $r('app.float.input_clear_text_inset'), right: $r('app.float.input_clear_inset') })
          .onChange((value: string) => {
            this.draftTitle = value;
          })
        ClearInputButton({
          visible: this.draftTitle.length > 0 && !this.submitting,
          onClear: () => {
            this.draftTitle = '';
          }
        })
      }
      .width('100%')

      Text(this.previewUrl)
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_secondary'))
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')

      if (this.previewDuplicate.length > 0) {
        Text($r('app.string.subs_duplicate_site', this.previewDuplicate))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_danger'))
          .width('100%')
      }

      Column() {
        this.GroupPicker()
      }
      .enabled(!this.submitting)

      FeedPreviewItems({ count: this.previewCount, items: this.previewItems })

      Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        Button($r('app.string.dialog_cancel'))
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .buttonStyle(ButtonStyleMode.TEXTUAL)
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_text_secondary'))
          .enabled(!this.submitting)
          .onClick(() => {
            this.cancelPreview();
          })
        if (!uiMetrics.largeFont) {
          Blank()
        }
        Button(this.submitting ? $r('app.string.subs_adding') : $r('app.string.subs_confirm'))
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_on_brand'))
          .backgroundColor(themePalette.fill())
          .enabled(!this.submitting)
          .onClick(() => {
            this.confirm();
          })
      }
      .width('100%')
    }
    .width('100%')
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  AdvancedSettings() {
    Button($r('app.string.subs_advanced'))
      .constraintSize({ minHeight: uiMetrics.controlHeight })
      .buttonStyle(ButtonStyleMode.TEXTUAL)
      .fontSize($r('app.float.font_size_action'))
      .fontColor(themePalette.accent())
      .enabled(!this.submitting)
      .onClick(() => {
        if (this.advancedOpen) {
          this.persistBase();
        }
        this.advancedOpen = !this.advancedOpen;
      })
    if (this.advancedOpen) {
      Text($r('app.string.discover_rsshub_base'))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_secondary'))
      TextInput({ text: this.rsshubBase, placeholder: DEFAULT_RSSHUB_BASE })
        .fontSize($r('app.float.font_size_body'))
        .constraintSize({ minHeight: uiMetrics.controlHeight })
        .enabled(!this.submitting)
        .onChange((text: string) => { this.rsshubBase = text; this.suggestions = []; })
        .onBlur(() => { this.persistBase(); })
        .onSubmit(() => { this.persistBase(); })
    }
  }

  @Builder
  RouteChoices() {
    if (this.suggestions.length > 0) {
      Text($r('app.string.subs_rsshub_choices'))
        .fontSize($r('app.float.font_size_caption'))
        .fontColor($r('app.color.hm_text_secondary'))
        .width('100%')
      ForEach(this.suggestions, (suggestion: RssHubSuggestion) => {
        Button() {
          Column({ space: $r('app.float.space_xxs') }) {
            Text(this.routeCheckingUrl === suggestion.url ? $r('app.string.discover_checking') :
              this.rssHubKindLabel(suggestion.kind))
              .fontSize($r('app.float.font_size_body'))
              .fontColor(themePalette.accent())
            Text(suggestion.url)
              .fontSize($r('app.float.font_size_caption'))
              .fontColor($r('app.color.hm_text_secondary'))
              .maxLines(2)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
          .padding($r('app.float.space_m'))
        }
        .width('100%')
        .backgroundColor($r('app.color.hm_value_chip_background'))
        .borderRadius($r('app.float.radius_chip'))
        .enabled(!this.submitting)
        .onClick(() => { this.inspectRoute(suggestion); })
      }, (suggestion: RssHubSuggestion) => suggestion.url)
    }
  }

  @Builder
  BatchPhase() {
    Text($r('app.string.subs_batch_preview', this.batchUrls.length))
      .fontSize($r('app.float.font_size_body'))
      .fontColor($r('app.color.hm_text_primary'))
    Scroll() {
      Column({ space: $r('app.float.space_s') }) {
        ForEach(this.batchItems, (item: BatchFeedItem) => {
          Column({ space: $r('app.float.space_xs') }) {
            Text(item.inputUrl)
              .fontSize($r('app.float.font_size_caption'))
              .fontColor($r('app.color.hm_text_secondary'))
              .width('100%')
            if (item.status === 'ready') {
              if (item.choices.length > 1) {
                Text($r('app.string.subs_choose_feed'))
                  .fontSize($r('app.float.font_size_caption'))
                  .fontColor($r('app.color.hm_text_secondary'))
              }
              ForEach(item.choices, (choice: FeedPreview) => {
                Button() {
                  Column({ space: $r('app.float.space_xs') }) {
                    Text(choice.title)
                      .fontSize($r('app.float.font_size_body'))
                      .fontColor($r('app.color.hm_text_primary'))
                    Text(choice.resolvedUrl)
                      .fontSize($r('app.float.font_size_caption'))
                      .fontColor($r('app.color.hm_text_secondary'))
                  }
                  .width('100%')
                  .padding($r('app.float.space_s'))
                }
                .width('100%')
                .constraintSize({ minHeight: uiMetrics.controlHeight })
                .backgroundColor(item.selectedUrl === choice.resolvedUrl ? themePalette.tint() :
                  $r('app.color.hm_value_chip_background'))
                .enabled(!this.submitting)
                .accessibilitySelected(item.selectedUrl === choice.resolvedUrl)
                .onClick(() => { item.selectedUrl = choice.resolvedUrl; })
              }, (choice: FeedPreview) => choice.resolvedUrl)
            } else if (item.status === 'failed') {
              Text(FeedErrorText.of(item.error))
                .fontSize($r('app.float.font_size_caption'))
                .fontColor($r('app.color.hm_danger'))
              Button($r('app.string.offline_retry_item'))
                .buttonStyle(ButtonStyleMode.TEXTUAL)
                .fontSize($r('app.float.font_size_action'))
                .constraintSize({ minHeight: uiMetrics.controlHeight })
                .enabled(!this.submitting)
                .onClick(() => { this.retryBatchItem(item); })
            } else {
              Text(item.status === 'added' ? $r('app.string.subs_batch_added') :
                (item.status === 'duplicate' ? FeedErrorText.of(FeedError.DUPLICATE_URL) :
                  $r('app.string.discover_checking')))
                .fontSize($r('app.float.font_size_caption'))
                .fontColor($r('app.color.hm_text_secondary'))
            }
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)
        }, (item: BatchFeedItem) => item.inputUrl)
      }
      .width('100%')
    }
    .width('100%')
    .constraintSize({ maxHeight: 180 })
    Column() {
      this.GroupPicker()
    }
    .enabled(!this.submitting)
    Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row }) {
      Button($r('app.string.dialog_cancel'))
        .constraintSize({ minHeight: uiMetrics.controlHeight })
        .width(uiMetrics.largeFont ? '100%' : '45%')
        .fontSize($r('app.float.font_size_body'))
        .buttonStyle(ButtonStyleMode.TEXTUAL)
        .enabled(!this.submitting)
        .onClick(() => { this.cancelPreview(); })
      if (!uiMetrics.largeFont) {
        Blank()
      }
      Button(this.submitting ? $r('app.string.subs_adding') : $r('app.string.subs_confirm'))
        .constraintSize({ minHeight: uiMetrics.controlHeight })
        .width(uiMetrics.largeFont ? '100%' : '45%')
        .fontSize($r('app.float.font_size_body'))
        .fontColor($r('app.color.hm_on_brand'))
        .backgroundColor(themePalette.fill())
        .enabled(!this.submitting && this.batchHasSelection())
        .onClick(() => { this.confirmBatch(); })
    }
    .width('100%')
  }

  build() {
    Column({ space: $r('app.float.space_l') }) {
      if (this.showTitle) {
        Row({ space: $r('app.float.space_s') }) {
          Text(this.panelTitle)
            .fontSize($r('app.float.font_size_title'))
            .fontWeight(FontWeight.Medium)
            .fontColor($r('app.color.hm_text_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          if (this.showClose) {
            SymbolGlyph($r('sys.symbol.xmark'))
              .fontSize($r('app.float.icon_size'))
              .fontColor([themePalette.accent()])
              .width($r('app.float.icon_button_hit_size'))
              .height($r('app.float.icon_button_hit_size'))
              .accessibilityText($r('app.string.dialog_cancel'))
              .onClick(() => {
                this.cancelPreview();
                this.onClose();
              })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }

      if (this.batchUrls.length > 0) {
        this.BatchPhase()
      } else if (this.hasPreview) {
        this.PreviewPhase()
      } else {
        this.InputPhase()
      }
      if (this.lookupError !== FeedError.NONE) {
        Text(FeedErrorText.of(this.lookupError))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_danger'))
      }
      this.RouteChoices()
    }
    .width('100%')
    .padding($r('app.float.space_l'))
    .alignItems(HorizontalAlign.Start)
  }
}
