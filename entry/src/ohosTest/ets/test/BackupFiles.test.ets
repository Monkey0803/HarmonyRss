import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';
import { TestContext } from './TestContext';
import { backupFileName, deleteSnapshot, readSnapshot, recoveryBackupFileName, writeSnapshot } from '../../../main/ets/service/BackupFiles';

export default function backupFilesTest() {
  describe('BackupFiles', () => {
    it('recovery_snapshot_keeps_daily_and_prior_recovery_files', 0, () => {
      const first: Date = new Date(2026, 11, 2, 11, 42, 5, 12);
      const second: Date = new Date(2026, 11, 2, 11, 44, 7, 34);
      expect(backupFileName(first)).assertEqual('harmonyrss-backup-20261202.json');
      expect(recoveryBackupFileName(first)).assertEqual('harmonyrss-backup-20261202114205012.json');
      expect(recoveryBackupFileName(second)).assertEqual('harmonyrss-backup-20261202114407034.json');
    });
    it('async_snapshot_roundtrip_preserves_unicode', 0, async () => {
      const injected: common.UIAbilityContext | undefined = TestContext.value;
      const context: common.Context = injected !== undefined
        ? injected : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const content: string = '{"text":"中文🙂"}' + '一二三abc'.repeat(16000);
      const name: string = 'perf-test-' + Date.now() + '.json';
      const path: string = await writeSnapshot(context, name, content);
      expect(path.length > 0).assertTrue();
      try {
        expect(await readSnapshot(path)).assertEqual(content);
      } finally {
        expect(await deleteSnapshot(path)).assertTrue();
      }
    });
  });
}
