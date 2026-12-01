/*
 * ArticleDataSource.ets — 文章列表的 LazyForEach 数据源（纯 V2 场景下的 IDataSource 实现）。
 *
 * 为什么需要它：List + ForEach 会把所有条目一次性构建出来，条数一多就吃内存、滚动掉帧；
 * LazyForEach + IDataSource 只构建可见区域附近的条目。
 *
 * 与 ViewModel 的分工：ViewModel 负责「筛选 + 排序 + 分页」（articles / articlesTotal），
 * 这里只做「把最新的数组同步进来 + 通知列表刷新」，不持有业务逻辑。
 */

import { Article } from '../model/Feed';

// 状态字段变化不改变节点身份；换成新实例时必须重新绑定 @Param。
// WeakMap 不延长已移出列表的文章对象生命周期。
const ARTICLE_INSTANCES: WeakMap<Article, number> = new WeakMap<Article, number>();
let nextArticleInstance: number = 0;

export function articleRowKey(item: Article): string {
  let identity: number | undefined = ARTICLE_INSTANCES.get(item);
  if (identity === undefined) {
    nextArticleInstance += 1;
    identity = nextArticleInstance;
    ARTICLE_INSTANCES.set(item, identity);
  }
  return item.id + '_' + identity;
}

/** 列表数据源：持有一份不可变数组，替换时通知刷新。 */
export class ArticleDataSource implements IDataSource {
  private items: object[] = [];
  private listeners: DataChangeListener[] = [];

  /** 同一批对象无需刷新；结构变化只替换公共前后缀之间的区间。 */
  setItems(next: object[], appended: boolean = false, changedIndex: number = -1): void {
    const prior: object[] = this.items;
    if (changedIndex >= 0 && next.length === prior.length && changedIndex < next.length) {
      this.items = next;
      for (let i = 0; i < this.listeners.length; i += 1) {
        this.listeners[i].onDataChange(changedIndex);
      }
      return;
    }
    let prefix: number = 0;
    while (prefix < prior.length && prefix < next.length && prior[prefix] === next[prefix]) {
      prefix += 1;
    }
    if (prefix === prior.length && prefix === next.length) {
      return;
    }
    let suffix: number = 0;
    while (suffix < prior.length - prefix && suffix < next.length - prefix &&
      prior[prior.length - 1 - suffix] === next[next.length - 1 - suffix]) {
      suffix += 1;
    }
    this.items = next;
    const removed: number = prior.length - prefix - suffix;
    const inserted: number = next.length - prefix - suffix;
    for (let i = 0; i < this.listeners.length; i += 1) {
      // 无公共节点时一次 reload，避免全库更换产生上万次通知。
      if (prefix === 0 && suffix === 0 && next.length > 0) {
        this.listeners[i].onDataReloaded();
      } else {
        for (let j = removed - 1; j >= 0; j -= 1) {
          this.listeners[i].onDataDelete(prefix + j);
        }
        for (let j = 0; j < inserted; j += 1) {
          this.listeners[i].onDataAdd(prefix + j);
        }
      }
    }
  }

  /** 数据源是否已经是同一批内容（按引用比较），避免重复刷新。 */
  isSame(next: object[]): boolean {
    if (this.items.length !== next.length) {
      return false;
    }
    for (let i = 0; i < next.length; i += 1) {
      if (this.items[i] !== next[i]) {
        return false;
      }
    }
    return true;
  }

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): object {
    return this.items[index];
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const index: number = this.listeners.indexOf(listener);
    if (index >= 0) {
      this.listeners.splice(index, 1);
    }
  }
}

/**
 * 分组视图里的一组文章。
 *
 * 每组自带一个数据源，这样列表可以用「ListItemGroup + LazyForEach」组织：
 * 组头由 ListItemGroup 的 header 承载，组内条目仍然虚拟化。
 */
@ObservedV2
export class ArticleGroup {
  /** 组标识（订阅源 id 或日期桶 key）。 */
  readonly key: string;
  /** 组标题（订阅源名，或「今天」「昨天」等）。 */
  @Trace title: ResourceStr;
  /** 组内未读数。 */
  @Trace unread: number;
  /** 组内条目总数。 */
  @Trace total: number;
  /** 组内条目的数据源。 */
  readonly source: ArticleDataSource;

  constructor(key: string, title: ResourceStr, unread: number, total: number, source: ArticleDataSource) {
    this.key = key;
    this.title = title;
    this.unread = unread;
    this.total = total;
    this.source = source;
  }
}
