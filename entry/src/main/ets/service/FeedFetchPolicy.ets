/* 前台与后台共用的源级调度、失败退避和健康状态更新；不发请求、不读库。 */
import { FeedSource } from '../model/Feed';
import { FeedError } from '../common/constants/RssConstants';

const MINUTE_MS: number = 60 * 1000;
const BASE_RETRY_MS: number = 5 * MINUTE_MS;
const MAX_RETRY_MS: number = 24 * 60 * MINUTE_MS;

export function feedRetryDelayMs(failures: number): number {
  if (!Number.isFinite(failures) || failures <= 0) {
    return 0;
  }
  return Math.min(MAX_RETRY_MS, BASE_RETRY_MS * Math.pow(2, Math.min(9, Math.floor(failures) - 1)));
}

export function feedFetchInterval(feed: FeedSource, globalMinutes: number): number {
  return feed.fetchIntervalMinutes > 0 ? feed.fetchIntervalMinutes : globalMinutes;
}

/** 绝对的最早自动抓取时刻；旧记录无失败时间时允许一次探测，时钟回拨也允许探测恢复。 */
export function nextFeedFetchAt(feed: FeedSource, globalMinutes: number, now: number = Date.now()): number {
  const minutes: number = feedFetchInterval(feed, globalMinutes);
  if (!feed.enabled || !Number.isFinite(minutes) || minutes <= 0) {
    return 0;
  }
  const normal: number = feed.lastUpdated > 0 && feed.lastUpdated <= now
    ? feed.lastUpdated + minutes * MINUTE_MS : 0;
  const retry: number = feed.lastAttemptAt > 0 && feed.lastAttemptAt <= now
    ? feed.lastAttemptAt + feedRetryDelayMs(feed.failureCount) : 0;
  return Math.max(normal, retry);
}

export function isFeedFetchDue(feed: FeedSource, globalMinutes: number, force: boolean = false,
  now: number = Date.now()): boolean {
  if (!feed.enabled) {
    return false;
  }
  if (force) {
    return true;
  }
  const minutes: number = feedFetchInterval(feed, globalMinutes);
  return Number.isFinite(minutes) && minutes > 0 && now >= nextFeedFetchAt(feed, globalMinutes, now);
}

export function recordFeedSuccess(feed: FeedSource, now: number = Date.now()): void {
  feed.lastAttemptAt = now;
  feed.lastUpdated = now;
  feed.failureCount = 0;
  feed.lastError = '';
  feed.lastErrorCode = FeedError.NONE;
}

export function recordFeedFailure(feed: FeedSource, message: string, code: FeedError,
  now: number = Date.now()): void {
  feed.lastAttemptAt = now;
  feed.failureCount = Math.min(1000000, Math.max(0, feed.failureCount) + 1);
  feed.lastError = message;
  feed.lastErrorCode = code;
}

/** 冷启动保留健康源即时更新；失败源仍遵守已持久化的退避及有效自动间隔。 */
export function isFeedStartupFetchDue(feed: FeedSource, globalMinutes: number,
  now: number = Date.now()): boolean {
  if (!feed.enabled) {
    return false;
  }
  if (feed.failureCount <= 0) {
    return true;
  }
  const retryAt: number = feed.lastAttemptAt > 0 && feed.lastAttemptAt <= now
    ? feed.lastAttemptAt + feedRetryDelayMs(feed.failureCount) : 0;
  return now >= Math.max(retryAt, nextFeedFetchAt(feed, globalMinutes, now));
}
