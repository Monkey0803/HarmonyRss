import { describe, it, expect } from '@ohos/hypium';
import { FeedSource } from '../../../main/ets/model/Feed';
import { retainedOfflineSelection } from '../../../main/ets/service/OfflineDownloadService';

export default function offlineSelectionTest() {
  describe('OfflineSelection', () => {
    it('prunes_deleted_feed_and_last_group_without_affecting_other_groups', 0, () => {
      const first: FeedSource = new FeedSource('one', 'One', 'https://one.test/feed', '', 'Shared');
      const second: FeedSource = new FeedSource('two', 'Two', 'https://two.test/feed', '', 'Shared');
      const other: FeedSource = new FeedSource('three', 'Three', 'https://three.test/feed', '', 'Other');
      const afterFirst = retainedOfflineSelection([second, other], ['one', 'three'], ['Shared', 'Other']);
      expect(afterFirst.feedIds.join(',')).assertEqual('three');
      expect(afterFirst.groups.join(',')).assertEqual('Shared,Other');

      const afterLast = retainedOfflineSelection([other], afterFirst.feedIds, afterFirst.groups);
      expect(afterLast.feedIds.join(',')).assertEqual('three');
      expect(afterLast.groups.join(',')).assertEqual('Other');
    });
  });
}
