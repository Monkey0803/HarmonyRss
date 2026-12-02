import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { FeedError, FeedFetchError } from '../common/constants/RssConstants';
import { FeedFetcher, feedService, ResolvedFeed, resolveFeedAddress } from './FeedService';
import { normalizeFeedKey } from './DiscoverService';

export enum DiscoverHealthState {
  UNKNOWN = 'unknown',
  CHECKING = 'checking',
  AVAILABLE = 'available',
  FAILED = 'failed'
}

export class DiscoverHealthResult {
  state: DiscoverHealthState;
  checkedAt: number;
  error: FeedError;
  httpStatus: number;

  constructor(state: DiscoverHealthState = DiscoverHealthState.UNKNOWN, checkedAt: number = 0,
    error: FeedError = FeedError.NONE, httpStatus: number = 0) {
    this.state = state;
    this.checkedAt = checkedAt;
    this.error = error;
    this.httpStatus = httpStatus;
  }
}

interface DiscoverHealthRecord {
  url: string;
  state: DiscoverHealthState;
  checkedAt: number;
  error: FeedError;
  httpStatus: number;
}

/** 保存最近检测结果与时间；不自动发起检测，也不把旧结果当作实时可用性。 */
@ObservedV2
export class DiscoverHealthService {
  @Trace running: boolean = false;
  @Trace completed: number = 0;
  @Trace total: number = 0;
  @Trace revision: number = 0;
  private results: Map<string, DiscoverHealthResult> = new Map<string, DiscoverHealthResult>();
  private pending: string[] = [];
  private active: number = 0;
  private generation: number = 0;
  private fetcher: FeedFetcher;
  private storage: preferences.Preferences | undefined = undefined;

  async open(context: common.Context): Promise<void> {
    if (this.storage !== undefined) {
      return;
    }
    try {
      this.storage = await preferences.getPreferences(context, 'rss_discover_health_v1');
      const raw: preferences.ValueType = this.storage.getSync('results', '[]');
      const records: DiscoverHealthRecord[] = JSON.parse(typeof raw === 'string' ? raw : '[]') as DiscoverHealthRecord[];
      if (!Array.isArray(records)) {
        return;
      }
      for (let i = 0; i < records.length && i < 1000; i += 1) {
        const item: DiscoverHealthRecord = records[i];
        if (item === undefined || typeof item.url !== 'string' ||
          (item.state !== DiscoverHealthState.AVAILABLE && item.state !== DiscoverHealthState.FAILED) ||
          typeof item.checkedAt !== 'number' || !Number.isFinite(item.checkedAt) || item.checkedAt <= 0 ||
          typeof item.error !== 'string' || typeof item.httpStatus !== 'number') {
          continue;
        }
        const key: string = normalizeFeedKey(item.url);
        if (key.length > 0 && !this.results.has(key)) {
          this.results.set(key, new DiscoverHealthResult(item.state, item.checkedAt, item.error, item.httpStatus));
        }
      }
      this.revision++;
    } catch (err) {
      console.warn('discover health history unavailable');
    }
  }

  private save(): void {
    const storage: preferences.Preferences | undefined = this.storage;
    if (storage === undefined) {
      return;
    }
    const records: DiscoverHealthRecord[] = [];
    this.results.forEach((item: DiscoverHealthResult, url: string): void => {
      if (item.state === DiscoverHealthState.AVAILABLE || item.state === DiscoverHealthState.FAILED) {
        const record: DiscoverHealthRecord = {
          url: url, state: item.state, checkedAt: item.checkedAt, error: item.error, httpStatus: item.httpStatus
        };
        records.push(record);
      }
    });
    records.sort((a: DiscoverHealthRecord, b: DiscoverHealthRecord): number => b.checkedAt - a.checkedAt);
    try {
      storage.putSync('results', JSON.stringify(records.slice(0, 1000)));
      storage.flush().catch(() => {});
    } catch (err) {
      console.warn('discover health history save failed');
    }
  }

  constructor(fetcher: FeedFetcher = feedService) {
    this.fetcher = fetcher;
  }

  result(url: string): DiscoverHealthResult {
    // 显式读取版本，让 V2 界面能够追踪普通 Map 中结果的替换。
    const revision: number = this.revision;
    return this.results.get(normalizeFeedKey(url)) ?? new DiscoverHealthResult();
  }

  start(urls: string[]): void {
    if (this.running) {
      return;
    }
    this.generation++;
    const seen: Set<string> = new Set<string>();
    this.pending = [];
    for (let i = 0; i < urls.length; i += 1) {
      const key: string = normalizeFeedKey(urls[i]);
      if (key.length > 0 && !seen.has(key)) {
        seen.add(key);
        this.pending.push(urls[i]);
      }
    }
    this.completed = 0;
    this.total = this.pending.length;
    this.running = this.total > 0;
    this.pump();
  }

  stop(): void {
    this.generation++;
    this.running = false;
    this.pending = [];
    this.results.forEach((result: DiscoverHealthResult, key: string): void => {
      if (result.state === DiscoverHealthState.CHECKING) {
        this.results.delete(key);
      }
    });
    this.revision++;
  }

  private pump(): void {
    while (this.running && this.active < 2 && this.pending.length > 0) {
      const address: string | undefined = this.pending.shift();
      if (address !== undefined) {
        this.active++;
        this.inspect(address, this.generation);
      }
    }
  }

  private async inspect(address: string, generation: number): Promise<void> {
    const key: string = normalizeFeedKey(address);
    this.results.set(key, new DiscoverHealthResult(DiscoverHealthState.CHECKING));
    this.revision++;
    let error: FeedError = FeedError.NONE;
    let httpStatus: number = 0;
    try {
      const feeds: ResolvedFeed[] = await resolveFeedAddress(address, this.fetcher,
        (): boolean => generation === this.generation);
      if (feeds.length === 0) {
        error = FeedError.NOT_A_FEED;
      }
    } catch (err) {
      error = err instanceof FeedFetchError ? err.code : FeedError.FETCH_FAILED;
      httpStatus = err instanceof FeedFetchError ? err.httpStatus : 0;
    } finally {
      this.active--;
      if (generation === this.generation) {
        this.results.set(key, new DiscoverHealthResult(error === FeedError.NONE
          ? DiscoverHealthState.AVAILABLE : DiscoverHealthState.FAILED, Date.now(), error, httpStatus));
        this.revision++;
        this.save();
        this.completed++;
        this.running = this.completed < this.total;
      }
      this.pump();
    }
  }
}

export const discoverHealthService: DiscoverHealthService = new DiscoverHealthService();
