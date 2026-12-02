/* 交互式批量订阅：先逐项解析，用户明确选择多候选，再逐项提交与重试。 */
import { BatchFeedItem, BatchResult, FeedPreview } from '../model/FeedPreview';
import { FeedError } from '../common/constants/RssConstants';

export class BatchFeedImportService {
  private preview: (url: string) => Promise<FeedPreview[]>;
  private commit: (preview: FeedPreview, group: string) => Promise<boolean>;
  private error: () => FeedError;

  constructor(preview: (url: string) => Promise<FeedPreview[]>,
    commit: (preview: FeedPreview, group: string) => Promise<boolean>, error: () => FeedError) {
    this.preview = preview;
    this.commit = commit;
    this.error = error;
  }

  async inspect(item: BatchFeedItem, active: () => boolean): Promise<void> {
    item.status = 'checking';
    try {
      const choices: FeedPreview[] = await this.preview(item.inputUrl);
      if (!active()) {
        return;
      }
      item.choices = choices;
      item.selectedUrl = choices.length === 1 ? choices[0].resolvedUrl : '';
      item.error = choices.length > 0 ? FeedError.NONE : this.error();
      item.status = choices.length > 0 ? 'ready' :
        (item.error === FeedError.DUPLICATE_URL ? 'duplicate' : 'failed');
    } catch (err) {
      if (active()) {
        item.status = 'failed';
        item.error = FeedError.FETCH_FAILED;
      }
    }
  }

  async commitSelected(items: BatchFeedItem[], group: string, active: () => boolean): Promise<BatchResult> {
    const result: BatchResult = new BatchResult();
    for (let i = 0; i < items.length && active(); i += 1) {
      const item: BatchFeedItem = items[i];
      if (item.status !== 'ready') {
        continue;
      }
      const preview: FeedPreview | undefined = item.choices.find((choice: FeedPreview): boolean =>
        choice.resolvedUrl === item.selectedUrl);
      if (preview === undefined) {
        continue;
      }
      try {
        const ok: boolean = await this.commit(preview, group);
        item.error = ok ? FeedError.NONE : this.error();
        item.status = ok ? 'added' : (item.error === FeedError.DUPLICATE_URL ? 'duplicate' : 'failed');
      } catch (err) {
        item.status = 'failed';
        item.error = FeedError.FETCH_FAILED;
      }
      if (item.status === 'added') {
        result.added += 1;
      } else if (item.status === 'duplicate') {
        result.duplicate += 1;
      } else {
        result.failed += 1;
      }
    }
    return result;
  }
}
