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

/** 仅进程内缓存。停止不强制中断共享网络层，但旧请求占用并发槽且不能写回结果。 */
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
        this.completed++;
        this.running = this.completed < this.total;
      }
      this.pump();
    }
  }
}

export const discoverHealthService: DiscoverHealthService = new DiscoverHealthService();
