/* ReaderToc.test.ets — ArkWeb 目录结果解析边界。 */

import { describe, it, expect } from '@ohos/hypium';
import { parseTocResult, TocEntry } from '../../../main/ets/service/ReaderToc';

export default function readerTocTest() {
  describe('ReaderToc', () => {
    it('keeps_heading_index_and_skips_empty_labels', 0, () => {
      const items: TocEntry[] = parseTocResult('[{"level":2,"text":"Intro","index":3},{"text":""},{"text":"More"}]');
      expect(items.length).assertEqual(2);
      expect(items[0].level).assertEqual(2);
      expect(items[0].text).assertEqual('Intro');
      expect(items[0].index).assertEqual(3);
      expect(items[1].level).assertEqual(2);
      expect(items[1].index).assertEqual(2);
    });

    it('accepts_double_encoded_webview_result', 0, () => {
      const encoded: string = JSON.stringify('[{"level":3,"text":"Section","index":5}]');
      const items: TocEntry[] = parseTocResult(encoded);
      expect(items.length).assertEqual(1);
      expect(items[0].text).assertEqual('Section');
      expect(items[0].index).assertEqual(5);
    });

    it('treats_malformed_result_as_empty', 0, () => {
      expect(parseTocResult('not-json').length).assertEqual(0);
      expect(parseTocResult('null').length).assertEqual(0);
    });
  });
}
