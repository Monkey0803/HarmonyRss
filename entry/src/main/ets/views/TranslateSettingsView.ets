import { LengthMetrics } from '@kit.ArkUI';
import { uiMetrics } from '../model/UiMetrics';
/*
 * TranslateSettingsView.ets — 正文翻译设置页（NavDestination 内容，纯状态管理 V2）。
 *
 * 隐私优先：
 *   - 联网翻译默认关闭；本页是唯一开启入口；
 *   - API Key 只写 Asset Store（TranslateSecretStore），页面只展示「已配置 / 未配置」；
 *   - 清除缓存只删独立翻译缓存库，不碰主库与文章。
 *
 * 交互：开关即时保存；地址、模型与 Key 在提交（回车 / 保存按钮 / 离开页面）时落盘。
 */

import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { appSettings } from '../model/AppSettings';
import { TranslationError } from '../model/Translation';
import { translationService } from '../service/TranslationService';
import { aiTranslateSecretStore } from '../service/TranslateSecretStore';
import { settingsStore } from '../service/SettingsStore';
import { settingsViewModel } from '../viewmodel/SettingsViewModel';
import { safeArea } from '../service/SafeAreaController';
import { Toast } from '@monkey0803/toast-kit';
import { translationErrorText } from '../common/utils/TranslationText';
import { themePalette } from '../model/ThemePalette';
import { TRANSLATE_TARGET_OPTIONS } from '../model/SettingsOptions';
import { ClearInputButton } from '../common/components/ClearInputButton';
import { AppMenu } from '../common/components/AppMenu';
import { choiceMenu } from '../common/components/ChoiceMenu';
import { ChoiceValueChip } from '../common/components/ChoiceField';
import { MaterialController } from '../service/MaterialController';

const DOMAIN: number = 0x0000;
const TAG: string = 'TranslateSettingsView';

@ComponentV2
export struct TranslateSettingsView {
  @Param navPathStack: NavPathStack = new NavPathStack();
  @Param scroller: Scroller = new Scroller();

  /** 地址草稿（提交时写回 appSettings）。 */
  @Local endpointDraft: string = '';
  @Local modelDraft: string = '';
  /** Key 草稿（保存后立即清空，避免明文常驻界面）。 */
  @Local keyDraft: string = '';
  @Local keySet: boolean = false;
  @Local savingKey: boolean = false;
  @Local testing: boolean = false;
  @Local cacheCount: number = 0;

  aboutToAppear(): void {
    const context: common.Context | undefined = this.getUIContext().getHostContext();
    if (context === undefined) {
      return;
    }
    this.endpointDraft = appSettings.translateAiEndpoint;
    this.modelDraft = appSettings.translateAiModel;
    settingsViewModel.whenReady().then(() => {
      this.endpointDraft = appSettings.translateAiEndpoint;
      this.modelDraft = appSettings.translateAiModel;
    });
    this.refreshKeyState();
    this.refreshCacheCount(context);
  }

  /** 离开页面时把地址草稿落盘（onBlur 不一定触发）。 */
  aboutToDisappear(): void {
    this.saveEndpoint();
    this.saveModel();
  }

  private async refreshKeyState(): Promise<void> {
    this.keySet = await aiTranslateSecretStore.hasKey();
  }

  private async refreshCacheCount(context: common.Context): Promise<void> {
    this.cacheCount = await translationService.cacheCount(context);
  }

  private contextOrUndefined(): common.Context | undefined {
    return this.getUIContext().getHostContext();
  }

  private saveEndpoint(): void {
    const next: string = this.endpointDraft.trim();
    if (next === appSettings.translateAiEndpoint) {
      return;
    }
    appSettings.translateAiEndpoint = next;
    settingsStore.save();
  }

  private saveModel(): void {
    const next: string = this.modelDraft.trim();
    if (next === appSettings.translateAiModel) {
      return;
    }
    appSettings.translateAiModel = next;
    settingsStore.save();
  }

  private toggleEnabled(value: boolean): void {
    appSettings.translateEnabled = value;
    settingsStore.save();
    if (value && !this.keySet) {
      Toast.show($r('app.string.translate_api_key_unset'));
    }
  }

  private async saveKey(): Promise<void> {
    const text: string = this.keyDraft.trim();
    if (this.savingKey || text.length === 0) {
      return;
    }
    this.savingKey = true;
    try {
      await aiTranslateSecretStore.save(text);
      this.keyDraft = '';
      this.keySet = true;
      Toast.show($r('app.string.translate_api_key_set'));
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'save key failed: %{public}d', error.code);
      Toast.show($r('app.string.translate_error_not_configured'));
    } finally {
      this.savingKey = false;
    }
  }

  private async clearKey(): Promise<void> {
    if (this.savingKey) {
      return;
    }
    this.savingKey = true;
    try {
      await aiTranslateSecretStore.remove();
      this.keySet = false;
      this.keyDraft = '';
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'clear key failed: %{public}d', error.code);
      Toast.show($r('app.string.translate_error_not_configured'));
    } finally {
      this.savingKey = false;
    }
  }

  private async runTest(): Promise<void> {
    const context: common.Context | undefined = this.contextOrUndefined();
    if (context === undefined) {
      return;
    }
    if (!appSettings.translateEnabled) {
      Toast.show($r('app.string.translate_error_disabled_title'));
      return;
    }
    this.saveEndpoint();
    this.saveModel();
    this.testing = true;
    try {
      const text: string = await translationService.test(context);
      Toast.show($r('app.string.translate_test_ok', text));
    } catch (err) {
      const code: string = err instanceof TranslationError ? err.code : '';
      Toast.show(translationErrorText(code));
    } finally {
      this.testing = false;
    }
  }

  private async clearCache(): Promise<void> {
    const context: common.Context | undefined = this.contextOrUndefined();
    if (context === undefined) {
      return;
    }
    const cleared: number = await translationService.clearCache(context);
    this.cacheCount = 0;
    Toast.show($r('app.string.translate_cache_cleared', cleared));
  }

  /** 目标语言选项：选中即保存，翻译服务每次请求都会读最新值。 */
  private pickTarget(id: string): void {
    if (id === appSettings.translateTargetLang) {
      return;
    }
    appSettings.translateTargetLang = id;
    settingsStore.save();
  }

  @Builder
  TargetMenu() {
    AppMenu(choiceMenu(TRANSLATE_TARGET_OPTIONS, appSettings.translateTargetLang, (id: string) => {
      this.pickTarget(id);
    }));
  }

  @Builder
  SectionTitle(title: ResourceStr) {
    Text(title)
      .fontSize($r('app.float.font_size_section'))
      .fontColor($r('app.color.hm_text_secondary'))
      .margin({
        top: $r('app.float.space_2xl'),
        bottom: $r('app.float.space_s'),
        left: $r('app.float.space_xs')
      })
  }

  /** 地址输入 + 保存按钮。 */
  @Builder
  EndpointRow() {
    Column({ space: $r('app.float.space_s') }) {
      Text($r('app.string.translate_endpoint'))
        .fontSize($r('app.float.font_size_body'))
        .fontColor($r('app.color.hm_text_primary'))
        .width('100%')
      Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        Stack({ alignContent: Alignment.End }) {
          TextInput({
            text: this.endpointDraft,
            placeholder: $r('app.string.translate_endpoint_hint')
          })
            .type(InputType.Normal)
            .fontSize($r('app.float.font_size_body'))
            .width('100%')
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .padding({ left: $r('app.float.input_clear_text_inset'), right: $r('app.float.input_clear_inset') })
            .onChange((value: string) => {
              this.endpointDraft = value;
            })
            .onSubmit(() => {
              this.saveEndpoint();
            })
          ClearInputButton({
            visible: this.endpointDraft.length > 0,
            onClear: () => {
              this.endpointDraft = '';
            }
          })
        }
        .flexGrow(uiMetrics.largeFont ? 0 : 1)
        .width(uiMetrics.largeFont ? '100%' : 'auto')
        Button($r('app.string.translate_endpoint_save'))
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_on_brand'))
          .backgroundColor(themePalette.fill())
          .onClick(() => {
            this.saveEndpoint();
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding($r('app.float.space_m'))
    .alignItems(HorizontalAlign.Start)
  }

  @Builder
  ModelRow() {
    Column({ space: $r('app.float.space_s') }) {
      Text($r('app.string.translate_ai_model'))
        .fontSize($r('app.float.font_size_body'))
        .fontColor($r('app.color.hm_text_primary'))
      Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        Stack({ alignContent: Alignment.End }) {
          TextInput({ text: this.modelDraft, placeholder: $r('app.string.translate_ai_model_hint') })
            .type(InputType.Normal)
            .fontSize($r('app.float.font_size_body'))
            .width('100%')
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .padding({ left: $r('app.float.input_clear_text_inset'), right: $r('app.float.input_clear_inset') })
            .onChange((value: string) => { this.modelDraft = value; })
            .onSubmit(() => { this.saveModel(); })
          ClearInputButton({
            visible: this.modelDraft.length > 0,
            onClear: () => {
              this.modelDraft = '';
            }
          })
        }
        .flexGrow(uiMetrics.largeFont ? 0 : 1)
        .width(uiMetrics.largeFont ? '100%' : 'auto')
        Button($r('app.string.translate_endpoint_save'))
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_on_brand'))
          .backgroundColor(themePalette.fill())
          .onClick(() => { this.saveModel(); })
      }
      .width('100%')
    }
    .width('100%')
    .padding($r('app.float.space_m'))
    .alignItems(HorizontalAlign.Start)
  }

  /** API Key 输入 + 状态 + 保存 / 清除。 */
  @Builder
  KeyRow() {
    Column({ space: $r('app.float.space_s') }) {
      Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row }) {
        Text($r('app.string.translate_api_key'))
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_text_primary'))
        if (!uiMetrics.largeFont) {
          Blank()
        }
        Text(this.keySet ? $r('app.string.translate_api_key_set') : $r('app.string.translate_api_key_unset'))
          .fontSize($r('app.float.font_size_caption'))
          .fontColor(this.keySet ? themePalette.accent() : $r('app.color.hm_text_secondary'))
      }
      .width('100%')

      Stack({ alignContent: Alignment.End }) {
        TextInput({
          text: this.keyDraft,
          placeholder: $r('app.string.translate_api_key_hint')
        })
          .type(InputType.Password)
          .enabled(!this.savingKey)
          .fontSize($r('app.float.font_size_body'))
          .width('100%')
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .padding({ left: $r('app.float.input_clear_text_inset'), right: $r('app.float.input_clear_password_inset') })
          .onChange((value: string) => {
            this.keyDraft = value;
          })
          .onSubmit(() => {
            this.saveKey();
          })
        ClearInputButton({
          visible: this.keyDraft.length > 0,
          interactive: !this.savingKey,
          offsetRight: $r('app.float.input_clear_password_offset'),
          onClear: () => {
            this.keyDraft = '';
          }
        })
      }
      .width('100%')

      Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
        Button($r('app.string.translate_api_key_save'))
          .constraintSize({ minHeight: uiMetrics.controlHeight })
          .buttonStyle(ButtonStyleMode.NORMAL)
          .fontSize($r('app.float.font_size_body'))
          .fontColor($r('app.color.hm_on_brand'))
          .backgroundColor(themePalette.fill())
          .enabled(!this.savingKey && this.keyDraft.trim().length > 0)
          .onClick(() => {
            this.saveKey();
          })
        if (this.keySet) {
          Button($r('app.string.translate_api_key_clear'))
            .constraintSize({ minHeight: uiMetrics.controlHeight })
            .buttonStyle(ButtonStyleMode.TEXTUAL)
            .fontSize($r('app.float.font_size_action'))
            .fontColor($r('app.color.hm_danger'))
            .enabled(!this.savingKey)
            .onClick(() => {
              this.clearKey();
            })
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding($r('app.float.space_m'))
    .alignItems(HorizontalAlign.Start)
  }

  build() {
    List({ scroller: this.scroller }) {
      ListItem() {
        Column() {
          Row().width('100%').height(safeArea.contentTopInsetVp)

          Text($r('app.string.translate_settings_desc'))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
            .width('100%')
            .padding({ top: $r('app.float.space_s') })

          this.SectionTitle($r('app.string.translate_section_service'))
          Column() {
            Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row,
        space: { main: LengthMetrics.vp(8), cross: LengthMetrics.vp(8) } }) {
              Column({ space: $r('app.float.space_xxs') }) {
                Text($r('app.string.translate_enable'))
                  .fontSize($r('app.float.font_size_body'))
                  .fontColor($r('app.color.hm_text_primary'))
                  .width('100%')
                Text($r('app.string.translate_enable_desc'))
                  .fontSize($r('app.float.font_size_caption'))
                  .fontColor($r('app.color.hm_text_secondary'))
                  .width('100%')
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: appSettings.translateEnabled })
                .selectedColor(themePalette.fill())
                .onChange((value: boolean) => {
                  this.toggleEnabled(value);
                })
            }
            .width('100%')
            .padding($r('app.float.space_m'))

            Divider().color($r('app.color.hm_divider'))
            this.EndpointRow()
            Divider().color($r('app.color.hm_divider'))
            this.ModelRow()
            Divider().color($r('app.color.hm_divider'))
            this.KeyRow()

            Divider().color($r('app.color.hm_divider'))
            Flex({ direction: uiMetrics.largeFont ? FlexDirection.Column : FlexDirection.Row }) {
              Text($r('app.string.translate_target_lang'))
                .fontSize($r('app.float.font_size_body'))
                .fontColor($r('app.color.hm_text_primary'))
              if (!uiMetrics.largeFont) {
          Blank()
        }
              ChoiceValueChip({ label: TRANSLATE_TARGET_OPTIONS.labelOf(appSettings.translateTargetLang) })
            }
            .width('100%')
            .constraintSize({ minHeight: $r('app.float.row_height') })
            .padding({ left: $r('app.float.space_m'), right: $r('app.float.space_m') })
            .bindMenu(this.TargetMenu(),
              MaterialController.menuOptions({ placement: Placement.BottomRight }, appSettings.immersiveOn))
          }
          .width('100%')
          .backgroundColor($r('app.color.hm_card_background'))
          .borderRadius($r('app.float.radius_card'))

          this.SectionTitle($r('app.string.translate_section_test'))
          Column() {
            Button($r('app.string.translate_test'))
              .constraintSize({ minHeight: uiMetrics.controlHeight })
              .width('100%')
              .height($r('app.float.row_height'))
              .buttonStyle(ButtonStyleMode.NORMAL)
              .fontSize($r('app.float.font_size_body'))
              .fontColor(themePalette.accent())
              .backgroundColor(themePalette.tint())
              .enabled(!this.testing)
              .onClick(() => {
                this.runTest();
              })
          }
          .width('100%')
          .padding($r('app.float.space_m'))
          .backgroundColor($r('app.color.hm_card_background'))
          .borderRadius($r('app.float.radius_card'))

          Text($r('app.string.translate_privacy'))
            .fontSize($r('app.float.font_size_caption'))
            .fontColor($r('app.color.hm_text_secondary'))
            .width('100%')
            .margin({ top: $r('app.float.space_s'), left: $r('app.float.space_xs') })

          this.SectionTitle($r('app.string.translate_section_cache'))
          Column() {
            Row() {
              Text($r('app.string.translate_cache_count', this.cacheCount))
                .fontSize($r('app.float.font_size_body'))
                .fontColor($r('app.color.hm_text_primary'))
            }
            .width('100%')
            .height($r('app.float.row_height'))
            .padding({ left: $r('app.float.space_m'), right: $r('app.float.space_m') })

            Divider().color($r('app.color.hm_divider'))

            Row() {
              Text($r('app.string.translate_cache_clear'))
                .fontSize($r('app.float.font_size_body'))
                .fontColor($r('app.color.hm_danger'))
            }
            .width('100%')
            .height($r('app.float.row_height'))
            .padding({ left: $r('app.float.space_m'), right: $r('app.float.space_m') })
            .onClick(() => {
              this.clearCache();
            })
          }
          .width('100%')
          .backgroundColor($r('app.color.hm_card_background'))
          .borderRadius($r('app.float.radius_card'))

          Blank().height(safeArea.contentBottomInsetVp)
        }
        .width('100%')
        .alignItems(HorizontalAlign.Start)
      }
    }
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
    .clip(false)
    .padding({ left: $r('app.float.space_l'), right: $r('app.float.space_l') })
    .backgroundColor($r('app.color.hm_page_transparent'))
  }
}
