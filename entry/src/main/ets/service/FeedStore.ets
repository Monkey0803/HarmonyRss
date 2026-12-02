/*
 * FeedStore.ets — 订阅源以 RDB 为准，偏好库保留兼容镜像与迁移标记。
 *
 * 保存订阅地址、设置与本机抓取健康状态；旧 JSON 镜像逐条校验与归一：
 *   - 旧记录缺新字段 → 用默认值（不丢源、不误停用）；
 *   - 脏值（未知枚举 / 负数 / 超大天数）→ 回退到默认 / 跟随全局。
 * 首次运行（读不到值 / 全部非法）时播种内置订阅源。
 */

import { preferences, relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { PreferencesConstants } from '../common/constants/PreferencesConstants';
import { FeedSource } from '../model/Feed';
import { BackupFeed } from '../model/Backup';
import { UrlText } from '../common/utils/UrlText';
import { DedupeKeys } from './DedupeKeys';
import { DEFAULT_FEEDS, FeedSeed } from '../model/DefaultFeeds';
import { FullTextMode, TriState } from '../common/constants/SettingsConstants';
import { ArticleDbConstants, FeedError } from '../common/constants/RssConstants';
import { articleDatabase } from './ArticleServices';

/** 落盘用的扁平结构（新字段可选：旧记录读不到时按默认值处理）。 */
interface FeedRecord {
  title: string;
  url: string;
  siteUrl: string;
  iconUrl?: string;
  group: string;
  etag: string;
  lastModified: string;
  lastUpdated?: number;
  lastAttemptAt?: number;
  lastError?: string;
  lastErrorCode?: string;
  enabled?: boolean;
  fetchIntervalMinutes?: number;
  fullTextMode?: string;
  retentionDays?: number;
  notify?: string;
  markReadOnScroll?: string;
  failureCount?: number;
}

/** 抓取间隔允许的取值（0 = 跟随全局）。 */
const INTERVAL_VALUES: number[] = [0, 15, 30, 60, 180];
/** 源级保留天数允许的取值（0 = 跟随全局；-1 = 该源永久保留）。 */
const RETENTION_VALUES: number[] = [-1, 0, 30, 90, 365];

/** 抓取间隔归一（导出供 FeedViewModel 复用）。 */
export function normalizeFeedInterval(value: number): number {
  for (let i = 0; i < INTERVAL_VALUES.length; i += 1) {
    if (INTERVAL_VALUES[i] === value) {
      return value;
    }
  }
  return 0;
}

/** 源级保留天数归一。 */
export function normalizeFeedRetention(value: number): number {
  for (let i = 0; i < RETENTION_VALUES.length; i += 1) {
    if (RETENTION_VALUES[i] === value) {
      return value;
    }
  }
  return 0;
}

/** 加载决策结果（纯字符串常量，避免字符串枚举在 ArkTS 下的兼容差异）。 */
export class FeedLoadAction {
  /** 库里已有订阅：直接以 RDB 为准。 */
  static readonly DB: string = 'db';
  /** 库空且尚未迁移：先尝试偏好库旧数据。 */
  static readonly LEGACY: string = 'legacy';
  /** 库空、无可迁移数据：播种内置源。 */
  static readonly SEED: string = 'seed';
  /** 库空且已迁移：用户确实删光了，如实返回空。 */
  static readonly EMPTY: string = 'empty';
}

/**
 * 加载决策（纯函数，便于单测）。
 * 关键约束：迁移完成后 RDB 空 = 用户删光，绝不再复活偏好库旧副本或内置种子。
 */
export function planFeedLoad(dbAvailable: boolean, dbCount: number, migrated: boolean,
  mirrorDirty: boolean, legacyCount: number, seedWhenEmpty: boolean): string {
  if (dbAvailable && dbCount > 0) {
    return FeedLoadAction.DB;
  }
  if (!dbAvailable) {
    // 库打不开：镜像/旧副本是唯一数据源；已迁移且镜像干净时按实空处理，不播种。
    if (legacyCount > 0) {
      return FeedLoadAction.LEGACY;
    }
    if (migrated && !mirrorDirty) {
      return FeedLoadAction.EMPTY;
    }
    return seedWhenEmpty ? FeedLoadAction.SEED : FeedLoadAction.EMPTY;
  }
  // 库可用但为空：尚未迁移 / 镜像比库新时才回灌旧数据，否则表示用户删光了。
  if (!migrated || mirrorDirty) {
    if (legacyCount > 0) {
      return FeedLoadAction.LEGACY;
    }
    return seedWhenEmpty ? FeedLoadAction.SEED : FeedLoadAction.EMPTY;
  }
  return FeedLoadAction.EMPTY;
}

/** 全文策略归一。 */
export function normalizeFeedFullTextMode(value: string): string {
  if (value === FullTextMode.AUTO || value === FullTextMode.ALWAYS || value === FullTextMode.NEVER) {
    return value;
  }
  return FullTextMode.GLOBAL;
}

/** 三态归一。 */
export function normalizeFeedTriState(value: string): string {
  if (value === TriState.ON || value === TriState.OFF) {
    return value;
  }
  return TriState.GLOBAL;
}

/** 恢复抓取错误分类；旧记录只有原始错误时按通用错误展示。 */
export function normalizeFeedErrorCode(value: string, hasError: boolean): FeedError {
  if (!hasError) {
    return FeedError.NONE;
  }
  if (value === FeedError.TIMEOUT || value === FeedError.NETWORK_ERROR || value === FeedError.HTTP_ERROR ||
    value === FeedError.EMPTY_RESPONSE || value === FeedError.PARSE_ERROR || value === FeedError.NOT_A_FEED ||
    value === FeedError.FETCH_FAILED) {
    return value as FeedError;
  }
  return FeedError.FETCH_FAILED;
}

/** 把落盘 JSON 解成订阅源（纯函数，便于单测旧记录兼容与脏值归一）。 */
export function decodeFeedRecords(text: string): FeedSource[] {
  const feeds: FeedSource[] = [];
  if (text.length === 0) {
    return feeds;
  }
  try {
    const records: FeedRecord[] = JSON.parse(text) as FeedRecord[];
    for (let i = 0; i < records.length; i += 1) {
      const record: FeedRecord = records[i];
      const url: string = typeof record.url === 'string' ? record.url.trim() : '';
      if (url.length === 0) {
        continue;
      }
      const title: string = typeof record.title === 'string' && record.title.length > 0
        ? record.title
        : url;
      const siteUrl: string = typeof record.siteUrl === 'string' ? record.siteUrl : '';
      const rawIcon: string = typeof record.iconUrl === 'string' ? record.iconUrl.trim() : '';
      const iconUrl: string = rawIcon.startsWith('http://') || rawIcon.startsWith('https://') ? rawIcon : '';
      const group: string = typeof record.group === 'string' ? record.group : '';
      const feed: FeedSource = new FeedSource(url, title, url, siteUrl, group);
      feed.iconUrl = iconUrl;
      // 老数据没有这些字段，读不到就当作「没有校验值 / 从未同步」。
      feed.etag = typeof record.etag === 'string' ? record.etag : '';
      feed.lastModified = typeof record.lastModified === 'string' ? record.lastModified : '';
      feed.lastAttemptAt = typeof record.lastAttemptAt === 'number' && Number.isFinite(record.lastAttemptAt) &&
        record.lastAttemptAt > 0 ? record.lastAttemptAt : 0;
      feed.lastUpdated = typeof record.lastUpdated === 'number' && record.lastUpdated > 0
        ? record.lastUpdated : 0;
      feed.lastError = typeof record.lastError === 'string' ? record.lastError : '';
      feed.lastErrorCode = normalizeFeedErrorCode(
        typeof record.lastErrorCode === 'string' ? record.lastErrorCode : '', feed.lastError.length > 0);
      // 新字段：旧记录一律回退默认（启用以避免升级后「所有源都被停用」）。
      feed.enabled = typeof record.enabled === 'boolean' ? record.enabled : true;
      feed.fetchIntervalMinutes = typeof record.fetchIntervalMinutes === 'number'
        ? normalizeFeedInterval(record.fetchIntervalMinutes) : 0;
      feed.fullTextMode = typeof record.fullTextMode === 'string'
        ? normalizeFeedFullTextMode(record.fullTextMode) : FullTextMode.GLOBAL;
      feed.retentionDays = typeof record.retentionDays === 'number'
        ? normalizeFeedRetention(record.retentionDays) : 0;
      feed.notify = typeof record.notify === 'string' ? normalizeFeedTriState(record.notify) : TriState.GLOBAL;
      feed.markReadOnScroll = typeof record.markReadOnScroll === 'string'
        ? normalizeFeedTriState(record.markReadOnScroll) : TriState.GLOBAL;
      feed.failureCount = typeof record.failureCount === 'number' && record.failureCount > 0
        ? Math.round(record.failureCount) : 0;
      feeds.push(feed);
    }
  } catch (err) {
    // JSON.parse 抛的是 SyntaxError，没有 BusinessError.code；直接拼 code 会在 catch 里二次崩溃。
    const error: BusinessError = err as BusinessError;
    const detail: string = error.message !== undefined ? error.message : 'invalid json';
    console.error('FeedStore.decode failed: ' + detail);
  }
  return feeds;
}

/** 把订阅源编成落盘 JSON（纯函数）。 */
export function encodeFeeds(feeds: FeedSource[]): string {
  const records: FeedRecord[] = [];
  for (let i = 0; i < feeds.length; i += 1) {
    const feed: FeedSource = feeds[i];
    const record: FeedRecord = {
      title: feed.title,
      url: feed.url,
      siteUrl: feed.siteUrl,
      iconUrl: feed.iconUrl,
      group: feed.group,
      etag: feed.etag,
      lastModified: feed.lastModified,
      lastUpdated: feed.lastUpdated,
      lastAttemptAt: feed.lastAttemptAt,
      lastError: feed.lastError,
      lastErrorCode: feed.lastErrorCode,
      enabled: feed.enabled,
      fetchIntervalMinutes: feed.fetchIntervalMinutes,
      fullTextMode: feed.fullTextMode,
      retentionDays: feed.retentionDays,
      notify: feed.notify,
      markReadOnScroll: feed.markReadOnScroll,
      failureCount: feed.failureCount
    };
    records.push(record);
  }
  return JSON.stringify(records);
}

/**
 * 订阅合并键：优先用归一化 URL，归一化失败时退回去空白后的原串 / id。
 * 最后再套一遍跨源去重的 URL 归一（小写 scheme / host、去追踪参数、忽略末尾斜杠），
 * 避免同一订阅因大小写或尾斜杠差异被重复导入。
 * 纯函数，导出供备份合并单测复用。
 */
export function feedMergeKey(url: string, fallbackId: string): string {
  const normalized: string = UrlText.normalizeUrlInput(url);
  let base: string = normalized;
  if (base.length === 0) {
    const trimmed: string = url.trim();
    base = trimmed.length > 0 ? trimmed : fallbackId.trim();
  }
  if (base.length === 0) {
    return '';
  }
  return DedupeKeys.urlKey(base);
}

/**
 * 合并备份订阅（纯函数）：按归一化 URL 去重。
 *   - 已存在：保留本地（不覆盖标题 / 分组 / 抓取信息等）；
 *   - 不存在：用备份数据新建 FeedSource，并应用新字段；
 *   - 备份内部的重复项也只保留第一条。
 * 返回新数组，不修改入参。
 */
export function mergeFeedsForBackup(local: FeedSource[], incoming: BackupFeed[]): FeedSource[] {
  const merged: FeedSource[] = local.slice();
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < merged.length; i += 1) {
    const key: string = feedMergeKey(merged[i].url, merged[i].id);
    if (key.length > 0) {
      seen.add(key);
    }
  }
  for (let i = 0; i < incoming.length; i += 1) {
    const item: BackupFeed = incoming[i];
    // 合并键严格用归一化地址：归一化失败（非法地址）直接跳过，避免写入脏订阅。
    const url: string = UrlText.normalizeUrlInput(item.url);
    if (url.length === 0) {
      continue;
    }
    const key: string = feedMergeKey(url, '');
    if (key.length === 0 || seen.has(key)) {
      continue;
    }
    seen.add(key);
    const title: string = item.title.length > 0 ? item.title : url;
    const feed: FeedSource = new FeedSource(url, title, url, item.siteUrl, item.group);
    feed.enabled = item.enabled;
    feed.fetchIntervalMinutes = normalizeFeedInterval(item.fetchIntervalMinutes);
    feed.fullTextMode = normalizeFeedFullTextMode(item.fullTextMode);
    feed.retentionDays = normalizeFeedRetention(item.retentionDays);
    feed.notify = normalizeFeedTriState(item.notify);
    feed.markReadOnScroll = normalizeFeedTriState(item.markReadOnScroll);
    merged.push(feed);
  }
  return merged;
}

/**
 * 把候选列表里「本地没有」的订阅补进结果（按归一化 URL 去重）。
 * 用于「上次写库失败、偏好库镜像比库新」的恢复：库里的数据保留优先，只补缺的。
 * 纯函数，返回新数组。
 */
export function mergeMissingFeeds(local: FeedSource[], incoming: FeedSource[]): FeedSource[] {
  const merged: FeedSource[] = local.slice();
  const seen: Set<string> = new Set<string>();
  for (let i = 0; i < merged.length; i += 1) {
    const key: string = feedMergeKey(merged[i].url, merged[i].id);
    if (key.length > 0) {
      seen.add(key);
    }
  }
  for (let i = 0; i < incoming.length; i += 1) {
    const candidate: FeedSource = incoming[i];
    const key: string = feedMergeKey(candidate.url, candidate.id);
    if (key.length === 0 || seen.has(key)) {
      continue;
    }
    seen.add(key);
    merged.push(candidate);
  }
  return merged;
}

export class FeedStore {
  private store: preferences.Preferences | undefined = undefined;
  /** 最近一次 load 传入的上下文：偏好库镜像 / 迁移标记需要它懒打开。 */
  private context: common.Context | undefined = undefined;

  /**
   * 从 RDB 读订阅源（v10 起的权威副本）。
   * 返回 undefined 表示「库不可用 / 查询失败」——与「确实没有订阅（空数组）」区分开，
   * 避免一次读失败被当成用户删光而回退到旧副本或触发播种。
   */
  private readFromDb(singleId: string = ''): FeedSource[] | undefined {
    const store: relationalStore.RdbStore | undefined = articleDatabase.getStore();
    if (store === undefined) {
      return undefined;
    }
    const feeds: FeedSource[] = [];
    try {
      const rs: relationalStore.ResultSet = store.querySqlSync(
        'SELECT id, url, title, site_url, feed_group, etag, last_modified, last_updated,' +
        ' last_attempt_at, last_error, last_error_code, enabled, fetch_interval, full_text_mode, retention_days,' +
        ' notify, mark_read_on_scroll, failure_count FROM ' + ArticleDbConstants.TABLE_FEEDS +
        (singleId.length > 0 ? ' WHERE id = ?' : '') +
        ' ORDER BY position ASC, id ASC', singleId.length > 0 ? [singleId] : []);
      try {
        while (rs.goToNextRow()) {
          const url: string = rs.getString(rs.getColumnIndex('url'));
          if (url.length === 0) {
            continue;
          }
          const id: string = rs.getString(rs.getColumnIndex('id'));
          const title: string = rs.getString(rs.getColumnIndex('title'));
          const feed: FeedSource = new FeedSource(id.length > 0 ? id : url,
            title.length > 0 ? title : url, url,
            rs.getString(rs.getColumnIndex('site_url')),
            rs.getString(rs.getColumnIndex('feed_group')));
          feed.etag = rs.getString(rs.getColumnIndex('etag'));
          feed.lastModified = rs.getString(rs.getColumnIndex('last_modified'));
          feed.lastUpdated = rs.getLong(rs.getColumnIndex('last_updated'));
          feed.lastAttemptAt = Math.max(0, rs.getLong(rs.getColumnIndex('last_attempt_at')));
          feed.lastError = rs.getString(rs.getColumnIndex('last_error'));
          feed.lastErrorCode = normalizeFeedErrorCode(
            rs.getString(rs.getColumnIndex('last_error_code')), feed.lastError.length > 0);
          feed.enabled = rs.getLong(rs.getColumnIndex('enabled')) === 1;
          feed.fetchIntervalMinutes = normalizeFeedInterval(rs.getLong(rs.getColumnIndex('fetch_interval')));
          feed.fullTextMode = normalizeFeedFullTextMode(rs.getString(rs.getColumnIndex('full_text_mode')));
          feed.retentionDays = normalizeFeedRetention(rs.getLong(rs.getColumnIndex('retention_days')));
          feed.notify = normalizeFeedTriState(rs.getString(rs.getColumnIndex('notify')));
          feed.markReadOnScroll = normalizeFeedTriState(rs.getString(rs.getColumnIndex('mark_read_on_scroll')));
          feed.failureCount = Math.max(0, Math.round(rs.getLong(rs.getColumnIndex('failure_count'))));
          feeds.push(feed);
        }
      } finally {
        rs.close();
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('FeedStore.readFromDb failed: ' + error.message);
      return undefined;
    }
    return feeds;
  }

  /** 吸收后台已结束的较新请求状态，避免前台旧快照绕过退避或在全量保存时覆盖它。 */
  refreshFetchStates(feeds: FeedSource[]): void {
    const persisted: FeedSource[] | undefined = this.readFromDb(feeds.length === 1 ? feeds[0].id : '');
    if (persisted === undefined) {
      return;
    }
    const byId: Map<string, FeedSource> = new Map<string, FeedSource>();
    for (let i = 0; i < persisted.length; i += 1) {
      byId.set(persisted[i].id, persisted[i]);
    }
    for (let i = 0; i < feeds.length; i += 1) {
      const current: FeedSource = feeds[i];
      const saved: FeedSource | undefined = byId.get(current.id);
      if (saved !== undefined && saved.url === current.url && saved.lastAttemptAt > current.lastAttemptAt &&
        saved.lastAttemptAt <= Date.now()) {
        current.lastAttemptAt = saved.lastAttemptAt;
        current.lastUpdated = saved.lastUpdated;
        current.failureCount = saved.failureCount;
        current.lastError = saved.lastError;
        current.lastErrorCode = saved.lastErrorCode;
        current.etag = saved.etag;
        current.lastModified = saved.lastModified;
      }
    }
  }

  /** 全量写 RDB（订阅量级是几百条，整体替换比逐条 diff 简单可靠）。返回是否写入成功。 */
  private writeDb(feeds: FeedSource[]): boolean {
    const store: relationalStore.RdbStore | undefined = articleDatabase.getStore();
    if (store === undefined) {
      return false;
    }
    try {
      store.beginTransaction();
      try {
        this.refreshFetchStates(feeds);
        store.executeSync('DELETE FROM ' + ArticleDbConstants.TABLE_FEEDS);
        for (let i = 0; i < feeds.length; i += 1) {
          const feed: FeedSource = feeds[i];
          store.executeSync('INSERT OR REPLACE INTO ' + ArticleDbConstants.TABLE_FEEDS +
            ' (id, url, title, site_url, feed_group, etag, last_modified, last_updated, last_error,' +
            ' last_error_code, enabled, fetch_interval, full_text_mode, retention_days, notify,' +
            ' mark_read_on_scroll, failure_count, position, last_attempt_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
            [feed.id.length > 0 ? feed.id : feed.url, feed.url, feed.title, feed.siteUrl, feed.group,
              feed.etag, feed.lastModified, feed.lastUpdated, feed.lastError, feed.lastErrorCode,
              feed.enabled ? 1 : 0, feed.fetchIntervalMinutes, feed.fullTextMode, feed.retentionDays,
              feed.notify, feed.markReadOnScroll, feed.failureCount, i, feed.lastAttemptAt]);
        }
        store.commit();
        return true;
      } catch (inner) {
        store.rollBack();
        throw inner as Error;
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('FeedStore.writeDb failed: ' + error.message);
      return false;
    }
  }

  /**
   * 只回写抓取状态列（后台任务收尾专用）。
   * 用逐行 UPDATE 而不是全表 DELETE+INSERT：抓取可能持续很久，期间用户新增 / 删除的订阅
   * 不能被开始时读到的旧快照覆盖。行已被删除时 0 行受影响，静默跳过。
   */
  updateFetchStates(feeds: FeedSource[]): void {
    const store: relationalStore.RdbStore | undefined = articleDatabase.getStore();
    if (store === undefined || feeds.length === 0) {
      return;
    }
    try {
      store.beginTransaction();
      try {
        for (let i = 0; i < feeds.length; i += 1) {
          const feed: FeedSource = feeds[i];
          const values: relationalStore.ValuesBucket = {
            'etag': feed.etag,
            'last_modified': feed.lastModified,
            'last_updated': feed.lastUpdated,
            'last_attempt_at': feed.lastAttemptAt,
            'last_error': feed.lastError,
            'last_error_code': feed.lastErrorCode,
            'failure_count': feed.failureCount
          };
          const byId: relationalStore.RdbPredicates =
            new relationalStore.RdbPredicates(ArticleDbConstants.TABLE_FEEDS);
          byId.equalTo('id', feed.id.length > 0 ? feed.id : feed.url);
          byId.equalTo('url', feed.url);
          byId.beginWrap().lessThanOrEqualTo('last_attempt_at', feed.lastAttemptAt)
            .or().greaterThan('last_attempt_at', Date.now()).endWrap();
          const rows: number = store.updateSync(values, byId);
          if (rows === 0) {
            const byUrl: relationalStore.RdbPredicates =
              new relationalStore.RdbPredicates(ArticleDbConstants.TABLE_FEEDS);
            byUrl.equalTo('url', feed.url);
            byUrl.beginWrap().lessThanOrEqualTo('last_attempt_at', feed.lastAttemptAt)
              .or().greaterThan('last_attempt_at', Date.now()).endWrap();
            store.updateSync(values, byUrl);
          }
        }
        store.commit();
      } catch (inner) {
        store.rollBack();
        throw inner as Error;
      }
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('FeedStore.updateFetchStates failed: ' + error.message);
    }
  }

  /** 懒打开偏好库（只作镜像 / 迁移标记，不再承担权威存储）。 */
  private async ensurePreferences(): Promise<preferences.Preferences | undefined> {
    if (this.store !== undefined) {
      return this.store;
    }
    const context: common.Context | undefined = this.context;
    if (context === undefined) {
      return undefined;
    }
    try {
      this.store = await preferences.getPreferences(context, PreferencesConstants.STORE_NAME);
      return this.store;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('FeedStore.getPreferences failed: ' + error.message);
      return undefined;
    }
  }

  /** 读偏好库里的旧订阅列表（只在迁移 / 降级回灌时使用）。 */
  private async readLegacy(): Promise<FeedSource[]> {
    const store: preferences.Preferences | undefined = await this.ensurePreferences();
    if (store === undefined) {
      return [];
    }
    try {
      const raw: preferences.ValueType = store.getSync(PreferencesConstants.KEY_RSS_FEEDS, '');
      const text: string = typeof raw === 'string' ? raw : '';
      return decodeFeedRecords(text);
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('FeedStore.readLegacy failed: ' + error.message);
      return [];
    }
  }

  private buildSeeds(): FeedSource[] {
    const seeds: FeedSource[] = [];
    for (let i = 0; i < DEFAULT_FEEDS.length; i += 1) {
      const seed: FeedSeed = DEFAULT_FEEDS[i];
      seeds.push(new FeedSource(seed.url, seed.title, seed.url, ''));
    }
    return seeds;
  }

  private async readFlag(key: string): Promise<boolean> {
    const store: preferences.Preferences | undefined = await this.ensurePreferences();
    if (store === undefined) {
      return false;
    }
    try {
      const raw: preferences.ValueType = store.getSync(key, '0');
      if (typeof raw === 'string') {
        return raw === '1';
      }
      return raw === true;
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('FeedStore.readFlag failed: ' + error.message);
      return false;
    }
  }

  private async writeFlag(key: string, value: boolean): Promise<void> {
    const store: preferences.Preferences | undefined = await this.ensurePreferences();
    if (store === undefined) {
      return;
    }
    try {
      store.putSync(key, value ? '1' : '0');
      await store.flush();
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('FeedStore.writeFlag failed: ' + error.message);
    }
  }

  /**
   * 把订阅列表镜像进偏好库（降级回滚 / 旧版本读取用）。
   * dbOk = false 表示 RDB 没写成功：置脏标记，下次开库时用镜像回灌。
   * 异步执行，绝不阻断主流程；失败只记日志。
   */
  private async mirrorPreferences(feeds: FeedSource[], dbOk: boolean): Promise<void> {
    const store: preferences.Preferences | undefined = await this.ensurePreferences();
    if (store === undefined) {
      return;
    }
    try {
      store.putSync(PreferencesConstants.KEY_RSS_FEEDS, encodeFeeds(feeds));
      await store.flush();
      // 只有镜像确实写成功了，脏标记才有意义（否则标记本身也写不进去）。
      store.putSync(PreferencesConstants.KEY_FEEDS_MIRROR_DIRTY, dbOk ? '0' : '1');
      await store.flush();
    } catch (err) {
      const error: BusinessError = err as BusinessError;
      console.error('FeedStore.mirrorPreferences failed: ' + error.message);
    }
  }

  /**
   * 读订阅源。
   * seedWhenEmpty = true（默认）：从未迁移过且没有任何数据时返回内置种子（首启体验）；
   * false：如实返回空数组（后台任务用，避免用户删光订阅后又被种子写回文章）。
   *
   * 库可用时 RDB 是唯一权威：库空且已迁移 = 用户删光，返回空，绝不复活旧副本。
   */
  async load(context: common.Context, seedWhenEmpty: boolean = true): Promise<FeedSource[]> {
    this.context = context;
    // 后台扩展 / 服务层可能先于界面读库：这里确保连接已打开，避免把「没开库」误判成「没有订阅」。
    await articleDatabase.ensureOpen(context);
    const fromDb: FeedSource[] | undefined = this.readFromDb();
    if (fromDb !== undefined && fromDb.length > 0) {
      const merged: FeedSource[] = await this.mergeMirrorIfDirty(fromDb);
      this.mirrorPreferences(merged, true).catch((err: BusinessError) => {
        console.error('FeedStore.mirror failed: ' + err.message);
      });
      console.info('FeedStore.load source=db count=' + merged.length.toString());
      return merged;
    }
    const dbAvailable: boolean = fromDb !== undefined;
    const dbCount: number = fromDb !== undefined ? fromDb.length : 0;
    const migrated: boolean = await this.readFlag(PreferencesConstants.KEY_FEEDS_MIGRATED);
    const dirty: boolean = await this.readFlag(PreferencesConstants.KEY_FEEDS_MIRROR_DIRTY);
    const legacy: FeedSource[] = await this.readLegacy();
    const action: string = planFeedLoad(dbAvailable, dbCount, migrated, dirty, legacy.length, seedWhenEmpty);
    if (action === FeedLoadAction.LEGACY) {
      const wrote: boolean = this.writeDb(legacy);
      if (wrote) {
        await this.writeFlag(PreferencesConstants.KEY_FEEDS_MIGRATED, true);
      }
      this.mirrorPreferences(legacy, wrote).catch((err: BusinessError) => {
        console.error('FeedStore.mirror failed: ' + err.message);
      });
      console.info('FeedStore.load source=legacy count=' + legacy.length.toString() + ' db=' + wrote.toString());
      return legacy;
    }
    if (action === FeedLoadAction.SEED) {
      const seeds: FeedSource[] = this.buildSeeds();
      const wrote: boolean = this.writeDb(seeds);
      if (wrote) {
        await this.writeFlag(PreferencesConstants.KEY_FEEDS_MIGRATED, true);
      }
      this.mirrorPreferences(seeds, wrote).catch((err: BusinessError) => {
        console.error('FeedStore.mirror failed: ' + err.message);
      });
      console.info('FeedStore.load source=seed count=' + seeds.length.toString() + ' db=' + wrote.toString());
      return seeds;
    }
    console.info('FeedStore.load source=empty count=0 db=' + dbAvailable.toString());
    return [];
  }

  /**
   * 上次写库失败留下的镜像（比库新）在库恢复后补回缺失订阅。
   * 以库为准（同地址不覆盖库里的新设置），只补库里没有的；补完清脏标记。
   */
  private async mergeMirrorIfDirty(fromDb: FeedSource[]): Promise<FeedSource[]> {
    const dirty: boolean = await this.readFlag(PreferencesConstants.KEY_FEEDS_MIRROR_DIRTY);
    if (!dirty) {
      return fromDb;
    }
    const legacy: FeedSource[] = await this.readLegacy();
    const merged: FeedSource[] = mergeMissingFeeds(fromDb, legacy);
    if (merged.length > fromDb.length) {
      const wrote: boolean = this.writeDb(merged);
      if (wrote) {
        await this.writeFlag(PreferencesConstants.KEY_FEEDS_MIRROR_DIRTY, false);
      }
      return merged;
    }
    await this.writeFlag(PreferencesConstants.KEY_FEEDS_MIRROR_DIRTY, false);
    return fromDb;
  }

  /** 全量写回订阅源：RDB 无条件写（权威），偏好库异步镜像。 */
  save(feeds: FeedSource[]): void {
    const dbOk: boolean = this.writeDb(feeds);
    this.mirrorPreferences(feeds, dbOk).catch((err: BusinessError) => {
      console.error('FeedStore.mirror failed: ' + err.message);
    });
  }
}

export const feedStore: FeedStore = new FeedStore();
