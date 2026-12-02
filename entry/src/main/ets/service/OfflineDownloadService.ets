import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { PreferencesConstants } from '../common/constants/PreferencesConstants';
/* 用户选定范围的离线正文准备；任务从数据库重建，应用重启后可继续。 */
import { FeedSource, Article } from '../model/Feed';
import { appSettings } from '../model/AppSettings';
import { FullTextMode } from '../common/constants/SettingsConstants';
import { articleDatabase, articleRepository } from './ArticleServices';
import { articleContentService } from './ArticleContentService';
import { NetworkStatus } from './NetworkStatus';
import { settingsStore } from './SettingsStore';
import { OFFLINE_CACHE_MAX_BYTES } from './OfflineCacheBudget';


export function selectedForOffline(feed: FeedSource, feedIds: string[], groups: string[]): boolean {
  return feedIds.indexOf(feed.id) >= 0 || (feed.group.length > 0 && groups.indexOf(feed.group) >= 0);
}

export class OfflineSelection {
  readonly feedIds: string[];
  readonly groups: string[];

  constructor(feedIds: string[], groups: string[]) {
    this.feedIds = feedIds;
    this.groups = groups;
  }
}

export function retainedOfflineSelection(feeds: FeedSource[], feedIds: string[], groups: string[]): OfflineSelection {
  const existingIds: string[] = feeds.map((feed: FeedSource): string => feed.id);
  const existingGroups: string[] = feeds.map((feed: FeedSource): string => feed.group);
  return new OfflineSelection(
    feedIds.filter((id: string): boolean => existingIds.indexOf(id) >= 0),
    groups.filter((group: string): boolean => existingGroups.indexOf(group) >= 0)
  );
}

interface OfflineRunRecord {
  completed: number;
  total: number;
  failed: number;
  reason: string;
  retryIds: string[];
}

@ObservedV2
export class OfflineDownloadService {
  @Trace running: boolean = false;
  @Trace completed: number = 0;
  @Trace total: number = 0;
  @Trace failed: number = 0;
  @Trace atLimit: boolean = false;
  @Trace bytes: number = 0;
  /** running / completed / stopped / network / wifi / disabled / limit / failed / interrupted。 */
  @Trace reason: string = '';
  @Trace retryCount: number = 0;
  private retryIds: string[] = [];
  private stopRequested: boolean = false;
  private history: preferences.Preferences | undefined = undefined;

  async configure(context: common.Context): Promise<void> {
    try {
      this.history = await preferences.getPreferences(context, PreferencesConstants.STORE_NAME);
      const raw: preferences.ValueType = this.history.getSync(PreferencesConstants.KEY_OFFLINE_LAST_RUN, '');
      if (typeof raw !== 'string' || raw.length === 0 || this.running) {
        return;
      }
      const record: OfflineRunRecord = JSON.parse(raw) as OfflineRunRecord;
      if (!Number.isInteger(record.completed) || record.completed < 0 || !Number.isInteger(record.total) ||
        record.total < 0 || !Number.isInteger(record.failed) || record.failed < 0 ||
        record.completed + record.failed > record.total || typeof record.reason !== 'string' ||
        !Array.isArray(record.retryIds)) {
        return;
      }
      this.completed = record.completed;
      this.total = record.total;
      this.failed = record.failed;
      this.reason = record.reason === 'running' ? 'interrupted' : record.reason;
      this.retryIds = record.retryIds.filter((id: string): boolean => typeof id === 'string' && id.length > 0);
      this.retryCount = this.retryIds.length;
      this.atLimit = this.reason === 'limit';
    } catch (err) {
      console.warn('offline task history unavailable');
    }
  }

  /** 当前文章请求结束后停止，不取消其他功能共用的网络请求。 */
  stop(): void {
    if (this.running) {
      this.stopRequested = true;
    }
  }

  async retryLast(feeds: FeedSource[]): Promise<void> {
    if (this.retryIds.length > 0) {
      await this.prepare(feeds, true, true);
    }
  }

  private saveResult(): void {
    const record: OfflineRunRecord = {
      completed: this.completed, total: this.total, failed: this.failed,
      reason: this.reason, retryIds: this.retryIds
    };
    const history: preferences.Preferences | undefined = this.history;
    if (history !== undefined) {
      try {
        history.putSync(PreferencesConstants.KEY_OFFLINE_LAST_RUN, JSON.stringify(record));
        history.flush().catch(() => {});
      } catch (err) {
        console.warn('offline task history save failed');
      }
    }
    this.retryCount = this.retryIds.length;
  }
  private publishState: (id: string, state: string) => void = () => {};
  private maxBytes: number;

  constructor(maxBytes: number = OFFLINE_CACHE_MAX_BYTES) {
    this.maxBytes = maxBytes;
  }

  bindStatePublisher(callback: (id: string, state: string) => void): void {
    this.publishState = callback;
  }

  isSelected(feed: FeedSource): boolean {
    return selectedForOffline(feed, appSettings.offlineFeedIds, appSettings.offlineGroups);
  }

  toggleFeed(feedId: string, enabled: boolean): void {
    appSettings.offlineFeedIds = enabled
      ? appSettings.offlineFeedIds.concat([feedId]).filter((id: string, index: number, all: string[]) =>
        all.indexOf(id) === index)
      : appSettings.offlineFeedIds.filter((id: string) => id !== feedId);
    settingsStore.save();
  }

  toggleGroup(group: string, enabled: boolean): void {
    if (group.length === 0) {
      return;
    }
    appSettings.offlineGroups = enabled
      ? appSettings.offlineGroups.concat([group]).filter((id: string, index: number, all: string[]) =>
        all.indexOf(id) === index)
      : appSettings.offlineGroups.filter((id: string) => id !== group);
    settingsStore.save();
  }

  /** 订阅源删除后移除失效的单源与分组选择，避免同名新分组继承旧开关。 */
  pruneSelection(feeds: FeedSource[]): void {
    const next: OfflineSelection = retainedOfflineSelection(feeds, appSettings.offlineFeedIds, appSettings.offlineGroups);
    if (next.feedIds.length === appSettings.offlineFeedIds.length &&
      next.groups.length === appSettings.offlineGroups.length) {
      return;
    }
    appSettings.offlineFeedIds = next.feedIds;
    appSettings.offlineGroups = next.groups;
    settingsStore.save();
  }

  /** 用户指定单篇下载；已读、稍后读网页和未选中的源均可使用。 */
  async prepareArticle(id: string, fullTextMode: string, retry: boolean = false): Promise<string> {
    this.atLimit = false;
    await articleDatabase.whenReady();
    const previous: string = await articleRepository.offlineState(id);
    if (previous === 'full' && !retry) {
      return previous;
    }
    if (!NetworkStatus.isOnline()) {
      return previous;
    }
    this.bytes = await articleRepository.offlineCacheBytes();
    if (this.bytes >= this.maxBytes) {
      this.atLimit = true;
      return previous;
    }
    const article: Article | undefined = await articleRepository.loadById(id);
    if (article === undefined) {
      return 'none';
    }
    const oldHtml: string = article.readerHtml;
    const oldText: string = article.plainText;
    if (retry && oldHtml.length > 0) {
      article.readerHtml = '';
      await articleRepository.clearOfflineArticle(id);
    }
    try {
      await articleContentService.ensureReaderHtml(article, fullTextMode);
      this.bytes = await articleRepository.offlineCacheBytes();
      if (this.bytes > this.maxBytes) {
        article.readerHtml = oldHtml;
        article.plainText = oldText;
        articleRepository.setReaderHtml(id, oldHtml, oldText);
        this.bytes = await articleRepository.offlineCacheBytes();
        this.atLimit = true;
        this.publishState(id, previous);
        return previous;
      }
      const state: string = await articleRepository.offlineState(id);
      if (state !== 'none') {
        this.publishState(id, state);
        this.bytes = await articleRepository.offlineCacheBytes();
        return state;
      }
    } catch (err) {
    }
    if (retry && oldHtml.length > 0) {
      articleRepository.setReaderHtml(id, oldHtml, oldText);
      this.publishState(id, previous);
    }
    return previous;
  }

  async clearArticle(id: string): Promise<boolean> {
    const cleared: boolean = await articleRepository.clearOfflineArticle(id);
    if (cleared) {
      this.publishState(id, 'none');
      this.bytes = await articleRepository.offlineCacheBytes();
    }
    return cleared;
  }

  /** 手动调用绕过 Wi-Fi 开关；总开关关闭时仍须有用户选择的范围。 */
  async prepare(feeds: FeedSource[], manual: boolean = false, retryOnly: boolean = false): Promise<void> {
    if (this.running) {
      return;
    }
    const blocked: string = !NetworkStatus.isOnline() ? 'network' :
      (!manual && !appSettings.offlineEnabled ? 'disabled' :
        (!manual && appSettings.offlineWifiOnly && !NetworkStatus.isUnmetered() ? 'wifi' : ''));
    if (blocked.length > 0) {
      // 自动触发被策略跳过时，不覆盖用户上次任务的停止原因和续传记录。
      if (manual || this.total === 0) {
        this.reason = blocked;
        this.saveResult();
      }
      return;
    }
    this.running = true;
    this.stopRequested = false;
    const retryIds: string[] = this.retryIds.slice();
    this.reason = 'running';
    this.completed = 0;
    this.total = 0;
    this.failed = 0;
    this.atLimit = false;
    try {
      await articleDatabase.whenReady();
      const selected: FeedSource[] = feeds.filter((feed: FeedSource): boolean =>
        retryOnly || ((manual || feed.enabled) && this.isSelected(feed)));
      const queue: Article[] = [];
      const modes: Map<string, string> = new Map<string, string>();
      for (let i = 0; i < selected.length; i += 1) {
        const feed: FeedSource = selected[i];
        modes.set(feed.id, feed.fullTextMode === FullTextMode.GLOBAL ? FullTextMode.AUTO : feed.fullTextMode);
        const candidates: Article[] = [];
        if (retryOnly) {
          for (let j = 0; j < retryIds.length; j += 1) {
            const article: Article | undefined = await articleRepository.loadById(retryIds[j]);
            if (article !== undefined && article.feedId === feed.id) {
              candidates.push(article);
            }
          }
        } else {
          candidates.push(...await articleRepository.offlineCandidates(feed.id, 20));
        }
        for (let j = 0; j < candidates.length; j += 1) {
          const state: string = await articleRepository.offlineState(candidates[j].id);
          if (state === 'none' || state === 'text') {
            queue.push(candidates[j]);
          }
        }
      }
      this.total = queue.length;
      this.retryIds = queue.map((article: Article): string => article.id);
      this.saveResult();
      for (let i = 0; i < queue.length; i += 1) {
        if (this.stopRequested || !NetworkStatus.isOnline() ||
          (!manual && appSettings.offlineWifiOnly && !NetworkStatus.isUnmetered()) ||
          (!manual && !appSettings.offlineEnabled)) {
          this.reason = this.stopRequested ? 'stopped' : (!NetworkStatus.isOnline() ? 'network' :
            (!appSettings.offlineEnabled ? 'disabled' : 'wifi'));
          break;
        }
        this.bytes = await articleRepository.offlineCacheBytes();
        if (this.bytes >= this.maxBytes) {
          this.atLimit = true;
          break;
        }
        const article: Article | undefined = await articleRepository.loadById(queue[i].id);
        if (article === undefined) {
          this.failed++;
          continue;
        }
        try {
          const oldState: string = await articleRepository.offlineState(article.id);
          const oldHtml: string = article.readerHtml;
          const oldText: string = article.plainText;
          await articleContentService.ensureReaderHtml(article, modes.get(article.feedId) || FullTextMode.AUTO);
          this.bytes = await articleRepository.offlineCacheBytes();
          if (this.bytes > this.maxBytes) {
            article.readerHtml = oldHtml;
            article.plainText = oldText;
            articleRepository.setReaderHtml(article.id, oldHtml, oldText);
            this.bytes = await articleRepository.offlineCacheBytes();
            this.atLimit = true;
            this.publishState(article.id, oldState);
            break;
          }
          const state: string = await articleRepository.offlineState(article.id);
          if (state === 'none') {
            this.failed++;
          } else {
            this.completed++;
            this.retryIds = this.retryIds.filter((id: string): boolean => id !== article.id);
            this.publishState(article.id, state);
          }
        } catch (err) {
          this.failed++;
        }
        this.saveResult();
      }
      this.bytes = await articleRepository.offlineCacheBytes();
      if (this.atLimit) {
        this.reason = 'limit';
      } else if (this.reason === 'running') {
        this.reason = this.failed > 0 ? 'failed' : 'completed';
      }
    } catch (err) {
      this.reason = 'failed';
    } finally {
      this.running = false;
      this.saveResult();
    }
  }
}

export const offlineDownloadService: OfflineDownloadService = new OfflineDownloadService();
