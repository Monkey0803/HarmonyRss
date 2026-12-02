/* Production search routing and SQL over isolated host SQLite. Not an ArkData/device benchmark. */
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');
const { load, resultSet, silent } = require('./arkts-runtime.cjs');
const total = process.argv.includes('--100k') ? 100000 : 1000;
const db = new DatabaseSync(':memory:');
const constants = load('common/constants/RssConstants');
const schema = load('service/ArticleSchema', { '../common/constants/RssConstants': constants });
const model = load('model/Search');
const tokenizer = load('service/CjkTokenizer');
const parser = load('service/SearchQueryParser', { '../model/Search': model });
const plan = load('service/SearchPlan', { '../model/Search': model,
  './CjkTokenizer': tokenizer, './SearchQueryParser': parser });
const base = load('service/ArticleDatabase', { '@kit.ArkData': {}, '@kit.PerformanceAnalysisKit': { hilog: silent },
  '../common/constants/RssConstants': constants, './SearchQueryParser': parser,
  './ArticleSchema': schema, './ArticleTableMigrator': {} });
const { ArticleSearchStore } = load('service/ArticleSearchStore', {
  '@kit.PerformanceAnalysisKit': { hilog: silent }, '../common/constants/RssConstants': constants,
  '../model/Search': model, './SearchQueryParser': parser, './SearchPlan': plan,
  './CjkTokenizer': tokenizer, '../common/utils/HtmlText': load('common/utils/HtmlText'),
  './ArticleDatabase': base, './ArticleSchema': schema
});
const store = { executeSync: (sql, args = []) => db.prepare(sql).run(...args),
  querySql: async (sql, args = []) => resultSet(db.prepare(sql).all(...args)),
  beginTransaction: () => db.exec('BEGIN'), commit: () => db.exec('COMMIT'), rollBack: () => db.exec('ROLLBACK') };
const search = new ArticleSearchStore(); search.store = store; search.ftsReady = true; search.cjkReady = true;
db.exec(schema.SQL_CREATE);
db.exec('CREATE VIRTUAL TABLE articles_fts USING fts5(article_id UNINDEXED,title,summary,plain_text,author);' +
  'CREATE VIRTUAL TABLE articles_fts_cjk USING fts5(article_id UNINDEXED,grams);' +
  'CREATE INDEX scale_order ON articles(published_at DESC);');
const insert = db.prepare('INSERT INTO articles(id,feed_id,feed_title,title,summary,plain_text,published_at,is_read) VALUES(?,?,?,?,?,?,?,?)');
const main = db.prepare('INSERT INTO articles_fts VALUES(?,?,?,?,?)');
const cjk = db.prepare('INSERT INTO articles_fts_cjk VALUES(?,?)');
const start = Date.now(); db.exec('BEGIN');
for (let i = 0; i < total; i++) {
  const id = 'scale-' + i, title = '鸿蒙系统 harmony article ' + i;
  insert.run(id, 'tech', 'Tech', title, '中文全文检索 summary', '鸿蒙新闻正文 content', 1000000 + i, i % 2);
  main.run(id, title, '中文全文检索 summary', '鸿蒙新闻正文 content', '');
  cjk.run(id, tokenizer.grams(title + ' 中文全文检索 summary 鸿蒙新闻正文 content', 10000));
}
db.exec('COMMIT');
(async () => {
  console.log('Dataset:', total, 'articles; setup', Date.now() - start, 'ms');
  for (const [raw, expected] of [['鸿', total], ['鸿蒙', total], ['鸿蒙系统', total],
    ['harmony', total], ['鸿蒙 from:Tech is:unread', total / 2]]) {
    const started = Date.now(); const page = await search.search(parser.parse(raw), 0, 30);
    assert.equal(page.total, expected); assert.equal(page.hits.length, 30);
    console.log(JSON.stringify({ query: raw, rows: page.total, millis: Date.now() - started, path: search.lastSearchPath }));
  }
  const inFlight = search.search(parser.parse('harmony'), 0, 30);
  const rebuilding = search.rebuildSearchIndex(() => {});
  const duringRequest = search.search(parser.parse('harmony'), 0, 30);
  const crossed = await inFlight;
  assert.equal(crossed.total, total); assert.equal(crossed.hits.length, 30);
  const during = await duringRequest;
  assert.equal(during.total, total); assert.equal(search.lastSearchPath, constants.SearchConstants.PATH_LIKE);
  await rebuilding;
  assert.equal((await search.search(parser.parse('harmony'), 0, 30)).total, total);
  const inFlightCjk = search.search(parser.parse('鸿蒙'), 0, 30);
  const rebuildingCjk = search.rebuildCjkIndex(() => {});
  const duringCjkRequest = search.search(parser.parse('鸿蒙'), 0, 30);
  const crossedCjk = await inFlightCjk;
  assert.equal(crossedCjk.total, total); assert.equal(crossedCjk.hits.length, 30);
  const duringCjk = await duringCjkRequest;
  assert.equal(duringCjk.total, total); assert.equal(search.lastSearchPath, constants.SearchConstants.PATH_LIKE);
  await rebuildingCjk;
  assert.equal((await search.search(parser.parse('鸿蒙'), 0, 30)).total, total);
  assert.equal(search.lastSearchPath, constants.SearchConstants.PATH_CJK);
  console.log('PASS full results for searches starting before/during main/CJK rebuild and after rebuild');
  const execute = store.executeSync;
  for (const table of ['articles_fts', 'articles_fts_cjk']) {
    let injected = false;
    store.executeSync = (sql, args) => {
      if (!injected && sql.startsWith('INSERT INTO ' + table + ' ')) {
        injected = true; throw new Error('injected row write failure');
      }
      return execute(sql, args);
    };
    try {
      if (table === 'articles_fts') await search.rebuildSearchIndex(() => {});
      else await search.rebuildCjkIndex(() => {});
      assert.equal(injected, true);
      assert.equal(table === 'articles_fts' ? search.isFtsReady() : search.isCjkIndexReady(), false);
      const result = await search.search(parser.parse(table === 'articles_fts' ? 'harmony' : '鸿蒙'), 0, 30);
      assert.equal(result.total, total); assert.equal(result.hits.length, 30);
      assert.equal(search.lastSearchPath, constants.SearchConstants.PATH_LIKE);
    } finally { store.executeSync = execute; }
  }
  console.log('PASS partial row-write failures invalidate indexes and preserve full search results');
})().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => db.close());
