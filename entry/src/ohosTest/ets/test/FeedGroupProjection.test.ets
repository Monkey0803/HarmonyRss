import { describe, it, expect } from '@ohos/hypium';
import { Article } from '../../../main/ets/model/Feed';
import { GroupMode } from '../../../main/ets/common/constants/RssConstants';
import { ArticleDataSource, ArticleGroup } from '../../../main/ets/viewmodel/ArticleDataSource';
import { buildArticleGroups } from '../../../main/ets/viewmodel/FeedGroupProjection';

export default function feedGroupProjectionTest(): void {
  describe('FeedGroupProjection', () => {
    it('keeps_first_seen_feed_order_and_counts_unread_items', 0, () => {
      const first: Article = new Article('a', 'feed-a', 'A', 'First', '', '', '', 30);
      const second: Article = new Article('b', 'feed-b', 'B', 'Second', '', '', '', 20);
      const third: Article = new Article('c', 'feed-a', 'A', 'Third', '', '', '', 10);
      second.read = true;

      const groups: ArticleGroup[] = buildArticleGroups([first, second, third], GroupMode.FEED);
      expect(groups.length).assertEqual(2);
      expect(groups[0].key).assertEqual('feed-a');
      expect(groups[0].total).assertEqual(2);
      expect(groups[0].unread).assertEqual(2);
      expect(groups[0].source.getData(0)).assertEqual(first);
      expect(groups[0].source.getData(1)).assertEqual(third);
      expect(groups[1].key).assertEqual('feed-b');
      expect(groups[1].unread).assertEqual(0);
    });

    it('retains_group_and_source_while_updating_header_and_members', 0, () => {
      const first: Article = new Article('a', 'f', 'Feed', 'First', '', '', '', 30);
      const last: Article = new Article('b', 'g', 'Other', 'Last', '', '', '', 20);
      const groups: ArticleGroup[] = buildArticleGroups([first, last], GroupMode.FEED);
      const source: ArticleDataSource = groups[0].source;
      first.read = true;
      first.feedTitle = 'Renamed';
      const added: Article = new Article('c', 'f', 'Renamed', 'Added', '', '', '', 10);
      const next: ArticleGroup[] = buildArticleGroups([first, last, added], GroupMode.FEED, groups);
      expect(next[0]).assertEqual(groups[0]);
      expect(next[0].source).assertEqual(source);
      expect(next[1]).assertEqual(groups[1]);
      expect(next[0].title).assertEqual('Renamed');
      expect(next[0].total).assertEqual(2);
      expect(next[0].unread).assertEqual(1);
      expect(source.getData(1)).assertEqual(added);
    });

    it('removes_empty_groups_and_keeps_reordered_survivors', 0, () => {
      const first: Article = new Article('a', 'f', 'F', 'A', '', '', '', 30);
      const second: Article = new Article('b', 'g', 'G', 'B', '', '', '', 20);
      const groups: ArticleGroup[] = buildArticleGroups([first, second], GroupMode.FEED);
      const reordered: ArticleGroup[] = buildArticleGroups([second, first], GroupMode.FEED, groups);
      expect(reordered[0]).assertEqual(groups[1]);
      const remaining: ArticleGroup[] = buildArticleGroups([second], GroupMode.FEED, reordered);
      expect(remaining.length).assertEqual(1);
      expect(remaining[0]).assertEqual(groups[1]);
    });

    it('date_groups_retain_sources_and_include_all_ten_thousand_articles', 0, () => {
      const list: Article[] = [];
      const now: number = Date.now();
      for (let i = 0; i < 10000; i += 1) {
        list.push(new Article('a' + i, 'f', 'Feed', 'Title', '', '', '', now - i * 60000));
      }
      const groups: ArticleGroup[] = buildArticleGroups(list, GroupMode.DATE);
      const next: ArticleGroup[] = buildArticleGroups(list, GroupMode.DATE, groups);
      let total: number = 0;
      for (let i = 0; i < groups.length; i += 1) {
        total += groups[i].total;
        expect(next[i]).assertEqual(groups[i]);
      }
      expect(total).assertEqual(10000);
    });
  });
}
