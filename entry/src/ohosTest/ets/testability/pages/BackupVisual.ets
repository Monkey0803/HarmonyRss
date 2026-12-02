import { BackupResultCard } from '../../../../main/ets/views/BackupComponents';
import { BackupSummary } from '../../../../main/ets/model/Backup';
import { uiMetrics } from '../../../../main/ets/model/UiMetrics';
function sample(failed: number): BackupSummary {
  const summary: BackupSummary = new BackupSummary(12, 123456, 1234, 23, 45, 6, failed);
  summary.articleTagsAdded = 1234;
  summary.smartFoldersAdded = 8;
  summary.rulesAdded = 9;
  summary.templatesAdded = 10;
  return summary;
}
@Entry
@ComponentV2
struct BackupVisual {
  @Local summary: BackupSummary = sample(2);
  build() {
    Scroll() {
      Column({ space: $r('app.float.space_m') }) {
        Text('QA fixture · BackupResultCard').fontSize($r('app.float.font_size_caption'))
          .fontColor($r('app.color.hm_text_primary'))
        Button('Toggle result').constraintSize({ minHeight: uiMetrics.controlHeight })
          .onClick(() => { this.summary = sample(this.summary.failed > 0 ? 0 : 2); })
        BackupResultCard({ summary: this.summary, finishedAt: 1796200000000 })
      }.padding($r('app.float.space_l')).width('100%')
    }.width('100%').height('100%').align(Alignment.TopStart)
      .backgroundColor($r('app.color.start_window_background'))
      .padding({ top: $r('app.float.space_2xl'), bottom: $r('app.float.space_2xl') })
  }
}
