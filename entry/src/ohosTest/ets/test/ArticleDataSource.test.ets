import { describe, it, expect } from '@ohos/hypium';
import { ArticleDataSource, articleRowKey } from '../../../main/ets/viewmodel/ArticleDataSource';

import { Article } from '../../../main/ets/model/Feed';

class TestItem {
  readonly id: number;
  constructor(id: number) { this.id = id; }
}

class ChangeRecorder implements DataChangeListener {
  reloads: number = 0;
  added: number[] = [];
  changed: number[] = [];
  deleted: number[] = [];

  onDataReloaded(): void { this.reloads += 1; }
  onDataAdded(index: number): void {}
  onDataAdd(index: number): void { this.added.push(index); }
  onDataChanged(index: number): void {}
  onDataChange(index: number): void { this.changed.push(index); }
  onDataDeleted(index: number): void {}
  onDataDelete(index: number): void { this.deleted.push(index); }
  onDataMoved(from: number, to: number): void {}
  onDataMove(from: number, to: number): void {}
  onDatasetChange(dataOperations: DataOperation[]): void {}
}

export default function articleDataSourceTest() {
  describe('ArticleDataSource', () => {
    it('appends_visible_page_without_reloading_existing_rows', 0, () => {
      const source: ArticleDataSource = new ArticleDataSource();
      const listener: ChangeRecorder = new ChangeRecorder();
      source.registerDataChangeListener(listener);
      const first: TestItem = new TestItem(1);
      const second: TestItem = new TestItem(2);
      source.setItems([first]);
      source.setItems([first, second], true);
      expect(source.totalCount()).assertEqual(2);
      expect(source.getData(1)).assertEqual(second);
      expect(listener.reloads).assertEqual(1);
      expect(listener.added.join(',')).assertEqual('1');
    });

    it('same_objects_do_not_reload_existing_rows', 0, () => {
      const source: ArticleDataSource = new ArticleDataSource();
      const listener: ChangeRecorder = new ChangeRecorder();
      source.registerDataChangeListener(listener);
      const item: TestItem = new TestItem(1);
      source.setItems([item]);
      source.setItems([item]);
      expect(listener.reloads).assertEqual(1);
      expect(listener.added.length).assertEqual(0);
    });

    it('single_row_change_keeps_other_rows', 0, () => {
      const source: ArticleDataSource = new ArticleDataSource();
      const listener: ChangeRecorder = new ChangeRecorder();
      source.registerDataChangeListener(listener);
      const first: TestItem = new TestItem(1);
      const second: TestItem = new TestItem(2);
      source.setItems([first, second]);
      source.setItems([first, second], false, 1);
      expect(listener.reloads).assertEqual(1);
      expect(listener.changed.join(',')).assertEqual('1');
    });

    it('inserts_and_removes_middle_without_reloading_survivors', 0, () => {
      const source: ArticleDataSource = new ArticleDataSource();
      const listener: ChangeRecorder = new ChangeRecorder();
      const first: TestItem = new TestItem(1);
      const middle: TestItem = new TestItem(2);
      const last: TestItem = new TestItem(3);
      source.setItems([first, last]);
      source.registerDataChangeListener(listener);
      source.setItems([first, middle, last]);
      source.setItems([first, last]);
      expect(listener.reloads).assertEqual(0);
      expect(listener.added.join(',')).assertEqual('1');
      expect(listener.deleted.join(',')).assertEqual('1');
      expect(source.getData(1)).assertEqual(last);
    });

    it('replacement_and_reorder_publish_the_new_objects', 0, () => {
      const source: ArticleDataSource = new ArticleDataSource();
      const listener: ChangeRecorder = new ChangeRecorder();
      const first: TestItem = new TestItem(1);
      const last: TestItem = new TestItem(2);
      source.setItems([first, last]);
      source.registerDataChangeListener(listener);
      const replaced: TestItem = new TestItem(1);
      source.setItems([replaced, last]);
      expect(listener.deleted.join(',')).assertEqual('0');
      expect(listener.added.join(',')).assertEqual('0');
      expect(source.getData(0)).assertEqual(replaced);
      source.setItems([last, replaced]);
      expect(listener.reloads).assertEqual(1);
      expect(source.getData(0)).assertEqual(last);
    });

    it('append_hint_does_not_hide_a_changed_prefix', 0, () => {
      const source: ArticleDataSource = new ArticleDataSource();
      const listener: ChangeRecorder = new ChangeRecorder();
      const first: TestItem = new TestItem(1);
      const last: TestItem = new TestItem(2);
      source.setItems([first]);
      source.registerDataChangeListener(listener);
      source.setItems([last, first], true);
      expect(listener.added.join(',')).assertEqual('0');
      expect(source.getData(0)).assertEqual(last);
    });

    it('row_identity_survives_state_changes_but_rebinds_replacement', 0, () => {
      const article: Article = new Article('a', 'f', 'Feed', 'Title', '', '', '', 1);
      const key: string = articleRowKey(article);
      article.read = true;
      article.starred = true;
      article.saved = true;
      article.progressRatio = 0.5;
      article.offlineState = 'full';
      article.imageUrl = 'https://perfqa.invalid/new.png';
      article.author = 'Updated author';
      expect(articleRowKey(article)).assertEqual(key);
      const replacement: Article = new Article('a', 'f', 'Feed', 'New title', '', '', '', 1);
      expect(articleRowKey(replacement) === key).assertFalse();
    });

    it('empty_and_unregistered_sources_are_safe', 0, () => {
      const source: ArticleDataSource = new ArticleDataSource();
      const listener: ChangeRecorder = new ChangeRecorder();
      source.registerDataChangeListener(listener);
      source.registerDataChangeListener(listener);
      source.setItems([new TestItem(1)]);
      source.setItems([]);
      expect(source.totalCount()).assertEqual(0);
      expect(listener.deleted.join(',')).assertEqual('0');
      source.unregisterDataChangeListener(listener);
      source.setItems([new TestItem(2)]);
      expect(listener.reloads).assertEqual(1);
    });
  });
}
