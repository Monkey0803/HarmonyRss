import { describe, it, expect } from '@ohos/hypium';
import { FeedSource } from '../../../main/ets/model/Feed';
import { FeedError } from '../../../main/ets/common/constants/RssConstants';
import { decodeFeedRecords, encodeFeeds } from '../../../main/ets/service/FeedStore';
import { feedRetryDelayMs, isFeedFetchDue, nextFeedFetchAt, recordFeedFailure,
  recordFeedSuccess } from '../../../main/ets/service/FeedFetchPolicy';

const NOW: number = 100000000;
const MINUTE: number = 60000;
function source(): FeedSource {
  return new FeedSource('policy-test', 'Policy', 'https://example.com/feed', '');
}
export default function feedFetchPolicyTest() {
  describe('FeedFetchPolicy', () => {
    it('exponential_delay_is_capped_at_one_day', 0, () => {
      expect(feedRetryDelayMs(0)).assertEqual(0);
      expect(feedRetryDelayMs(1)).assertEqual(5 * MINUTE);
      expect(feedRetryDelayMs(2)).assertEqual(10 * MINUTE);
      expect(feedRetryDelayMs(3)).assertEqual(20 * MINUTE);
      expect(feedRetryDelayMs(10)).assertEqual(1440 * MINUTE);
      expect(feedRetryDelayMs(1000000)).assertEqual(1440 * MINUTE);
    });
    it('failure_blocks_automatic_but_manual_retry_bypasses', 0, () => {
      const feed: FeedSource = source();
      recordFeedFailure(feed, '503', FeedError.HTTP_ERROR, NOW);
      expect(isFeedFetchDue(feed, 15, false, NOW + MINUTE)).assertFalse();
      expect(isFeedFetchDue(feed, 15, true, NOW + MINUTE)).assertTrue();
      expect(isFeedFetchDue(feed, 15, false, NOW + 5 * MINUTE)).assertTrue();
      feed.enabled = false;
      expect(isFeedFetchDue(feed, 15, true, NOW + 5 * MINUTE)).assertFalse();
    });
    it('normal_interval_and_backoff_take_later_deadline', 0, () => {
      const feed: FeedSource = source();
      recordFeedSuccess(feed, NOW - MINUTE);
      recordFeedFailure(feed, '503', FeedError.HTTP_ERROR, NOW);
      expect(nextFeedFetchAt(feed, 60, NOW)).assertEqual(NOW + 59 * MINUTE);
      feed.failureCount = 6;
      expect(nextFeedFetchAt(feed, 60, NOW)).assertEqual(NOW + 160 * MINUTE);
    });
    it('valid_or_304_success_resets_health_and_keeps_normal_interval', 0, () => {
      const feed: FeedSource = source();
      recordFeedFailure(feed, '503', FeedError.HTTP_ERROR, NOW - MINUTE);
      recordFeedSuccess(feed, NOW);
      expect(feed.failureCount).assertEqual(0);
      expect(feed.lastError).assertEqual('');
      expect(feed.lastErrorCode).assertEqual(FeedError.NONE);
      expect(nextFeedFetchAt(feed, 15, NOW)).assertEqual(NOW + 15 * MINUTE);
    });
    it('legacy_failure_without_attempt_can_probe', 0, () => {
      const feed: FeedSource = source();
      feed.failureCount = 200;
      expect(isFeedFetchDue(feed, 15, false, NOW)).assertTrue();
    });
    it('clock_rollback_does_not_block_forever', 0, () => {
      const feed: FeedSource = source();
      recordFeedSuccess(feed, NOW + MINUTE);
      recordFeedFailure(feed, '503', FeedError.HTTP_ERROR, NOW + MINUTE);
      expect(isFeedFetchDue(feed, 15, false, NOW)).assertTrue();
    });
    it('global_disabled_and_source_override_are_respected', 0, () => {
      const feed: FeedSource = source();
      expect(isFeedFetchDue(feed, 0, false, NOW)).assertFalse();
      feed.fetchIntervalMinutes = 30;
      expect(isFeedFetchDue(feed, 0, false, NOW)).assertTrue();
    });
    it('restart_mirror_retains_attempt_and_backoff', 0, () => {
      const feed: FeedSource = source();
      recordFeedFailure(feed, '503', FeedError.HTTP_ERROR, NOW);
      const restored: FeedSource = decodeFeedRecords(encodeFeeds([feed]))[0];
      expect(restored.lastAttemptAt).assertEqual(NOW);
      expect(isFeedFetchDue(restored, 15, false, NOW + MINUTE)).assertFalse();
    });
  });
}
