/* 独立数据库回归，不修改应用文章或用户备份。 */
import { describe, it, expect } from '@ohos/hypium';
import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { TestContext } from './TestContext';
import { BackupArticle, BackupDocument, BackupFeed, BackupRule } from '../../../main/ets/model/Backup';
import { FeedSource } from '../../../main/ets/model/Feed';
import { mergeFeedsForBackup } from '../../../main/ets/service/FeedStore';
import { remapBackupFeedReferences } from '../../../main/ets/service/BackupFeedMapping';
import { ArticleBackupRepository } from '../../../main/ets/service/ArticleBackupRepository';
import { BACKUP_BATCH_SIZE, SQL_CREATE, BackupMergeCount } from '../../../main/ets/service/ArticleSchema';
import { parse, serialize, sanitizeFeed } from '../../../main/ets/service/BackupCodec';

async function openBackupTestDb(): Promise<relationalStore.RdbStore> {
  const context: common.Context = TestContext.value ?? abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
  const config: relationalStore.StoreConfig = {
    name: 'backup_restore_regression.db', securityLevel: relationalStore.SecurityLevel.S1
  };
  const db: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
  db.executeSync(SQL_CREATE);
  db.executeSync('DROP TRIGGER IF EXISTS backup_test_reject');
  db.executeSync('DELETE FROM articles');
  return db;
}

function articleCount(db: relationalStore.RdbStore): number {
  const rs: relationalStore.ResultSet = db.querySqlSync('SELECT COUNT(*) FROM articles');
  try {
    rs.goToNextRow();
    return rs.getLong(0);
  } finally {
    rs.close();
  }
}

export default function backupRestoreTest(): void {
  describe('BackupRestore', () => {
    it('restores_alias_articles_and_rules_without_changing_article_ids', 0, async () => {
      const db: relationalStore.RdbStore = await openBackupTestDb();
      try {
        const url: string = 'https://Example.com/feed/';
        const local: FeedSource = new FeedSource(url, 'Local', url, '');
        const doc: BackupDocument = new BackupDocument();
        doc.feeds = [new BackupFeed('https://example.com/feed', 'Backup')];
        doc.articles = [new BackupArticle('stable-article', 'https://example.com/feed', 'Backup', 'Article')];
        const rule: BackupRule = new BackupRule('alias-rule', 'Rule');
        rule.feedIds = ['https://example.com/feed'];
        doc.rules = [rule];
        const merged: FeedSource[] = mergeFeedsForBackup([local], doc.feeds);
        remapBackupFeedReferences(doc, merged);
        const repository: ArticleBackupRepository = new ArticleBackupRepository(db);
        const counts: BackupMergeCount = await repository.mergeArticlesForBackup(doc.articles, [local.id]);
        expect(merged.length).assertEqual(1);
        expect(counts.added).assertEqual(1);
        expect(counts.skipped).assertEqual(0);
        expect(counts.failed).assertEqual(0);
        expect(doc.articles[0].id).assertEqual('stable-article');
        expect(doc.rules[0].feedIds[0]).assertEqual(local.id);
        const rs: relationalStore.ResultSet = db.querySqlSync('SELECT feed_id FROM articles');
        try {
          rs.goToNextRow();
          expect(rs.getString(0)).assertEqual(local.id);
        } finally {
          rs.close();
        }
        const again: BackupMergeCount = await repository.mergeArticlesForBackup(doc.articles, [local.id]);
        expect(again.added).assertEqual(0);
        expect(again.updated).assertEqual(1);
        expect(articleCount(db)).assertEqual(1);
      } finally {
        db.executeSync('DELETE FROM articles');
        db.close();
      }
    });

    it('maps_duplicate_incoming_feeds_but_preserves_missing_and_saved_page_references', 0, () => {
      const doc: BackupDocument = new BackupDocument();
      doc.feeds = [new BackupFeed('https://example.com/feed/'), new BackupFeed('https://example.com/feed')];
      doc.articles = [new BackupArticle('a', 'https://example.com/feed'),
        new BackupArticle('b', 'https://missing.test/rss'), new BackupArticle('c', 'local:saved-web')];
      const feeds: FeedSource[] = mergeFeedsForBackup([], doc.feeds);
      remapBackupFeedReferences(doc, feeds);
      expect(feeds.length).assertEqual(1);
      expect(doc.articles[0].feedId).assertEqual(feeds[0].id);
      expect(doc.articles[1].feedId).assertEqual('https://missing.test/rss');
      expect(doc.articles[2].feedId).assertEqual('local:saved-web');
    });

    it('rollback_is_counted_and_later_batches_continue_then_retry_succeeds', 0, async () => {
      const db: relationalStore.RdbStore = await openBackupTestDb();
      try {
        db.executeSync("CREATE TRIGGER backup_test_reject BEFORE INSERT ON articles WHEN NEW.id = 'a1' " +
          "BEGIN SELECT RAISE(ABORT, 'backup test write failure'); END");
        const articles: BackupArticle[] = [];
        for (let i = 0; i < BACKUP_BATCH_SIZE + 1; i += 1) {
          articles.push(new BackupArticle('a' + i.toString(), 'feed'));
        }
        const repository: ArticleBackupRepository = new ArticleBackupRepository(db);
        const result: BackupMergeCount = await repository.mergeArticlesForBackup(articles, ['feed']);
        expect(result.failed).assertEqual(BACKUP_BATCH_SIZE);
        expect(result.added).assertEqual(1);
        expect(result.updated).assertEqual(0);
        expect(articleCount(db)).assertEqual(1);
        db.executeSync('DROP TRIGGER backup_test_reject');
        const retry: BackupMergeCount = await repository.mergeArticlesForBackup(articles, ['feed']);
        expect(retry.failed).assertEqual(0);
        expect(retry.added).assertEqual(BACKUP_BATCH_SIZE);
        expect(retry.updated).assertEqual(1);
        expect(articleCount(db)).assertEqual(BACKUP_BATCH_SIZE + 1);
      } finally {
        db.executeSync('DROP TRIGGER IF EXISTS backup_test_reject');
        db.executeSync('DELETE FROM articles');
        db.close();
      }
    });

    it('missing_store_reports_failure_instead_of_empty_success', 0, async () => {
      const repository: ArticleBackupRepository = new ArticleBackupRepository(undefined);
      const result: BackupMergeCount = await repository.mergeArticlesForBackup([new BackupArticle('a', 'feed')], ['feed']);
      expect(result.failed).assertEqual(1);
    });

    it('export_parse_merge_preserves_forever_and_supported_retention', 0, () => {
      const values: number[] = [-1, 0, 30, 90, 365];
      for (let i = 0; i < values.length; i += 1) {
        const feed: FeedSource = new FeedSource('https://keep.test/rss', 'Keep', 'https://keep.test/rss', '');
        feed.retentionDays = values[i];
        const doc: BackupDocument = new BackupDocument();
        doc.feeds = [sanitizeFeed(feed)];
        const restored: BackupDocument | undefined = parse(serialize(doc));
        expect(restored !== undefined).assertTrue();
        if (restored !== undefined) {
          expect(restored.feeds[0].retentionDays).assertEqual(values[i]);
          expect(mergeFeedsForBackup([], restored.feeds)[0].retentionDays).assertEqual(values[i]);
        }
      }
    });

    it('invalid_retention_does_not_become_forever', 0, () => {
      const doc: BackupDocument = new BackupDocument();
      doc.feeds = [new BackupFeed('https://keep.test/rss')];
      doc.feeds[0].retentionDays = -2;
      const restored: BackupDocument | undefined = parse(serialize(doc));
      expect(restored !== undefined).assertTrue();
      if (restored !== undefined) {
        expect(restored.feeds[0].retentionDays).assertEqual(0);
      }
    });
  });
}
