/* 使用真实文章数据库和缩小的容量阈值，验证超限后回滚正文缓存。 */
import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { Article, FeedSource } from '../../../main/ets/model/Feed';
import { appSettings } from '../../../main/ets/model/AppSettings';
import { FullTextMode } from '../../../main/ets/common/constants/SettingsConstants';
import { ArticleDbConstants } from '../../../main/ets/common/constants/RssConstants';
import { articleDatabase, articleRepository } from '../../../main/ets/service/ArticleServices';
import { OfflineDownloadService } from '../../../main/ets/service/OfflineDownloadService';
import { TestContext } from './TestContext';

export default function offlineLimitTest() {
  describe('OfflineLimit', () => {
    it('rolls_back_article_that_exceeds_total_budget', 0, async () => {
      const injected: common.UIAbilityContext | undefined = TestContext.value;
      const context: common.Context = injected !== undefined
        ? injected : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      await articleDatabase.open(context);
      const baseline: number = await articleRepository.offlineCacheBytes();
      const id: string = 'offline-limit-test-' + Date.now().toString();
      const body: string = '<article><h1>Offline limit</h1><p>' +
        'This article has enough original text to exercise the reader cache budget. '.repeat(50) +
        '</p><p>Second paragraph for full feed content.</p></article>';
      const article: Article = new Article(id, 'offline-limit-test', 'Offline limit test', 'Large article',
        'https://example.com/offline-limit/' + id, '', '', Date.now(), '', '', body);
      articleRepository.insertNew([article]);
      try {
        const service: OfflineDownloadService = new OfflineDownloadService(baseline + 200);
        expect(await service.prepareArticle(id, FullTextMode.NEVER)).assertEqual('none');
        expect(service.atLimit).assertTrue();
        expect(await articleRepository.offlineState(id)).assertEqual('none');
        expect(await articleRepository.offlineCacheBytes() <= baseline + 200).assertTrue();
        await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 2300); });
        expect(await articleRepository.offlineState(id)).assertEqual('none');
      } finally {
        articleRepository.deleteMany([id]);
      }
    });

    it('stops_batch_after_rolling_back_oversized_article', 0, async () => {
      const injected: common.UIAbilityContext | undefined = TestContext.value;
      const context: common.Context = injected !== undefined
        ? injected : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      await articleDatabase.open(context);
      const baseline: number = await articleRepository.offlineCacheBytes();
      const id: string = 'offline-batch-limit-test-' + Date.now().toString();
      const feedId: string = 'offline-batch-limit-feed';
      const body: string = '<article><h1>Offline limit</h1><p>' +
        'This article has enough original text to exercise the reader cache budget. '.repeat(50) +
        '</p><p>Second paragraph for full feed content.</p></article>';
      const article: Article = new Article(id, feedId, 'Offline limit test', 'Large article',
        'https://example.com/offline-limit/' + id, '', '', Date.now(), '', '', body);
      const feed: FeedSource = new FeedSource(feedId, 'Offline limit test',
        'https://example.com/offline-limit/feed', 'https://example.com');
      const selected: string[] = appSettings.offlineFeedIds;
      appSettings.offlineFeedIds = [feedId];
      articleRepository.insertNew([article]);
      try {
        const service: OfflineDownloadService = new OfflineDownloadService(baseline + 200);
        await service.prepare([feed], true);
        expect(service.atLimit).assertTrue();
        expect(service.completed).assertEqual(0);
        expect(await articleRepository.offlineState(id)).assertEqual('none');
        expect(await articleRepository.offlineCacheBytes() <= baseline + 200).assertTrue();
      } finally {
        appSettings.offlineFeedIds = selected;
        articleRepository.deleteMany([id]);
      }
    });

    it('production_200mb_boundary_rolls_back_next_article', 0, async () => {
      const injected: common.UIAbilityContext | undefined = TestContext.value;
      const context: common.Context = injected !== undefined
        ? injected : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      await articleDatabase.open(context);
      const config: relationalStore.StoreConfig = {
        name: ArticleDbConstants.DB_NAME,
        securityLevel: relationalStore.SecurityLevel.S1
      };
      const store: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
      const limit: number = 200 * 1024 * 1024;
      const baseline: number = await articleRepository.offlineCacheBytes();
      expect(baseline < limit - 1024 * 1024).assertTrue();
      const stamp: string = Date.now().toString();
      const fillerId: string = 'offline-200mb-filler-' + stamp;
      const targetId: string = 'offline-200mb-target-' + stamp;
      const filler: Article = new Article(fillerId, 'offline-200mb-test', 'Limit test', 'Filler',
        'https://example.com/offline-limit/filler/' + stamp, '', '', Date.now());
      const body: string = '<article><h1>Boundary target</h1><p>' +
        'A long article used to cross the remaining cache capacity. '.repeat(60) +
        '</p><p>The second paragraph must remain absent after rollback.</p></article>';
      const target: Article = new Article(targetId, 'offline-200mb-test', 'Limit test', 'Target',
        'https://example.com/offline-limit/target/' + stamp, '', '', Date.now(), '', '', body);
      articleRepository.insertNew([filler, target]);
      try {
        const fillerBytes: number = limit - baseline - 256;
        await store.executeSql('UPDATE ' + ArticleDbConstants.TABLE_ARTICLES +
          ' SET reader_html = CAST(zeroblob(?) AS TEXT) WHERE id = ?', [fillerBytes, fillerId]);
        expect(await articleRepository.offlineCacheBytes()).assertEqual(limit - 256);
        const service: OfflineDownloadService = new OfflineDownloadService();
        expect(await service.prepareArticle(targetId, FullTextMode.NEVER)).assertEqual('none');
        expect(service.atLimit).assertTrue();
        expect(await articleRepository.offlineState(targetId)).assertEqual('none');
        expect(await articleRepository.offlineCacheBytes()).assertEqual(limit - 256);
      } finally {
        articleRepository.deleteMany([targetId, fillerId]);
        expect(await articleRepository.offlineCacheBytes()).assertEqual(baseline);
        await store.executeSql('VACUUM');
      }
    });
  });
}
