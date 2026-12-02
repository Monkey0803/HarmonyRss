/* Run the production ArkWeb scripts against a controlled DOM boundary, then parse real results. */
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { load, silent } = require('./arkts-runtime.cjs');
const toc = load('service/ReaderToc', { '@kit.PerformanceAnalysisKit': { hilog: silent } });
let jumped = -1;
const heading = (text, index, tagName = 'H2') => ({ textContent: text, tagName,
  scrollIntoView(options) { assert.equal(options.block, 'start'); jumped = index; } });
const entries = [heading(' ',0), heading('  Quote "hello" · C:\\folder · 中文🙂  ',1),
  heading('\n\t',2), heading('Last heading',3,'H4')];
const reader = { querySelectorAll: selector => { assert.equal(selector,'h1,h2,h3,h4'); return entries; } };
const document = { querySelector: selector => { assert.equal(selector,'.reader'); return reader; },
  body: { querySelectorAll() { throw new Error('Site navigation must not be included when Reader exists'); } } };
const raw = vm.runInNewContext(toc.collectTocScript(), { document });
const parsed = toc.parseTocResult(raw);
assert.equal(parsed.length, 2); assert.equal(parsed[0].index, 1);
assert.equal(parsed[0].text, 'Quote "hello" · C:\\folder · 中文🙂'); assert.equal(parsed[1].index, 3);
console.log('PASS collection scopes to Reader, skips empty headings and keeps original indices');
const encoded = toc.parseTocResult(JSON.stringify(raw));
assert.equal(encoded[0].text, parsed[0].text); assert.equal(encoded[1].level, 4);
console.log('PASS double-encoded quotes, backslashes and Unicode survive parsing');
assert.equal(vm.runInNewContext(toc.gotoHeadingScript(parsed[1].index), { document }), '1'); assert.equal(jumped, 3);
assert.equal(vm.runInNewContext(toc.gotoHeadingScript(9000), { document }), '0');
console.log('PASS navigation selects the original heading rather than the filtered-list position');
const fallback = { querySelector: () => null, body: reader };
assert.equal(toc.parseTocResult(vm.runInNewContext(toc.collectTocScript(), { document: fallback })).length, 2);
console.log('PASS original-webpage mode falls back to body');
const large = Array.from({length: 2000}, (_,i) => heading('Chapter '+i,i));
const largeDoc = { querySelector: () => ({ querySelectorAll: () => large }) };
const many = toc.parseTocResult(vm.runInNewContext(toc.collectTocScript(), { document: largeDoc }));
assert.equal(many.length, 2000); assert.equal(many[1999].index, 1999);
console.log('PASS 2000-heading transport remains complete');
console.log('Passed 5 Reader TOC scenarios');
