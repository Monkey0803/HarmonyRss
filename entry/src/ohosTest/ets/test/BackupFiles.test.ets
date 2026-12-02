import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';
import { SnapshotInfo } from '../../../main/ets/model/Backup';
import { TestContext } from './TestContext';
import { backupFileName, deleteSnapshot, readSnapshot, recoveryBackupFileName, writeSnapshot, listSnapshots, pruneSnapshots } from '../../../main/ets/service/BackupFiles';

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
    it('atomic_overwrite_keeps_full_utf8_content', 0, async () => {
      const context: common.Context = TestContext.value !== undefined
        ? TestContext.value : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const name: string = 'qa-atomic-' + Date.now() + '.json';
      const first: string = await writeSnapshot(context, name, '旧的恢复点');
      try {
        const text: string = '完整替换中文🙂'.repeat(10000);
        expect(await writeSnapshot(context, name, text)).assertEqual(first);
        expect(await readSnapshot(first)).assertEqual(text);
        const visible: SnapshotInfo[] = await listSnapshots(context);
        expect(visible.filter((info: SnapshotInfo): boolean => info.fileName === name).length).assertEqual(1);
        expect(visible.some((info: SnapshotInfo): boolean => info.fileName.indexOf(name + '.tmp-') >= 0)).assertFalse();
      } finally {
        await deleteSnapshot(first);
      }
    });
    it('prunes_only_owned_test_snapshots_and_preserves_latest_two', 0, async () => {
      const context: common.Context = TestContext.value !== undefined
        ? TestContext.value : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const prefix: string = 'qa-prune-' + Date.now() + '-';
      try {
        for (let i = 0; i < 5; i += 1) {
          expect((await writeSnapshot(context, prefix + i + '.json', 'snapshot-' + i)).length > 0).assertTrue();
        }
        const before: SnapshotInfo[] = await listSnapshots(context);
        const owned: SnapshotInfo[] = before.filter((info: SnapshotInfo): boolean => info.fileName.startsWith(prefix));
        expect(owned.length).assertEqual(5);
        expect(await pruneSnapshots(owned.reverse(), 2)).assertEqual(3);
        const after: SnapshotInfo[] = await listSnapshots(context);
        const kept: SnapshotInfo[] = after.filter((info: SnapshotInfo): boolean => info.fileName.startsWith(prefix));
        expect(kept.length).assertEqual(2);
        expect(kept[0].fileName).assertEqual(prefix + '4.json');
        expect(kept[1].fileName).assertEqual(prefix + '3.json');
        expect(after.length).assertEqual(before.length - 3);
        expect(await readSnapshot(kept[0].path)).assertEqual('snapshot-4');
        expect(await pruneSnapshots(kept, 2)).assertEqual(0);
      } finally {
        const remaining: SnapshotInfo[] = (await listSnapshots(context))
          .filter((info: SnapshotInfo): boolean => info.fileName.startsWith(prefix));
        for (let i = 0; i < remaining.length; i += 1) {
          await deleteSnapshot(remaining[i].path);
        }
      }
    });
  });
}
