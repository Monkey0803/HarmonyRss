/* 独立 RDB 验证回执版本与分页完整性，不修改用户发件箱。 */
import { describe, it, expect } from '@ohos/hypium';
import { common } from '@kit.AbilityKit';
import { TestContext } from './TestContext';
import { relationalStore } from '@kit.ArkData';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { OutboxItem, RemoteIdPage } from '../../../main/ets/model/Remote';
import { RemoteOutboxStore } from '../../../main/ets/service/RemoteOutboxStore';
import { SQL_CREATE_SYNC_OUTBOX } from '../../../main/ets/service/ArticleSchema';
import { collectRemoteIds, RemoteIdSnapshot } from '../../../main/ets/service/remote/RemoteStateTransfer';
import { ArticleRepository } from '../../../main/ets/service/ArticleRepository';
import { Article } from '../../../main/ets/model/Feed';
import { parse } from '../../../main/ets/service/SearchQueryParser';
import { SearchPage } from '../../../main/ets/model/Search';
import { aiCacheKey } from '../../../main/ets/service/AiTranslationProtocol';

class CorrectnessOutbox extends RemoteOutboxStore {
  private connection: relationalStore.RdbStore;
  constructor(connection: relationalStore.RdbStore) {
    super();
    this.connection = connection;
  }
  protected db(): relationalStore.RdbStore | undefined {
    return this.connection;
  }
}

export default function functionalCorrectnessTest(): void {
  describe('FunctionalCorrectness', () => {
    it('ack_and_failure_only_apply_to_the_sent_version', 0, async () => {
      const config: relationalStore.StoreConfig = {
        name: 'functional_correctness_test.db', securityLevel: relationalStore.SecurityLevel.S1
      };
      const context: common.Context = TestContext.value ??
        abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const db: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
      db.executeSync(SQL_CREATE_SYNC_OUTBOX);
      const outbox: CorrectnessOutbox = new CorrectnessOutbox(db);
      await outbox.clearOutbox();
      try {
        outbox.enqueueState('version-test', true, undefined);
        const sent: OutboxItem[] = await outbox.pendingItems(10);
        outbox.enqueueState('version-test', false, true);
        await outbox.ackItems(sent);
        await outbox.failItem(sent[0], 'old failure');
        const newer: OutboxItem[] = await outbox.pendingItems(10);
        expect(newer.length).assertEqual(1);
        expect(newer[0].updatedAt > sent[0].updatedAt).assertTrue();
        expect(newer[0].readValue).assertFalse();
        expect(newer[0].starredValue).assertTrue();
        expect(newer[0].retries).assertEqual(0);
        await outbox.ackItems(newer);
        expect(outbox.pendingArticleIds().size).assertEqual(0);
      } finally {
        await outbox.clearOutbox();
        db.close();
      }
    });

    it('protects_more_than_one_push_batch', 0, async () => {
      const config: relationalStore.StoreConfig = {
        name: 'functional_correctness_test.db', securityLevel: relationalStore.SecurityLevel.S1
      };
      const context: common.Context = TestContext.value ??
        abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const db: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
      db.executeSync(SQL_CREATE_SYNC_OUTBOX);
      const outbox: CorrectnessOutbox = new CorrectnessOutbox(db);
      await outbox.clearOutbox();
      try {
        for (let i = 0; i < 2005; i += 1) {
          outbox.enqueueState('pending-' + i.toString(), false, true);
        }
        expect((await outbox.pendingItems(2000)).length).assertEqual(2000);
        expect(outbox.pendingArticleIds().size).assertEqual(2005);
        expect(outbox.pendingArticleIds().has('pending-2004')).assertTrue();
      } finally {
        await outbox.clearOutbox();
        db.close();
      }
    });

    it('twenty_pages_with_continuation_is_incomplete', 0, async () => {
      let calls: number = 0;
      const snapshot: RemoteIdSnapshot = await collectRemoteIds(async (): Promise<RemoteIdPage> => {
        calls += 1;
        return new RemoteIdPage(['id-' + calls.toString()], 'next-' + calls.toString());
      });
      expect(calls).assertEqual(20);
      expect(snapshot.complete).assertFalse();
      expect(snapshot.ids.size).assertEqual(20);
    });

    it('last_page_and_loop_have_distinct_completeness', 0, async () => {
      let calls: number = 0;
      const complete: RemoteIdSnapshot = await collectRemoteIds(async (): Promise<RemoteIdPage> => {
        calls += 1;
        return new RemoteIdPage(['id-' + calls.toString()], calls === 20 ? '' : calls.toString());
      });
      expect(complete.complete).assertTrue();
      calls = 0;
      const loop: RemoteIdSnapshot = await collectRemoteIds(async (): Promise<RemoteIdPage> => {
        calls += 1;
        return new RemoteIdPage(['same'], 'loop');
      });
      expect(loop.complete).assertFalse();
      expect(calls).assertEqual(2);
    });

    it('search_keeps_full_results_while_indexes_are_rebuilding', 0, async () => {
      const context: common.Context = TestContext.value ??
        abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      const repository: ArticleRepository = new ArticleRepository('correctness_search_test.db');
      await repository.open(context);
      const ids: string[] = ['rebuild-a', 'rebuild-b', 'rebuild-c'];
      repository.deleteMany(ids);
      const articles: Article[] = ids.map((id: string): Article => new Article(id, 'rebuild-feed',
        'Rebuild', '鸿蒙 harmony ' + id, 'https://example.com/' + id, '鸿蒙 summary', '', Date.now()));
      repository.insertNew(articles);
      try {
        const inFlightMain: Promise<SearchPage> = repository.search(parse('harmony'), 0, 30);
        const rebuildingMain: Promise<void> = repository.rebuildSearchIndex(() => {});
        expect(repository.isFtsReady()).assertFalse();
        const duringMainRequest: Promise<SearchPage> = repository.search(parse('harmony'), 0, 30);
        expect((await inFlightMain).hits.length).assertEqual(3);
        const duringMain: SearchPage = await duringMainRequest;
        expect(duringMain.total).assertEqual(3);
        await rebuildingMain;
        expect(repository.isFtsReady()).assertTrue();
        expect((await repository.search(parse('harmony'), 0, 30)).hits.length).assertEqual(3);
        const inFlightCjk: Promise<SearchPage> = repository.search(parse('鸿蒙'), 0, 30);
        const rebuildingCjk: Promise<void> = repository.rebuildCjkIndex(() => {});
        expect(repository.isCjkIndexReady()).assertFalse();
        const duringCjkRequest: Promise<SearchPage> = repository.search(parse('鸿蒙'), 0, 30);
        expect((await inFlightCjk).hits.length).assertEqual(3);
        const duringCjk: SearchPage = await duringCjkRequest;
        expect(duringCjk.total).assertEqual(3);
        await rebuildingCjk;
        expect(repository.isCjkIndexReady()).assertTrue();
        expect((await repository.search(parse('鸿蒙'), 0, 30)).total).assertEqual(3);
      } finally {
        repository.deleteMany(ids);
        repository.getStore()?.close();
      }
    });

    it('cache_key_changes_with_article_content', 0, () => {
      expect(aiCacheKey('a', 'zh', '', '', 'summary') ===
        aiCacheKey('a', 'zh', '', '', 'summary plus full text')).assertFalse();
      expect(aiCacheKey('a', 'zh', '', '', 'same')).assertEqual(aiCacheKey('a', 'zh', '', '', 'same'));
    });
  });
}
