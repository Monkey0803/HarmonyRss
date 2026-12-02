/* Production backup round-trips and SQLite rollback regression coverage. */
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');
const { load, resultSet, silent } = require('./arkts-runtime.cjs');
class PlatformURL extends URL { static parseURL(value) { return new PlatformURL(value); } }
const settings = load('common/constants/SettingsConstants');
const constants = load('common/constants/RssConstants', { './SettingsConstants': settings });
const backup = load('model/Backup', { '../common/constants/RssConstants': constants, '../common/constants/SettingsConstants': settings });
const feed = load('model/Feed', { '../common/constants/SettingsConstants': settings, '../common/constants/RssConstants': constants,
  './Enclosure': load('model/Enclosure') });
const policy = load('service/BackupPolicy', { '../model/Backup': backup, '../model/Feed': feed,
  '../common/constants/PreferencesConstants': load('common/constants/PreferencesConstants') });
const codec = load('service/BackupCodec', { '../model/Backup': backup, '../common/constants/RssConstants': constants,
  '../common/constants/SettingsConstants': settings, './BackupPolicy': policy });
const platform = { '@kit.ArkTS': { url: { URL: PlatformURL } } };
const feeds = load('service/FeedStore', { '@kit.ArkData': {}, '../common/constants/PreferencesConstants': {}, '../model/Feed': feed,
  '../common/utils/UrlText': load('common/utils/UrlText', platform), './DedupeKeys': load('service/DedupeKeys', {
    ...platform, '../common/constants/RssConstants': constants }), '../model/DefaultFeeds': {},
  '../common/constants/SettingsConstants': settings, '../common/constants/RssConstants': constants, './ArticleServices': {} });
const schema = load('service/ArticleSchema', { '../common/constants/RssConstants': constants });
const { ArticleBackupRepository } = load('service/ArticleBackupRepository', { '@kit.PerformanceAnalysisKit': { hilog: silent },
  '../model/WebPagePreview': load('model/WebPagePreview'), '../model/Backup': backup, './BackupCodec': policy, './ArticleSchema': schema });
const db = new DatabaseSync(':memory:'); db.exec(schema.SQL_CREATE);
let rejectId = '';
function queryResult(sql, args) {
  const result = resultSet(db.prepare(sql).all(...args));
  result.getDouble = result.getLong;
  return result;
}
const store = { beginTransaction() { db.exec('BEGIN'); }, commit() { db.exec('COMMIT'); }, rollBack() { db.exec('ROLLBACK'); },
  querySql: async (sql, args = []) => queryResult(sql, args),
  querySqlSync: (sql, args = []) => queryResult(sql, args),
  executeSync(sql, args = []) { if (args[0] === rejectId) throw new Error('injected write failure'); return db.prepare(sql).run(...args); } };
const repository = new ArticleBackupRepository(store);
let local = [];
const mappingPath = require('node:path').join(__dirname, '../../entry/src/main/ets/service/BackupFeedMapping.ets');
const mappingDeps = require('node:fs').existsSync(mappingPath) ? {
  './BackupFeedMapping': load('service/BackupFeedMapping', { './FeedStore': feeds }) } : {};
const { BackupImportApplier } = load('service/BackupImportApplier', { '@kit.PerformanceAnalysisKit': { hilog: silent },
  '../model/Backup': backup, '../model/Share': load('model/Share'), './ArticleServices': {
    articleDatabase: { whenReady: async () => {}, getStore: () => store }, articleRepository: repository,
    highlightStore: { mergeHighlightsForBackup: async () => 0 } },
  './FeedStore': { ...feeds, feedStore: { load: async () => local, save(items) { local = items; } } },
  './TagStore': { tagStore: { mergeForBackup: async () => ({ added: 0, mapping: new Map() }), mergeArticleTagsForBackup: async () => 0 } },
  './SmartFolderStore': { smartFolderStore: { mergeForBackup: async () => 0 } },
  './RuleStore': { ruleStore: { mergeForBackup: async rules => { capturedRules = rules; return rules.length; } } },
  './SettingsStore': {}, './ShareTemplates': { shareTemplates: { open: async () => {}, list: async () => [] } },
  './ThemeController': {}, './LocaleController': {}, '../model/AppSettings': {}, '../common/constants/RssConstants': constants,
  ...mappingDeps });
let capturedRules = [];
const applier = new BackupImportApplier(() => {});
let passed = 0, failed = 0;
async function check(name, run) { try { await run(); passed++; console.log('PASS ' + name); } catch (e) { failed++; console.error('FAIL ' + name + ': ' + e.message); } }
function reset() { db.exec('DELETE FROM articles'); local = []; rejectId = ''; }
(async () => {
  await check('equivalent feed aliases restore articles and rule references to the retained local feed', async () => {
    reset(); local = [new feed.FeedSource('https://Example.com/feed/', 'Local', 'https://Example.com/feed/', '')];
    const doc = new backup.BackupDocument(); doc.feeds = [new backup.BackupFeed('https://example.com/feed', 'Backup')];
    doc.articles = [new backup.BackupArticle('alias-article', 'https://example.com/feed', 'Backup', 'Article')];
    const rule = new backup.BackupRule('r', 'Rule'); rule.feedIds = ['https://example.com/feed']; doc.rules = [rule];
    const summary = await applier.applyDocument({}, doc, false);
    assert.equal(summary.articlesAdded, 1); assert.equal(summary.skipped, 0); assert.equal(local.length, 1);
    assert.equal(db.prepare('SELECT feed_id FROM articles').get().feed_id, local[0].id);
    assert.equal(capturedRules[0].feedIds[0], local[0].id);
    const again = await applier.applyDocument({}, doc, false); assert.equal(again.articlesAdded, 0); assert.equal(again.articlesUpdated, 1);
  });
  await check('missing feeds remain skipped while standalone saved pages restore', async () => {
    reset(); const doc = new backup.BackupDocument(); doc.articles = [new backup.BackupArticle('missing', 'https://missing.test/feed'),
      new backup.BackupArticle('page', 'local:saved-web')]; const summary = await applier.applyDocument({}, doc, false);
    assert.equal(summary.articlesAdded, 1); assert.equal(summary.skipped, 1); assert.equal(summary.failed, 0);
  });
  await check('failed SQL batch rolls back, reports failure through applier, and later batches continue', async () => {
    reset(); local = [new feed.FeedSource('https://a.test/feed', 'A', 'https://a.test/feed', '')];
    const doc = new backup.BackupDocument();
    for (let i = 0; i < schema.BACKUP_BATCH_SIZE + 1; i++) doc.articles.push(new backup.BackupArticle('a' + i, local[0].id));
    rejectId = 'a1'; const summary = await applier.applyDocument({}, doc, false);
    assert.equal(summary.failed, schema.BACKUP_BATCH_SIZE); assert.equal(summary.articlesAdded, 1);
    assert.equal(db.prepare('SELECT count(*) n FROM articles').get().n, 1);
    rejectId = ''; const retry = await applier.applyDocument({}, doc, false);
    assert.equal(retry.failed, 0); assert.equal(retry.articlesAdded, schema.BACKUP_BATCH_SIZE);
  });
  await check('unavailable article store reports all records as failed', async () => {
    const counts = await new ArticleBackupRepository(undefined).mergeArticlesForBackup([new backup.BackupArticle('a', 'f')], ['f']);
    assert.equal(counts.failed, 1);
  });
  await check('export parse merge preserves forever and supported retention values with dirty fallback', async () => {
    for (const days of [-1, 0, 30, 90, 365]) {
      const f = new feed.FeedSource('https://keep.test/feed', 'Keep', 'https://keep.test/feed', ''); f.retentionDays = days;
      const doc = new backup.BackupDocument(); doc.feeds = [policy.sanitizeFeed(f)];
      const parsed = codec.parse(codec.serialize(doc)); assert.equal(parsed.feeds[0].retentionDays, days);
      assert.equal(feeds.mergeFeedsForBackup([], parsed.feeds)[0].retentionDays, days);
    }
    for (const days of [-2, -1.5, 'invalid']) {
      const parsed = codec.parse(JSON.stringify({ version: constants.RssConstants.BACKUP_VERSION, feeds: [{ url: 'https://keep.test/feed', retentionDays: days }] }));
      assert.equal(parsed.feeds[0].retentionDays, 0);
    }
  });
  db.close(); console.log('Backup regressions: ' + passed + ' passed, ' + failed + ' failed'); process.exitCode = failed ? 1 : 0;
})().catch(e => { console.error(e); db.close(); process.exitCode = 1; });
