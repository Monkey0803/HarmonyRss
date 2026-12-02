/* 本项目维护的在线精选目录；网络与缓存失败均回退内置目录。 */
import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { DiscoverCategory, DiscoverFeed } from '../model/Discover';
import { PreferencesConstants } from '../common/constants/PreferencesConstants';
import { HttpClient, HttpOptions, httpClient } from './HttpClient';
import { DiscoverService, normalizeFeedKey } from './DiscoverService';
import { DiscoverDeletedStorage, DiscoverDeletedPreferences } from './DiscoverDeletedStorage';

const CATALOG_URL: string =
  'https://raw.githubusercontent.com/Monkey0803/HarmonyRss/main/catalog/feeds.json';
const TTL_MS: number = 24 * 60 * 60 * 1000;
const MAX_CHARS: number = 400000;

interface CatalogRecord {
  title: string;
  feedUrl: string;
  siteUrl: string;
  category: string;
  tags: string[];
  popularity: number;
}

interface CatalogDocument {
  version: number;
  feeds: CatalogRecord[];
}

/** 不接受部分损坏的目录，以免一次更新悄悄清空或替换大批精选源。 */
export function decodeCatalog(text: string): DiscoverFeed[] {
  if (text.length === 0 || text.length > MAX_CHARS) {
    return [];
  }
  try {
    const doc: CatalogDocument = JSON.parse(text) as CatalogDocument;
    if (doc.version !== 1 || !Array.isArray(doc.feeds) || doc.feeds.length < 30 || doc.feeds.length > 1000) {
      return [];
    }
    const seen: Set<string> = new Set<string>();
    const result: DiscoverFeed[] = [];
    for (let i = 0; i < doc.feeds.length; i += 1) {
      const item: CatalogRecord = doc.feeds[i];
      if (typeof item.title !== 'string' || item.title.length === 0 || item.title.length > 100 ||
        typeof item.feedUrl !== 'string' || !item.feedUrl.startsWith('https://') ||
        typeof item.siteUrl !== 'string' || !item.siteUrl.startsWith('https://') ||
        typeof item.category !== 'string' || DiscoverCategory.TOPICS.indexOf(item.category) < 0 ||
        !Array.isArray(item.tags) || item.tags.length > 12 ||
        !item.tags.every((tag: string) => typeof tag === 'string' && tag.length > 0 && tag.length <= 30) ||
        typeof item.popularity !== 'number' || item.popularity < 0 || item.popularity > 100) {
        return [];
      }
      const key: string = normalizeFeedKey(item.feedUrl);
      if (key.length === 0 || seen.has(key)) {
        return [];
      }
      seen.add(key);
      result.push(new DiscoverFeed(item.title, item.feedUrl, item.siteUrl, item.category,
        item.tags, item.popularity));
    }
    return result;
  } catch (err) {
    return [];
  }
}

@ObservedV2
export class DiscoverCatalogService {
  @Trace ready: boolean = false;
  @Trace loadFailed: boolean = false;
  @Trace removing: boolean = false;
  @Trace refreshing: boolean = false;
  @Trace refreshFailed: boolean = false;
  @Trace hiddenCount: number = 0;
  @Trace updatedAt: number = 0;
  @Trace revision: number = 0;
  private store: preferences.Preferences | undefined = undefined;
  private opening: boolean = false;
  private deletedStorage: DiscoverDeletedStorage | undefined = undefined;
  private deletedKeys: string[] = [];
  private client: HttpClient;
  private storeName: string;

  constructor(client: HttpClient = httpClient, storeName: string = PreferencesConstants.STORE_NAME) {
    this.client = client;
    this.storeName = storeName;
  }

  /** 先读取独立删除记录，再允许显示目录；测试可注入隔离存储。 */
  async loadDeletedSources(storage: DiscoverDeletedStorage): Promise<boolean> {
    try {
      const keys: string[] = await storage.read();
      this.deletedKeys = keys;
      this.hiddenCount = keys.length;
      this.deletedStorage = storage;
      DiscoverService.setDeletedSources(keys);
      this.ready = true;
      this.loadFailed = false;
      this.revision++;
      return true;
    } catch (err) {
      this.loadFailed = true;
      return false;
    }
  }

  /** 保存成功才隐藏目录项；不修改订阅和本地文章。 */
  async removeSource(address: string): Promise<boolean> {
    const storage: DiscoverDeletedStorage | undefined = this.deletedStorage;
    if (!this.ready || storage === undefined || this.removing) {
      return false;
    }
    const key: string = normalizeFeedKey(address);
    if (key.length === 0) {
      return false;
    }
    if (this.deletedKeys.indexOf(key) >= 0) {
      return true;
    }
    this.removing = true;
    const next: string[] = this.deletedKeys.concat([key]);
    try {
      await storage.save(next);
      this.deletedKeys = next;
      this.hiddenCount = next.length;
      DiscoverService.setDeletedSources(next);
      this.revision++;
      return true;
    } catch (err) {
      return false;
    } finally {
      this.removing = false;
    }
  }

  /** 恢复所有被隐藏的目录项；仅在持久化成功后更新界面。 */
  async restoreHiddenSources(): Promise<boolean> {
    const storage: DiscoverDeletedStorage | undefined = this.deletedStorage;
    if (!this.ready || storage === undefined || this.removing) {
      return false;
    }
    if (this.deletedKeys.length === 0) {
      return true;
    }
    this.removing = true;
    try {
      await storage.save([]);
      this.deletedKeys = [];
      this.hiddenCount = 0;
      DiscoverService.setDeletedSources([]);
      this.revision++;
      return true;
    } catch (err) {
      return false;
    } finally {
      this.removing = false;
    }
  }

  async open(context: common.Context): Promise<void> {
    if (this.opening) {
      return;
    }
    if (this.ready) {
      await this.refresh();
      return;
    }
    this.opening = true;
    this.loadFailed = false;
    try {
      this.store = await preferences.getPreferences(context, this.storeName);
      if (!await this.loadDeletedSources(new DiscoverDeletedPreferences(this.store))) {
        return;
      }
      const cached: preferences.ValueType = this.store.getSync(PreferencesConstants.KEY_DISCOVER_CATALOG, '');
      const feeds: DiscoverFeed[] = typeof cached === 'string' ? decodeCatalog(cached) : [];
      if (feeds.length > 0) {
        DiscoverService.setCatalog(feeds);
        this.revision++;
        const storedAt: preferences.ValueType = this.store.getSync(PreferencesConstants.KEY_DISCOVER_CATALOG_AT, 0);
        this.updatedAt = typeof storedAt === 'number' ? storedAt : 0;
      }
    } catch (err) {
      this.loadFailed = !this.ready;
    } finally {
      this.opening = false;
    }
    if (this.ready) {
      await this.refresh();
    }
  }

  async refresh(force: boolean = false): Promise<void> {
    if (!this.ready || this.refreshing || (!force && this.updatedAt > 0 && Date.now() - this.updatedAt < TTL_MS)) {
      return;
    }
    this.refreshing = true;
    this.refreshFailed = false;
    try {
      const options: HttpOptions = new HttpOptions();
      options.readTimeoutMs = 8000;
      const response = await this.client.getText(CATALOG_URL, options);
      if (response.status !== 200) {
        this.refreshFailed = true;
        return;
      }
      const feeds: DiscoverFeed[] = decodeCatalog(response.text);
      if (feeds.length === 0) {
        this.refreshFailed = true;
        return;
      }
      DiscoverService.setCatalog(feeds);
      this.updatedAt = Date.now();
      this.revision++;
      if (this.store !== undefined) {
        this.store.putSync(PreferencesConstants.KEY_DISCOVER_CATALOG, response.text);
        this.store.putSync(PreferencesConstants.KEY_DISCOVER_CATALOG_AT, this.updatedAt);
        await this.store.flush();
      }
    } catch (err) {
      // 保留上次缓存或内置目录。
      this.refreshFailed = true;
    } finally {
      this.refreshing = false;
    }
  }
}

export const discoverCatalogService: DiscoverCatalogService = new DiscoverCatalogService();
