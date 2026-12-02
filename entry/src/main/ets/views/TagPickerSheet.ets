import { uiMetrics } from '../model/UiMetrics';
/*
 * TagPickerSheet.ets — 标签选择器（详情页「+」与首页批量打标共用）。
 *
 * 纯 V2 组件，可直接作为 AppSheet 的内容：
 *   TagPickerSheet({ selectedTagIds: [...], onConfirm: (ids) => { ... } })
 *
 * 交互：勾选已有标签 + 可直接新建（新建成功后自动选中），确认回传选中的标签 id 列表。
 * 只做展示与事件上报；读写、归一、去重、上限都在 TagViewModel / TagStore。
 */

import { TagWithCount } from '../model/Tag';
import { tagViewModel } from '../viewmodel/TagViewModel';
import { Toast } from '@monkey0803/toast-kit';
import { themePalette } from '../model/ThemePalette';
import { ClearInputButton } from '../common/components/ClearInputButton';

@ComponentV2
export struct TagPickerSheet {
  /** 打开时的已选标签（详情页 = 本文标签；批量 = 空）。 */
  @Param selectedTagIds: string[] = [];
  /** 确认回调：回传最终选中的标签 id 列表。 */
  @Event onConfirm: (ids: string[]) => void = () => {};

  /** 面板内的临时选中态（确认前不写库）。 */
  @Local working: string[] = [];
  /** 新建标签的输入草稿。 */
  @Local draftName: string = '';
  @Local busy: boolean = false;
  @Local viewportHeightVp: number = 0;
  @Local titleHeightVp: number = 0;
  @Local footerHeightVp: number = 0;

  aboutToAppear(): void {
    this.working = this.selectedTagIds.slice();
    tagViewModel.load();
  }

  /** 父级换了目标（例如连续对另一篇打标）时重新同步选中态。 */
  @Monitor('selectedTagIds')
  onSelectedChange(): void {
    this.working = this.selectedTagIds.slice();
  }

  private isPicked(id: string): boolean {
    return this.working.indexOf(id) >= 0;
  }

  private toggle(id: string): void {
    if (this.isPicked(id)) {
      this.working = this.working.filter((item: string) => item !== id);
    } else {
      this.working = this.working.concat([id]);
    }
  }

  /** 新建标签：成功即自动勾选（归一 / 去重 / 上限由 Store 负责）。 */
  private async createTag(): Promise<void> {
    if (this.busy) {
      return;
    }
    const name: string = this.draftName.trim();
    if (name.length === 0) {
      Toast.show($r('app.string.tag_name_invalid'));
      return;
    }
    this.busy = true;
    try {
      const created: TagWithCount | undefined = await tagViewModel.create(name);
      if (created === undefined) {
        Toast.show($r('app.string.tag_limit_reached'));
        return;
      }
      this.draftName = '';
      if (!this.isPicked(created.id)) {
        this.working = this.working.concat([created.id]);
      }
    } catch (_) {
      Toast.show($r('app.string.err_fetch_failed'));
    } finally {
      this.busy = false;
    }
  }

  /** 保留列表虚拟化；短视口由外层Scroll承载表单，键盘下仍可滚到应用。 */
  private tagListHeight(): number {
    const resources = this.getUIContext().getHostContext()?.resourceManager;
    const padding: number = resources?.getNumber($r('app.float.space_l').id) ?? 16;
    const gap: number = resources?.getNumber($r('app.float.space_m').id) ?? 12;
    return Math.max(uiMetrics.controlHeight * 2,
      this.viewportHeightVp - this.titleHeightVp - this.footerHeightVp - padding * 2 - gap * 2);
  }

  @Builder
  TagRow(tag: TagWithCount) {
    Row({ space: $r('app.float.space_m') }) {
      SymbolGlyph(this.isPicked(tag.id) ? $r('sys.symbol.checkmark_circle') : $r('sys.symbol.circle'))
        .fontSize($r('app.float.icon_size'))
        .fontColor([this.isPicked(tag.id) ? themePalette.accent() : $r('app.color.hm_text_secondary')])
      Column({ space: $r('app.float.space_xs') }) {
        Text(tag.name)
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_text_primary'))
          .maxLines(uiMetrics.largeFont ? 4 : 1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        if (uiMetrics.largeFont) {
          Text($r('app.string.subs_article_count', tag.count))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
            .width('100%')
        }
      }
      .layoutWeight(1)
      if (!uiMetrics.largeFont) {
        Text($r('app.string.subs_article_count', tag.count))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_secondary'))
      }
    }
    .width('100%')
    .padding($r('app.float.space_m'))
    .backgroundColor(this.isPicked(tag.id)
      ? themePalette.tint()
      : $r('app.color.hm_value_chip_background'))
    .borderRadius($r('app.float.radius_card'))
    .accessibilityGroup(true)
    .accessibilityRole(AccessibilityRoleType.CHECKBOX)
    .accessibilityChecked(this.isPicked(tag.id))
    .accessibilityText(tag.name)
    .accessibilityDescription($r('app.string.subs_article_count', tag.count))
    .onClick(() => {
      this.toggle(tag.id);
    })
  }

  @Builder
  Editor() {
    Column({ space: $r('app.float.space_m') }) {
      Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row }) {
        Stack({ alignContent: Alignment.End }) {
          TextInput({ text: this.draftName, placeholder: $r('app.string.tag_new_hint') })
            .type(InputType.Normal)
            .enabled(!this.busy)
            .fontSize($r('app.float.font_size_body'))
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .width('100%')
            .padding({ left: $r('app.float.input_clear_text_inset'), right: $r('app.float.input_clear_inset') })
            .onChange((value: string) => {
              if (!this.busy) {
                this.draftName = value;
              }
            })
            .onSubmit(() => { this.createTag(); })
          ClearInputButton({
            visible: this.draftName.length > 0,
            interactive: !this.busy,
            onClear: () => {
              if (!this.busy) {
                this.draftName = '';
              }
            }
          })
        }
        .layoutWeight(uiMetrics.largeFont ? 0 : 1)
        .width(uiMetrics.largeFont ? '100%' : undefined)
        .margin({ right: uiMetrics.largeFont ? 0 : $r('app.float.space_s'),
          bottom: uiMetrics.largeFont ? $r('app.float.space_s') : 0 })
        Button($r('app.string.tag_new'))
          .width(uiMetrics.largeFont ? '100%' : undefined)
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize($r('app.float.font_size_action'))
          .fontColor($r('app.color.hm_on_brand'))
          .backgroundColor(themePalette.fill())
          .enabled(!this.busy)
          .onClick(() => { this.createTag(); })
      }
      .width('100%')

      Row() {
        if (!uiMetrics.largeFont) {
          Blank()
        }
        Button($r('app.string.tag_apply'))
          .width(uiMetrics.largeFont ? '100%' : undefined)
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_on_brand'))
          .backgroundColor(themePalette.fill())
          .enabled(!this.busy)
          .onClick(() => {
            if (!this.busy) {
              this.onConfirm(this.working.slice());
            }
          })
      }
      .width('100%')
    }
    .width('100%')
    .onAreaChange((_old: Area, current: Area) => {
      const height: number = Number(current.height);
      if (Math.abs(height - this.footerHeightVp) > 0.5) {
        this.footerHeightVp = height;
      }
    })
  }

  build() {
    Scroll() {
      Column({ space: $r('app.float.space_m') }) {
        Text($r('app.string.tag_picker_title'))
          .fontSize($r('app.float.font_size_title'))
          .fontWeight(FontWeight.Medium)
          .fontColor($r('app.color.hm_text_primary'))
          .width('100%')
          .onAreaChange((_old: Area, current: Area) => {
            const height: number = Number(current.height);
            if (Math.abs(height - this.titleHeightVp) > 0.5) {
              this.titleHeightVp = height;
            }
          })

        if (tagViewModel.tags.length === 0) {
          Text($r('app.string.tag_picker_empty'))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
            .width('100%')
            .padding({ top: $r('app.float.space_m'), bottom: $r('app.float.space_m') })
        } else {
          List({ space: 8 }) {
            ForEach(tagViewModel.tags, (tag: TagWithCount) => {
              ListItem() { this.TagRow(tag) }
            }, (tag: TagWithCount) => tag.id + '_' + tag.name + '_' + tag.count + '_' + this.isPicked(tag.id))
          }
          .width('100%')
          .height(this.tagListHeight())
          .nestedScroll({ scrollForward: NestedScrollMode.SELF_FIRST, scrollBackward: NestedScrollMode.SELF_FIRST })
          .scrollBar(BarState.Off)
        }
        this.Editor()
      }
      .width('100%')
      .padding($r('app.float.space_l'))
      .alignItems(HorizontalAlign.Start)
    }
    .width('100%')
    .height('100%')
    .align(Alignment.TopStart)
    .scrollBar(BarState.Off)
    .onAreaChange((_old: Area, current: Area) => {
      const height: number = Number(current.height);
      if (Math.abs(height - this.viewportHeightVp) > 0.5) {
        this.viewportHeightVp = height;
      }
    })
  }
}
