/* Parsed backup references must follow the feed retained by URL-based merging. */
import { BackupDocument } from '../model/Backup';
import { FeedSource } from '../model/Feed';
import { feedMergeKey } from './FeedStore';

/** Only rewrite feed references; article IDs remain stable for highlights and tags. */
export function remapBackupFeedReferences(doc: BackupDocument, feeds: FeedSource[]): void {
  const byKey: Map<string, string> = new Map<string, string>();
  const ids: Set<string> = new Set<string>();
  for (let i = 0; i < feeds.length; i += 1) {
    const feed: FeedSource = feeds[i];
    ids.add(feed.id);
    const key: string = feedMergeKey(feed.url, feed.id);
    if (key.length > 0 && !byKey.has(key)) {
      byKey.set(key, feed.id);
    }
  }
  for (let i = 0; i < doc.articles.length; i += 1) {
    const id: string = doc.articles[i].feedId;
    if (!ids.has(id)) {
      doc.articles[i].feedId = byKey.get(feedMergeKey(id, '')) ?? id;
    }
  }
  for (let i = 0; i < doc.rules.length; i += 1) {
    doc.rules[i].feedIds = doc.rules[i].feedIds.map((id: string): string =>
      ids.has(id) ? id : (byKey.get(feedMergeKey(id, '')) ?? id));
  }
}
