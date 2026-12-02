/* Production policy + persistence on SQLite: no network calls or real clock waits. */
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');
const { load, resultSet, silent } = require('./arkts-runtime.cjs');
const settings = load('common/constants/SettingsConstants');
const constants = load('common/constants/RssConstants', { './SettingsConstants': settings });
const model = load('model/Feed', { '../common/constants/SettingsConstants': settings,
  '../common/constants/RssConstants': constants, './Enclosure': {} });
const policy = load('service/FeedFetchPolicy', { '../model/Feed': model,
  '../common/constants/RssConstants': constants });
const schema = load('service/ArticleSchema', { '../common/constants/RssConstants': constants });
const db = new DatabaseSync(':memory:');
class Predicates {
  constructor(table) { this.table = table; this.parts = []; this.args = []; }
  equalTo(key, value) { this.parts.push(key + ' = ?'); this.args.push(value); return this; }
  beginWrap() { this.parts.push('('); return this; }
  endWrap() { this.parts[this.parts.length-1] += ')'; return this; }
  or() { this.parts.push('OR'); return this; }
  greaterThan(key, value) { this.parts.push(key + ' > ?'); this.args.push(value); return this; }
  lessThanOrEqualTo(key, value) { this.parts.push(key + ' <= ?'); this.args.push(value); return this; }
}
let lastReadCount = 0;
const store = { executeSync: (sql, args = []) => db.prepare(sql).run(...args),
  querySqlSync: (sql, args = []) => { const rows = db.prepare(sql).all(...args); lastReadCount = rows.length; return resultSet(rows); },
  beginTransaction: () => db.exec('BEGIN'), commit: () => db.exec('COMMIT'), rollBack: () => db.exec('ROLLBACK'),
  updateSync(values, pred) { const keys = Object.keys(values);
    return Number(db.prepare('UPDATE ' + pred.table + ' SET ' + keys.map(k => k + ' = ?').join(',') +
      ' WHERE ' + pred.parts.join(' AND ').replaceAll('( AND ', '(').replaceAll(' AND OR AND ', ' OR ')).run(...Object.values(values), ...pred.args).changes); }
};
const { ArticleTableMigrator } = load('service/ArticleTableMigrator', {
  '@kit.PerformanceAnalysisKit': { hilog: silent }, '../common/constants/RssConstants': constants,
  './ArticleSchema': schema
});
const { FeedStore, encodeFeeds, decodeFeedRecords } = load('service/FeedStore', {
  '@kit.ArkData': { relationalStore: { RdbPredicates: Predicates } },
  '../common/constants/PreferencesConstants': {}, '../model/Feed': model,
  '../common/utils/UrlText': { UrlText: { normalizeUrlInput: s => s } },
  './DedupeKeys': { DedupeKeys: { link: s => s } }, '../model/DefaultFeeds': { DEFAULT_FEEDS: [] },
  '../common/constants/SettingsConstants': settings, '../common/constants/RssConstants': constants,
  './ArticleServices': { articleDatabase: { getStore: () => store } }
});
const feeds = new FeedStore(); const minute = 60000; const now = 100000000;
const feed = () => new model.FeedSource('a', 'A', 'https://example.com/feed', '');
let passed = 0;
function check(name, fn) { fn(); passed++; console.log('PASS ' + name); }
check('v10 migration preserves rows, adds default column and is idempotent', () => {
  db.exec(schema.SQL_CREATE_FEEDS.replace('last_attempt_at INTEGER NOT NULL DEFAULT 0, ', ''));
  db.exec("INSERT INTO feeds(id,url,title) VALUES('old','https://old.example','Old')");
  const migrator = new ArticleTableMigrator(store); migrator.createFeedTables(); migrator.createFeedTables();
  assert.equal(db.prepare("SELECT last_attempt_at FROM feeds WHERE id='old'").get().last_attempt_at, 0);
});
check('1..long term failures follow capped exponential delay and exact deadline', () => {
  for (let failures = 1; failures <= 25; failures++) {
    const f = feed(); f.failureCount = failures - 1;
    policy.recordFeedFailure(f, '503', constants.FeedError.HTTP_ERROR, now);
    const delay = Math.min(1440, 5 * 2 ** (failures - 1)) * minute;
    assert.equal(policy.nextFeedFetchAt(f, 15, now), now + delay);
    assert.equal(policy.isFeedFetchDue(f, 15, false, now + delay - 1), false);
    assert.equal(policy.isFeedFetchDue(f, 15, false, now + delay), true);
    assert.equal(policy.isFeedFetchDue(f, 15, true, now), true);
  }
});
check('successful or 304 fetch resets error and respects normal source interval', () => {
  const f = feed(); policy.recordFeedFailure(f, '503', constants.FeedError.HTTP_ERROR, now);
  policy.recordFeedSuccess(f, now + minute); f.fetchIntervalMinutes = 30;
  assert.equal(f.failureCount, 0); assert.equal(f.lastError, '');
  assert.equal(policy.nextFeedFetchAt(f, 15, now + minute), now + 31 * minute);
});
check('disabled, legacy and rollback cases remain recoverable', () => {
  const f = feed(); f.failureCount = 100;
  assert.equal(policy.isFeedFetchDue(f, 15, false, now), true);
  f.enabled = false; assert.equal(policy.isFeedFetchDue(f, 15, true, now), false);
  f.enabled = true; assert.equal(policy.isFeedFetchDue(f, 0, false, now), false);
  f.lastAttemptAt = now + minute; f.lastUpdated = now + minute;
  assert.equal(policy.isFeedFetchDue(f, 15, false, now), true);
});
check('JSON and RDB roundtrip retain local attempt timestamp', () => {
  const f = feed(); policy.recordFeedFailure(f, '503', constants.FeedError.HTTP_ERROR, now);
  assert.equal(decodeFeedRecords(encodeFeeds([f]))[0].lastAttemptAt, now);
  assert.equal(feeds.writeDb([f]), true);
  assert.equal(feeds.readFromDb()[0].lastAttemptAt, now);
});
check('background state survives stale foreground settings save without changing settings', () => {
  const stale = feeds.readFromDb()[0]; const fresh = feeds.readFromDb()[0];
  policy.recordFeedFailure(fresh, 'new503', constants.FeedError.HTTP_ERROR, now + minute);
  feeds.updateFetchStates([fresh]); stale.title = 'User title'; stale.enabled = false;
  assert.equal(feeds.writeDb([stale]), true);
  const restored = feeds.readFromDb()[0];
  assert.equal(restored.lastAttemptAt, now + minute); assert.equal(restored.failureCount, 2);
  assert.equal(restored.title, 'User title'); assert.equal(restored.enabled, false);
});
check('stale background completion cannot overwrite newer attempt or resurrect deleted source', () => {
  const old = feed(); policy.recordFeedSuccess(old, now);
  feeds.updateFetchStates([old]);
  assert.equal(feeds.readFromDb()[0].failureCount, 2);
  db.exec('DELETE FROM feeds'); feeds.updateFetchStates([old]); assert.equal(feeds.readFromDb().length, 0);
});
check('clock rollback can replace a future persisted timestamp and then respects backoff', () => {
  const future = feed(); policy.recordFeedFailure(future, 'future', constants.FeedError.HTTP_ERROR, Date.now() + 86400000);
  assert.equal(feeds.writeDb([future]), true);
  const current = feed(); policy.recordFeedFailure(current, 'current', constants.FeedError.HTTP_ERROR, Date.now());
  feeds.updateFetchStates([current]);
  const restored = feeds.readFromDb()[0]; assert.equal(restored.lastAttemptAt, current.lastAttemptAt);
  assert.equal(policy.isFeedFetchDue(restored, 15, false, Date.now()), false);
});
check('startup keeps healthy feed refresh but cannot bypass persisted failure backoff', () => {
  const f = feed(); assert.equal(policy.isFeedStartupFetchDue(f, 0, now), true);
  policy.recordFeedFailure(f, '503', constants.FeedError.HTTP_ERROR, now);
  assert.equal(policy.isFeedStartupFetchDue(f, 0, now + minute), false);
  assert.equal(policy.isFeedStartupFetchDue(f, 0, now + 5 * minute), true);
  assert.equal(policy.isFeedFetchDue(f, 0, true, now), true);
});
check('single-source health refresh reads only its row', () => {
  const current = feeds.readFromDb()[0]; const other = new model.FeedSource('other', 'Other', 'https://other.example/feed', '');
  assert.equal(feeds.writeDb([current, other]), true);
  const stale = feed(); feeds.refreshFetchStates([stale]);
  assert.equal(lastReadCount, 1); assert.equal(stale.lastAttemptAt, current.lastAttemptAt);
});
console.log('Passed ' + passed + ' feed backoff scenarios'); db.close();
