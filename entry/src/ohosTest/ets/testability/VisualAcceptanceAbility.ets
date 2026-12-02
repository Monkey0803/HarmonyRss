/* 仅测试包入口：生产统计卡片的确定性展示，不执行恢复、不写业务数据。 */
import { UIAbility, Want, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { LocaleController } from '../../../main/ets/service/LocaleController';
import { uiMetrics } from '../../../main/ets/model/UiMetrics';

export default class VisualAcceptanceAbility extends UIAbility {
  onCreate(want: Want): void {
    LocaleController.apply(want.parameters?.['language'] === 'de' ? 'de' : 'zh');
    this.context.getApplicationContext().setColorMode(want.parameters?.['dark'] === true
      ? ConfigurationConstant.ColorMode.COLOR_MODE_DARK : ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
  }
  onWindowStageCreate(stage: window.WindowStage): void {
    stage.loadContent('testability/pages/BackupVisual', () => {
      uiMetrics.refresh(this.context, this.context.config.fontSizeScale ?? 1,
        stage.getMainWindowSync().getUIContext());
    });
  }
}
