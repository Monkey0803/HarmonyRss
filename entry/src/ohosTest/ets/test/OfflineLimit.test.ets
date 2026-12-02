/* 使用真实文章数据库和缩小的容量阈值，验证超限后回滚正文缓存。 */
import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { Article, FeedSource } from '../../../main/ets/model/Feed';
import { appSettings } from '../../../main/ets/model/AppSettings';
import { FullTextMode } from '../../../main/ets/common/constants/SettingsConstants';
import { articleDatabase, articleRepository } from '../../../main/ets/service/ArticleServices';
import { OfflineDownloadService } from '../../../main/ets/service/OfflineDownloadService';
import { ReaderInlineQueue } from '../../../main/ets/service/ReaderInlineQueue';
import { InlineImagesResult } from '../../../main/ets/service/ImageCache';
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

    it('keeps_text_cache_when_deferred_image_would_cross_total_budget', 0, async () => {
      const injected: common.UIAbilityContext | undefined = TestContext.value;
      const context: common.Context = injected !== undefined
        ? injected : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      await articleDatabase.open(context);
      const baseline: number = await articleRepository.offlineCacheBytes();
      const id: string = 'offline-inline-limit-' + Date.now().toString();
      const url: string = 'https://example.com/inline-budget.png';
      const fresh: string = '<p>Cached text remains available.</p><img src="' + url + '">';
      const textMarker: string = '<!--hrv9t-->';
      const token: string = textMarker + fresh;
      const inlined: string = fresh.split(url).join('data:image/png;base64,' + 'A'.repeat(512));
      const full: string = '<!--hrv9-->' + inlined;
      const encoder: util.TextEncoder = new util.TextEncoder();
      const smallLimit: number = baseline + encoder.encodeInto(token).length + 8;
      const largeLimit: number = baseline + encoder.encodeInto(full).length + 8;
      const article: Article = new Article(id, 'offline-inline-test', 'Inline limit', 'Cached text',
        'https://example.com/inline-limit/' + id, '', '', Date.now());
      article.readerHtml = token;
      articleRepository.insertNew([article]);
      articleRepository.setReaderHtml(id, token, 'Cached text remains available.');
      const persist = (item: Article, fragment: string, plain: string): void => {
        item.readerHtml = fragment;
        articleRepository.setReaderHtml(item.id, fragment, plain);
      };
      const markerFor = (): string => '<!--hrv9-->';
      const inline = async (): Promise<InlineImagesResult> => new InlineImagesResult(inlined, 0, 0, 1);
      try {
        expect(articleRepository.canReplaceReaderHtmlWithinBudget(id, token, full, smallLimit)).assertFalse();
        const limited: ReaderInlineQueue = new ReaderInlineQueue(persist, markerFor, textMarker,
          smallLimit, inline);
        limited.schedule(article, fresh, 'Cached text remains available.');
        await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 2500); });
        expect(await articleRepository.offlineState(id)).assertEqual('text');
        expect(await articleRepository.offlineCacheBytes()).assertEqual(baseline + encoder.encodeInto(token).length);
        const allowed: ReaderInlineQueue = new ReaderInlineQueue(persist, markerFor, textMarker,
          largeLimit, inline);
        allowed.schedule(article, fresh, 'Cached text remains available.');
        await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 2500); });
        expect(await articleRepository.offlineState(id)).assertEqual('full');
        expect(await articleRepository.offlineCacheBytes()).assertEqual(baseline + encoder.encodeInto(full).length);
      } finally {
        articleRepository.deleteMany([id]);
      }
    });

    it('rolls_back_deferred_image_after_concurrent_cache_growth', 0, async () => {
      const injected: common.UIAbilityContext | undefined = TestContext.value;
      const context: common.Context = injected !== undefined
        ? injected : abilityDelegatorRegistry.getAbilityDelegator().getAppContext();
      await articleDatabase.open(context);
      const baseline: number = await articleRepository.offlineCacheBytes();
      const stamp: string = Date.now().toString();
      const id: string = 'offline-inline-race-' + stamp;
      const otherId: string = 'offline-inline-other-' + stamp;
      const fresh: string = '<p>Text survives late cache growth.</p><img src="https://example.com/race.png">';
      const token: string = '<!--hrv9t-->' + fresh;
      const inlined: string = fresh.split('https://example.com/race.png')
        .join('data:image/png;base64,' + 'B'.repeat(512));
      const full: string = '<!--hrv9-->' + inlined;
      const fullBytes: number = new util.TextEncoder().encodeInto(full).length;
      const tokenBytes: number = new util.TextEncoder().encodeInto(token).length;
      const maxBytes: number = baseline + fullBytes + 5;
      const article: Article = new Article(id, 'offline-inline-test', 'Race target', 'Race target',
        'https://example.com/inline-race/' + stamp, '', '', Date.now());
      const other: Article = new Article(otherId, 'offline-inline-test', 'Other target', 'Other target',
        'https://example.com/inline-other/' + stamp, '', '', Date.now());
      article.readerHtml = token;
      articleRepository.insertNew([article, other]);
      articleRepository.setReaderHtml(id, token, 'Text survives late cache growth.');
      try {
        const queue: ReaderInlineQueue = new ReaderInlineQueue(
          (item: Article, fragment: string, plain: string): void => {
            item.readerHtml = fragment;
            articleRepository.setReaderHtml(item.id, fragment, plain);
            if (fragment === full) {
              articleRepository.setReaderHtml(otherId, '0123456789', '');
            }
          },
          (): string => '<!--hrv9-->', '<!--hrv9t-->', maxBytes,
          async (): Promise<InlineImagesResult> => new InlineImagesResult(inlined, 0, 0, 1));
        queue.schedule(article, fresh, 'Text survives late cache growth.');
        await new Promise<void>((resolve: () => void) => { setTimeout(resolve, 2500); });
        expect(await articleRepository.offlineState(id)).assertEqual('text');
        expect(await articleRepository.offlineCacheBytes()).assertEqual(baseline + tokenBytes + 10);
        expect(articleRepository.isReaderCacheWithinBudget(maxBytes)).assertTrue();
      } finally {
        articleRepository.deleteMany([id, otherId]);
      }
    });
  });
}
