import { describe, it, expect } from '@ohos/hypium';
import { Article } from '../../../main/ets/model/Feed';
import { ArticleFilter } from '../../../main/ets/common/constants/RssConstants';
import { ArchiveRule } from '../../../main/ets/common/constants/SettingsConstants';
import { appSettings } from '../../../main/ets/model/AppSettings';
import { ArticleListState, updateArticleMembership } from '../../../main/ets/viewmodel/FeedListUpdate';

export default function feedListUpdateTest(): void {
  describe('FeedListUpdate', () => {
    it('keeps_array_and_instances_for_a_state_only_change', 0, () => {
      const article: Article = new Article('a', 'f', 'Feed', 'Title', '', '', '', Date.now());
      const list: Article[] = [article];
      const before: ArticleListState = new ArticleListState(article, ArticleFilter.ALL, '');
      article.starred = true;
      const after: ArticleListState = new ArticleListState(article, ArticleFilter.ALL, '');
      expect(before.visible).assertTrue();
      expect(after.visible).assertTrue();
      expect(updateArticleMembership(list, article, after.visible, true)).assertEqual(list);
      expect(Number(after.unread) - Number(before.unread)).assertEqual(0);
    });

    it('read_change_removes_only_target_from_unread_filter', 0, () => {
      const first: Article = new Article('a', 'f', 'F', 'A', '', '', '', Date.now());
      const second: Article = new Article('b', 'f', 'F', 'B', '', '', '', Date.now() - 1);
      const before: ArticleListState = new ArticleListState(first, ArticleFilter.UNREAD, '');
      first.read = true;
      const after: ArticleListState = new ArticleListState(first, ArticleFilter.UNREAD, '');
      const next: Article[] = updateArticleMembership([first, second], first, after.visible, true);
      expect(next.length).assertEqual(1);
      expect(next[0]).assertEqual(second);
      expect(Number(after.unread) - Number(before.unread)).assertEqual(-1);
      expect(Number(after.shownUnread) - Number(before.shownUnread)).assertEqual(-1);
    });

    it('inserts_in_either_direction_and_does_not_duplicate_timestamp_ties', 0, () => {
      const first: Article = new Article('a', 'f', 'F', 'A', '', '', '', 30);
      const middle: Article = new Article('b', 'f', 'F', 'B', '', '', '', 20);
      const last: Article = new Article('c', 'f', 'F', 'C', '', '', '', 10);
      const descending: Article[] = updateArticleMembership([first, last], middle, true, true);
      expect(descending[1]).assertEqual(middle);
      expect(updateArticleMembership(descending, middle, true, true)).assertEqual(descending);
      const ascending: Article[] = updateArticleMembership([last, first], middle, true, false);
      expect(ascending[1]).assertEqual(middle);
      const tie: Article = new Article('d', 'f', 'F', 'D', '', '', '', 20);
      expect(updateArticleMembership(descending, tie, true, true)[2]).assertEqual(tie);
    });

    it('unstar_and_unsave_remove_members_without_touching_unread_total', 0, () => {
      const article: Article = new Article('a', 'f', 'F', 'A', '', '', '', Date.now());
      article.starred = true;
      article.saved = true;
      const before: ArticleListState = new ArticleListState(article, ArticleFilter.STARRED, '');
      article.starred = false;
      const after: ArticleListState = new ArticleListState(article, ArticleFilter.STARRED, '');
      expect(updateArticleMembership([article], article, after.visible, true).length).assertEqual(0);
      expect(Number(after.unread) - Number(before.unread)).assertEqual(0);
      expect(Number(after.shownUnread) - Number(before.shownUnread)).assertEqual(-1);
      article.saved = false;
      expect(new ArticleListState(article, ArticleFilter.SAVED, '').visible).assertFalse();
    });

    it('archive_and_saved_exemption_change_membership', 0, () => {
      const priorRule: string = appSettings.archiveRule;
      try {
        appSettings.archiveRule = ArchiveRule.DAYS_7;
        const article: Article = new Article('a', 'f', 'F', 'A', '', '', '', Date.now() - 10 * 86400000);
        const before: ArticleListState = new ArticleListState(article, ArticleFilter.ALL, '');
        article.read = true;
        const archived: ArticleListState = new ArticleListState(article, ArticleFilter.ALL, '');
        expect(before.visible).assertTrue();
        expect(archived.visible).assertFalse();
        article.saved = true;
        expect(new ArticleListState(article, ArticleFilter.ALL, '').visible).assertTrue();
        article.saved = false;
        expect(new ArticleListState(article, ArticleFilter.ARCHIVED, '').visible).assertTrue();
      } finally {
        appSettings.archiveRule = priorRule;
      }
    });

    it('off_scope_and_hidden_articles_do_not_change_shown_unread', 0, () => {
      const article: Article = new Article('a', 'f', 'F', 'A', '', '', '', Date.now());
      const scoped: ArticleListState = new ArticleListState(article, ArticleFilter.ALL, 'other');
      expect(scoped.unread).assertTrue();
      expect(scoped.shownUnread).assertFalse();
      article.hidden = true;
      const hidden: ArticleListState = new ArticleListState(article, ArticleFilter.HIDDEN, '');
      expect(hidden.visible).assertTrue();
      expect(hidden.unread).assertFalse();
    });
  });
}
