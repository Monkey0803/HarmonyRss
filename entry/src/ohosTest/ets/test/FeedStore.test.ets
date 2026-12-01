/*
 * FeedStore.test.ets — 订阅源落盘的旧记录兼容与脏值归一。
 *
 * 覆盖：旧记录缺新字段回退默认（启用 / 跟随全局）、非法枚举与负数归一、编码往返不丢新字段。
 */

import { describe, it, expect } from '@ohos/hypium';
import {
  decodeFeedRecords,
  encodeFeeds,
  FeedLoadAction,
  mergeMissingFeeds,
  planFeedLoad
} from '../../../main/ets/service/FeedStore';
import { FeedSource } from '../../../main/ets/model/Feed';
import { FullTextMode, TriState } from '../../../main/ets/common/constants/SettingsConstants';
import { FeedError } from '../../../main/ets/common/constants/RssConstants';

/** 旧版本（无单源设置字段）的落盘记录。 */
const LEGACY_JSON: string =
  '[{"title":"少数派","url":"https://sspai.com/feed","siteUrl":"https://sspai.com",' +
  '"group":"科技","etag":"W/1","lastModified":"Tue, 01 Jan 2026 00:00:00 GMT"}]';

export default function feedStoreTest() {
  describe('FeedStore', () => {
    it('legacy_record_uses_defaults', 0, () => {
      const feeds: FeedSource[] = decodeFeedRecords(LEGACY_JSON);
      expect(feeds.length).assertEqual(1);
      const feed: FeedSource = feeds[0];
      expect(feed.title).assertEqual('少数派');
      expect(feed.url).assertEqual('https://sspai.com/feed');
      expect(feed.group).assertEqual('科技');
      expect(feed.etag).assertEqual('W/1');
      // 新字段：旧记录一律回退默认，且不会被误停用。
      expect(feed.enabled).assertTrue();
      expect(feed.fetchIntervalMinutes).assertEqual(0);
      expect(feed.fullTextMode).assertEqual(FullTextMode.GLOBAL);
      expect(feed.retentionDays).assertEqual(0);
      expect(feed.notify).assertEqual(TriState.GLOBAL);
      expect(feed.markReadOnScroll).assertEqual(TriState.GLOBAL);
      expect(feed.failureCount).assertEqual(0);
      expect(feed.lastUpdated).assertEqual(0);
      expect(feed.lastErrorCode).assertEqual(FeedError.NONE);
      expect(feed.iconUrl).assertEqual('');
    });

    it('dirty_values_normalized', 0, () => {
      const json: string =
        '[{"title":"x","url":"https://x.com/feed","siteUrl":"","group":"","etag":"","lastModified":"",' +
        '"enabled":true,"fetchIntervalMinutes":7,"fullTextMode":"weird","retentionDays":42,' +
        '"notify":"yes","markReadOnScroll":"maybe","failureCount":-3,"lastUpdated":-9}]';
      const feeds: FeedSource[] = decodeFeedRecords(json);
      expect(feeds.length).assertEqual(1);
      const feed: FeedSource = feeds[0];
      expect(feed.fetchIntervalMinutes).assertEqual(0);
      expect(feed.fullTextMode).assertEqual(FullTextMode.GLOBAL);
      expect(feed.retentionDays).assertEqual(0);
      expect(feed.notify).assertEqual(TriState.GLOBAL);
      expect(feed.markReadOnScroll).assertEqual(TriState.GLOBAL);
      expect(feed.failureCount).assertEqual(0);
      expect(feed.lastUpdated).assertEqual(0);
    });

    it('valid_new_fields_kept', 0, () => {
      const json: string =
        '[{"title":"x","url":"https://x.com/feed","siteUrl":"","group":"","etag":"","lastModified":"",' +
        '"enabled":false,"fetchIntervalMinutes":60,"fullTextMode":"always","retentionDays":30,' +
        '"notify":"off","markReadOnScroll":"on","failureCount":3,"lastUpdated":1700000000000}]';
      const feed: FeedSource = decodeFeedRecords(json)[0];
      expect(feed.enabled).assertFalse();
      expect(feed.fetchIntervalMinutes).assertEqual(60);
      expect(feed.fullTextMode).assertEqual(FullTextMode.ALWAYS);
      expect(feed.retentionDays).assertEqual(30);
      expect(feed.notify).assertEqual(TriState.OFF);
      expect(feed.markReadOnScroll).assertEqual(TriState.ON);
      expect(feed.failureCount).assertEqual(3);
      expect(feed.lastUpdated).assertEqual(1700000000000);
    });

    it('drops_record_without_url', 0, () => {
      const json: string = '[{"title":"no url","url":"   "},{"title":"ok","url":"https://a.com/rss"}]';
      const feeds: FeedSource[] = decodeFeedRecords(json);
      expect(feeds.length).assertEqual(1);
      expect(feeds[0].url).assertEqual('https://a.com/rss');
    });

    it('encode_decode_roundtrip', 0, () => {
      const feed: FeedSource = new FeedSource('https://a.com/rss', 'A', 'https://a.com/rss', 'https://a.com', 'g');
      feed.enabled = false;
      feed.fetchIntervalMinutes = 180;
      feed.fullTextMode = FullTextMode.NEVER;
      feed.retentionDays = -1;
      feed.notify = TriState.ON;
      feed.markReadOnScroll = TriState.ON;
      feed.failureCount = 2;
      feed.lastError = 'network: connection refused';
      feed.lastErrorCode = FeedError.NETWORK_ERROR;
      feed.lastUpdated = 1700000000001;
      feed.iconUrl = 'https://fixture.invalid/icon.png';
      const restored: FeedSource = decodeFeedRecords(encodeFeeds([feed]))[0];
      expect(restored.enabled).assertFalse();
      expect(restored.fetchIntervalMinutes).assertEqual(180);
      expect(restored.fullTextMode).assertEqual(FullTextMode.NEVER);
      // -1 = 该源永久保留。
      expect(restored.retentionDays).assertEqual(-1);
      expect(restored.notify).assertEqual(TriState.ON);
      expect(restored.markReadOnScroll).assertEqual(TriState.ON);
      expect(restored.failureCount).assertEqual(2);
      expect(restored.lastErrorCode).assertEqual(FeedError.NETWORK_ERROR);
      expect(restored.lastUpdated).assertEqual(1700000000001);
      expect(restored.iconUrl).assertEqual('https://fixture.invalid/icon.png');
    });

    it('rejects_non_http_icon', 0, () => {
      const json: string =
        '[{"title":"x","url":"https://fixture.invalid/feed","siteUrl":"","group":"","etag":"",' +
        '"lastModified":"","iconUrl":"file:///tmp/icon.png"}]';
      expect(decodeFeedRecords(json)[0].iconUrl).assertEqual('');
    });

    it('old_raw_error_uses_localizable_fallback', 0, () => {
      const json: string = '[{"title":"x","url":"https://x.com/rss","lastError":"[object Object]network"}]';
      const feed: FeedSource = decodeFeedRecords(json)[0];
      expect(feed.lastErrorCode).assertEqual(FeedError.FETCH_FAILED);
    });

    it('malformed_json_returns_empty', 0, () => {
      expect(decodeFeedRecords('not json').length).assertEqual(0);
      expect(decodeFeedRecords('').length).assertEqual(0);
    });

    // ---------- 加载决策：库空不再复活旧数据 ----------

    it('plan_db_has_rows_wins', 0, () => {
      expect(planFeedLoad(true, 3, true, false, 5, true)).assertEqual(FeedLoadAction.DB);
    });

    it('plan_empty_db_after_migration_is_empty', 0, () => {
      // 用户删光后重启：库空 + 已迁移 → 即使偏好库还有旧副本也不回灌。
      expect(planFeedLoad(true, 0, true, false, 5, true)).assertEqual(FeedLoadAction.EMPTY);
      expect(planFeedLoad(true, 0, true, false, 0, true)).assertEqual(FeedLoadAction.EMPTY);
    });

    it('plan_first_upgrade_imports_legacy', 0, () => {
      expect(planFeedLoad(true, 0, false, false, 2, true)).assertEqual(FeedLoadAction.LEGACY);
    });

    it('plan_dirty_mirror_is_imported', 0, () => {
      // 上次写库失败（镜像比库新）且库为空：开库后先把镜像补回来。
      expect(planFeedLoad(true, 0, true, true, 3, true)).assertEqual(FeedLoadAction.LEGACY);
      // 库里有数据时直接以库为准，缺的订阅由 mergeMissingFeeds 补。
      expect(planFeedLoad(true, 2, true, true, 3, true)).assertEqual(FeedLoadAction.DB);
    });

    it('plan_first_run_seeds_defaults', 0, () => {
      expect(planFeedLoad(true, 0, false, false, 0, true)).assertEqual(FeedLoadAction.SEED);
      expect(planFeedLoad(true, 0, false, false, 0, false)).assertEqual(FeedLoadAction.EMPTY);
    });

    it('plan_db_unavailable_uses_legacy_only', 0, () => {
      expect(planFeedLoad(false, 0, true, false, 4, true)).assertEqual(FeedLoadAction.LEGACY);
      expect(planFeedLoad(false, 0, true, false, 0, true)).assertEqual(FeedLoadAction.EMPTY);
      expect(planFeedLoad(false, 0, false, false, 0, true)).assertEqual(FeedLoadAction.SEED);
    });

    // ---------- 镜像回灌：只补缺，不覆盖库 ----------

    it('merge_missing_feeds_adds_only_absent', 0, () => {
      const local: FeedSource[] = [
        new FeedSource('https://a.com/rss', 'A(本地改名)', 'https://a.com/rss', '')
      ];
      const mirror: FeedSource[] = [
        new FeedSource('https://a.com/rss', 'A(旧标题)', 'https://a.com/rss', ''),
        new FeedSource('https://b.com/rss', 'B', 'https://b.com/rss', '')
      ];
      const merged: FeedSource[] = mergeMissingFeeds(local, mirror);
      expect(merged.length).assertEqual(2);
      // 库里的同址订阅优先，不被旧镜像覆盖标题。
      expect(merged[0].title).assertEqual('A(本地改名)');
      expect(merged[1].url).assertEqual('https://b.com/rss');
    });

    it('merge_missing_feeds_ignores_empty_and_duplicate', 0, () => {
      const local: FeedSource[] = [];
      const mirror: FeedSource[] = [
        new FeedSource('', '', '', ''),
        new FeedSource('https://a.com/rss', 'A', 'https://a.com/rss', ''),
        new FeedSource('https://a.com/rss', 'A2', 'https://a.com/rss', '')
      ];
      const merged: FeedSource[] = mergeMissingFeeds(local, mirror);
      expect(merged.length).assertEqual(1);
      expect(merged[0].title).assertEqual('A');
    });
  });
}
