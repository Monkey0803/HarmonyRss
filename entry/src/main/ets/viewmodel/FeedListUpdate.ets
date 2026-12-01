/* 单条状态更新的快照与有序列表成员维护；不排序、不扫描其它文章字段。 */
import { Article } from '../model/Feed';
import { passesArticleFilter } from './FeedArticleFilter';

export class ArticleListState {
  readonly read: boolean;
  readonly unread: boolean;
  readonly visible: boolean;
  readonly shownUnread: boolean;

  constructor(article: Article, filter: string, scopeFeedId: string) {
    this.read = article.read;
    this.unread = !article.hidden && !article.read;
    this.visible = passesArticleFilter(article, filter, scopeFeedId);
    this.shownUnread = this.unread && this.visible;
  }
}

/** 列表原本已排序；仅插入或移除目标文章，保留其它实例及顺序。 */
export function updateArticleMembership(list: Article[], article: Article,
  visible: boolean, newestFirst: boolean): Article[] {
  const index: number = list.indexOf(article);
  if ((index >= 0) === visible) {
    return list;
  }
  const next: Article[] = list.slice();
  if (!visible) {
    next.splice(index, 1);
    return next;
  }
  let low: number = 0;
  let high: number = next.length;
  while (low < high) {
    const middle: number = Math.floor((low + high) / 2);
    const precedes: boolean = newestFirst
      ? next[middle].publishedAt >= article.publishedAt
      : next[middle].publishedAt <= article.publishedAt;
    if (precedes) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  next.splice(low, 0, article);
  return next;
}
