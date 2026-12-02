/* Execute production foreground/background orchestration with controlled network boundaries. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { load, silent } = require('./arkts-runtime.cjs');
const settings = load('common/constants/SettingsConstants');
const constants = load('common/constants/RssConstants', { './SettingsConstants': settings });
const model = load('model/Feed', { '../common/constants/SettingsConstants': settings,
  '../common/constants/RssConstants': constants, './Enclosure': {} });
const policy = load('service/FeedFetchPolicy', { '../model/Feed': model,
  '../common/constants/RssConstants': constants });
const appSettings = { autoRefresh: settings.AutoRefreshInterval.MIN_15 };
let persisted = new Map(); let snapshots = []; let requested = []; let fetch;
const clone = f => Object.assign(new model.FeedSource(f.id, f.title, f.url, ''), f);
const feedStore = { load: async () => snapshots,
  refreshFetchStates(feeds) { for (const f of feeds) { const p = persisted.get(f.id);
    if (p && p.lastAttemptAt > f.lastAttemptAt) Object.assign(f, p); } },
  updateFetchStates(feeds) { for (const f of feeds) persisted.set(f.id, clone(f)); }
};
const deps = {};
const source = fs.readFileSync('entry/src/main/ets/viewmodel/FeedViewModel.ets', 'utf8');
for (const m of source.matchAll(/from\s+'([^']+)'/g)) deps[m[1]] = {};
Object.assign(deps, {
  '../service/FeedFetchPolicy': policy, '../model/Feed': model,
  '../common/constants/RssConstants': constants, '../common/constants/SettingsConstants': settings,
  '../common/constants/CommonConstants': load('common/constants/CommonConstants'),
  '../model/AppSettings': { appSettings }, '../service/FeedStore': { feedStore }
});
const { FeedViewModel } = load('viewmodel/FeedViewModel', deps);
const foreground = new FeedViewModel(); const blocked = new model.FeedSource('blocked', '', '', '');
policy.recordFeedFailure(blocked, '503', constants.FeedError.HTTP_ERROR);
foreground.feeds = [blocked];
const workDeps = {
  '@kit.BackgroundTasksKit': { WorkSchedulerExtensionAbility: class {} },
  '@kit.PerformanceAnalysisKit': { hilog: silent }, '../model/Feed': model,
  '../service/FeedFetchPolicy': policy, '../service/FeedStore': { feedStore },
  '../service/FeedService': { feedService: { fetchFeed: async url => { requested.push(url); return fetch(url); } } },
  '../service/ArticleServices': { articleDatabase: { open: async () => {} }, articleRepository: { insertNew: () => [] } },
  '../service/ArticleMapper': { toArticles() {} }, '../service/SettingsStore': { settingsStore: { load: async () => {} } },
  '../model/AppSettings': { appSettings }, '../service/NotifyService': { notifyService: { flushQueueIfDue: async () => {}, maybeSendDigest: async () => {} } },
  '../service/RetentionService': { retentionService: { configure() {}, setFeeds() {}, purgeExpired: async () => {}, runNow: async () => {} } },
  '../service/RuleService': {}, '../service/SyncService': { syncService: { syncInBackground: async () => {} } },
  '../service/OfflineDownloadService': { offlineDownloadService: { configure: async () => {}, prepare: async () => {} } },
  '../common/constants/SettingsConstants': settings, '../common/constants/RssConstants': constants
};
const Scheduler = load('workscheduler/RssWorkScheduler', workDeps).default;
(async () => {
  await foreground.refreshAll(true, true);
  assert.ok(foreground.lastUpdated > 0); assert.equal(foreground.loading, false);
  foreground.lastUpdated -= 16 * 60000;
  blocked.lastAttemptAt -= 16 * 60000;
  let automatic = false;
  const original = foreground.refreshAll.bind(foreground);
  foreground.refreshAll = async force => { assert.equal(force, undefined); automatic = foreground.gateFeeds(foreground.feeds, false).length === 1; };
  foreground.maybeAutoRefresh(); assert.equal(automatic, true);
  foreground.refreshAll = original;
  console.log('PASS all startup feeds in backoff still auto-recover when due');
  appSettings.autoRefresh = settings.AutoRefreshInterval.OFF; blocked.fetchIntervalMinutes = 15;
  automatic = false; foreground.refreshAll = async () => { automatic = true; };
  foreground.maybeAutoRefresh(); assert.equal(automatic, true);
  foreground.refreshAll = original; appSettings.autoRefresh = settings.AutoRefreshInterval.MIN_15;
  console.log('PASS foreground honors explicit source interval while global auto-refresh is off');
  snapshots = ['A','B'].map(id => new model.FeedSource(id, id, id, ''));
  policy.recordFeedFailure(snapshots[0], 'expired 503', constants.FeedError.HTTP_ERROR, Date.now() - 3600000);
  fetch = async url => {
    if (url === 'A') { const newer = clone(snapshots[1]); policy.recordFeedFailure(newer, 'foreground failure', constants.FeedError.HTTP_ERROR); persisted.set('B', newer); }
    return { notModified: true, etag: '', lastModified: '' };
  };
  await new Scheduler().fetchAll();
  assert.deepEqual(requested, ['A']); assert.equal(persisted.get('B').failureCount, 1);
  assert.equal(persisted.get('A').lastError, ''); assert.equal(persisted.get('A').failureCount, 0);
  console.log('PASS background waiting on A sees foreground B failure before sending B; 304 resets A');
  snapshots = [new model.FeedSource('invalid', '', 'invalid', '')]; persisted = new Map(); requested = [];
  fetch = async () => ({ notModified: false, etag: '', lastModified: '' });
  await new Scheduler().fetchAll();
  assert.equal(persisted.get('invalid').failureCount, 1);
  assert.equal(persisted.get('invalid').lastErrorCode, constants.FeedError.PARSE_ERROR);
  console.log('PASS non-feed response is a persisted background failure');
})().catch(err => { console.error(err); process.exitCode = 1; });
