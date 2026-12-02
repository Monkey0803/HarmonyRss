/* Runs production ArkTS services with deterministic platform boundaries and a real SQLite database. */
const assert = require('node:assert/strict');
const { DatabaseSync } = require('node:sqlite');
const { load, resultSet, silent } = require('./arkts-runtime.cjs');
let passed = 0;
async function check(name, run) { await run(); passed++; console.log('PASS ' + name); }
function deferred() {
  let resolve, reject;
  const promise = new Promise((res, rej) => { resolve = res; reject = rej; });
  return { promise, resolve, reject };
}
const remote = load('model/Remote');
const constants = load('common/constants/RssConstants', { './SettingsConstants': {} });
const db = new DatabaseSync(':memory:');
db.exec(`CREATE TABLE sync_outbox (article_id TEXT PRIMARY KEY, set_read INTEGER, read_value INTEGER,
  set_starred INTEGER, starred_value INTEGER, updated_at INTEGER, retries INTEGER, last_error TEXT);
  CREATE TABLE articles (id TEXT PRIMARY KEY, canonical_id TEXT DEFAULT '', is_read INTEGER DEFAULT 0,
    is_starred INTEGER DEFAULT 0, is_hidden INTEGER DEFAULT 0);`);
function rows(sql, args = []) { return db.prepare(sql).all(...args); }
const store = { executeSync: (sql, args = []) => db.prepare(sql).run(...args),
  querySqlSync: (sql, args = []) => resultSet(rows(sql, args)),
  querySql: async (sql, args = []) => resultSet(rows(sql, args)) };
const articleDatabase = { getStore: () => store };
const { RemoteOutboxStore } = load('service/RemoteOutboxStore', {
  '@kit.ArkData': {}, '@kit.PerformanceAnalysisKit': { hilog: silent },
  '../common/constants/RssConstants': constants, '../model/Remote': remote,
  './ArticleServices': { articleDatabase }
});
const outbox = new RemoteOutboxStore();
const { DedupeService } = load('service/DedupeService', {
  '@kit.ArkData': {}, '@kit.PerformanceAnalysisKit': { hilog: silent },
  '../model/Dedupe': {}, './ArticleServices': { articleDatabase }, './TagStore': {}, './DedupeKeys': {}
});
const groups = new DedupeService();
let mappings = [];
const accountStore = Object.assign(outbox, { allMappings: async () => mappings });
const repository = { loadStates: async ids => ids.map(id => {
  const row = rows('SELECT * FROM articles WHERE id = ?', [id])[0];
  return row && new remote.ArticleState(id, !!row.is_read, !!row.is_starred);
}).filter(Boolean) };
const { RemoteStateTransfer, collectRemoteIds } = load('service/remote/RemoteStateTransfer', {
  '../../model/Remote': remote, '../../common/constants/RssConstants': constants,
  '../ArticleServices': { articleRepository: repository }, '../DedupeService': { dedupeService: groups },
  '../RemoteAccountStore': { remoteAccountStore: accountStore }, './RemoteBackend': load('service/remote/RemoteBackend'),
  './RemoteSyncPlan': { decideState: (lr, ls, rr, rs, pending) => ({ read: pending ? lr : rr, starred: pending ? ls : rs }) }
});
const transfer = new RemoteStateTransfer();
function reset() { db.exec('DELETE FROM sync_outbox; DELETE FROM articles;'); mappings = []; }
function article(id, read = false, starred = false, canonical = '') {
  store.executeSync('INSERT INTO articles(id,is_read,is_starred,canonical_id) VALUES(?,?,?,?)', [id, +read, +starred, canonical]);
  mappings.push(new remote.RemoteMapping('r-' + id, id, 'feed'));
}
const translation = load('model/Translation');
const settings = { translateTargetLang: 'zh', languageMode: 'en', translateEnabled: true,
  translateAiEndpoint: 'https://example.com/v1/chat/completions', translateAiModel: 'test' };
const translateConstants = load('common/constants/TranslateConstants');
const protocol = load('service/AiTranslationProtocol', { '../common/constants/TranslateConstants': translateConstants,
  '../model/Translation': translation });
const policy = load('service/TranslationPolicy', { '../common/constants/TranslateConstants': translateConstants,
  '../common/constants/SettingsConstants': load('common/constants/SettingsConstants') });
const { TranslationViewModel } = load('viewmodel/TranslationViewModel', {
  '../model/Translation': translation, '../service/TranslationService': {}, '../service/TranslationPolicy': policy
});
function translated(text, lang = 'zh') {
  return new translation.TranslationResult([new translation.TranslationParagraph(text, '译文-' + text)], 'en', lang, 'ai', false, false);
}
(async () => {
  await check('outbox ack preserves modifications made while network request is pending', async () => {
    reset(); article('a'); outbox.enqueueState('a', true, undefined);
    const sent = await outbox.pendingItems(1);
    outbox.enqueueState('a', false, true);
    await outbox.ackItems(sent);
    const pending = await outbox.pendingItems(1);
    assert.equal(pending.length, 1); assert.equal(pending[0].readValue, false); assert.equal(pending[0].starredValue, true);
    assert.ok(pending[0].updatedAt > sent[0].updatedAt);
    await outbox.failItem(sent[0], 'old error'); assert.equal((await outbox.pendingItems(1))[0].retries, 0);
    await outbox.ackItems(pending); assert.equal(outbox.pendingArticleIds().size, 0);
  });
  await check('slow backend response cannot acknowledge a newer action', async () => {
    reset(); article('a'); outbox.enqueueState('a', true, undefined);
    const gate = deferred(); const started = deferred();
    const backend = { pushStateChanges: async () => { started.resolve(); return gate.promise; } };
    const pushing = transfer.pushStates({}, backend, {}, new remote.SyncResult());
    await started.promise; outbox.enqueueState('a', undefined, true);
    gate.resolve({ applied: ['r-a'], failed: [], errors: [] }); await pushing;
    assert.equal(outbox.pendingArticleIds().has('a'), true);
  });
  await check('page 20 with continuation is incomplete; exact end is complete', async () => {
    let calls = 0;
    const partial = await collectRemoteIds(async () => new remote.RemoteIdPage(['r' + (++calls)], 'next-' + calls));
    assert.equal(calls, 20); assert.equal(partial.complete, false); assert.equal(partial.ids.size, 20);
    calls = 0;
    const complete = await collectRemoteIds(async () => new remote.RemoteIdPage(['r' + (++calls)], calls === 20 ? '' : 'next-' + calls));
    assert.equal(complete.complete, true);
  });
  await check('repeated continuation stops safely without claiming a complete list', async () => {
    let calls = 0;
    const partial = await collectRemoteIds(async () => { calls++; return new remote.RemoteIdPage(['r'], 'loop'); });
    assert.equal(calls, 2); assert.equal(partial.complete, false);
  });
  await check('partial lists preserve absent local states and apply known positive states', async () => {
    reset(); article('missing', false, true); article('known', true, false);
    const backend = { fetchUnreadIds: async () => new remote.RemoteIdPage(['r-known'], 'loop'),
      fetchStarredIds: async () => new remote.RemoteIdPage(['r-known'], 'loop') };
    const result = new remote.SyncResult(); await transfer.pullStates({}, backend, {}, result);
    assert.equal(rows('SELECT is_read FROM articles WHERE id=?', ['missing'])[0].is_read, 0);
    assert.equal(rows('SELECT is_starred FROM articles WHERE id=?', ['missing'])[0].is_starred, 1);
    assert.equal(rows('SELECT is_read FROM articles WHERE id=?', ['known'])[0].is_read, 0);
    assert.equal(rows('SELECT is_starred FROM articles WHERE id=?', ['known'])[0].is_starred, 1);
    assert.ok(result.errors.includes('incomplete_state_snapshot'));
  });
  await check('pending protection includes entries after the first 2000', async () => {
    reset(); for (let i = 0; i < 2005; i++) { article('a' + i, false, true); outbox.enqueueState('a' + i, false, true); }
    const backend = { fetchUnreadIds: async () => new remote.RemoteIdPage([], ''), fetchStarredIds: async () => new remote.RemoteIdPage([], '') };
    await transfer.pullStates({}, backend, {}, new remote.SyncResult());
    assert.equal(rows('SELECT COUNT(*) AS n FROM articles WHERE is_read=0 AND is_starred=1')[0].n, 2005);
  });
  await check('final SQL guard protects an entire duplicate group', async () => {
    reset(); article('root'); article('child', false, false, 'root'); outbox.enqueueState('child', false, undefined);
    await groups.applyRead(['root'], true, true);
    assert.equal(rows('SELECT COUNT(*) AS n FROM articles WHERE is_read=1')[0].n, 0);
    await outbox.ackItems(await outbox.pendingItems(10)); await groups.applyRead(['root'], true, true);
    assert.equal(rows('SELECT COUNT(*) AS n FROM articles WHERE is_read=1')[0].n, 2);
  });
  await check('old article translation resolves last without replacing the current article', async () => {
    const first = deferred(), second = deferred();
    const service = { targetLanguage: () => 'zh', translateArticle: async (_, id) => (id === 'a' ? first : second).promise };
    const model = new TranslationViewModel(service);
    const a = model.openArticle({}, 'a', 'A'); const b = model.openArticle({}, 'b', 'B');
    second.resolve(translated('B')); await b; first.resolve(translated('A')); await a;
    assert.equal(model.paragraphs[0].original, 'B');
  });
  await check('language changes ignore old success and old error', async () => {
    const first = deferred(), second = deferred(); let target = 'zh', calls = 0;
    const model = new TranslationViewModel({ targetLanguage: () => target,
      translateArticle: async () => (++calls === 1 ? first : second).promise });
    const a = model.openArticle({}, 'a', 'A'); target = 'de'; const b = model.reload();
    second.resolve(translated('A', 'de')); await b;
    first.reject(new Error('old error')); await a;
    assert.equal(model.targetLang, 'de'); assert.equal(model.status, 'ready'); assert.equal(model.errorCode, '');
  });
  await check('closing selection invalidates an in-flight result and opening an article clears selection', async () => {
    const pending = deferred();
    const model = new TranslationViewModel({ targetLanguage: () => 'zh', translateSelection: async () => pending.promise,
      translateArticle: async () => translated('article') });
    const selecting = model.translateSelection({}, 'selection'); model.close(); pending.resolve('late'); await selecting;
    assert.equal(model.selectionTranslated, ''); assert.equal(model.selectionStatus, 'idle');
    model.selectionOriginal = 'stale'; await model.openArticle({}, 'a', 'article'); assert.equal(model.selectionOriginal, '');
  });
  await check('translation cache key separates changed source including text beyond translation limit', async () => {
    const key = text => protocol.aiCacheKey('a', 'zh', '', '', text);
    assert.notEqual(key('summary'), key('summary plus full article'));
    assert.notEqual(key('a'.repeat(25000) + 'x'), key('a'.repeat(25000) + 'y'));
    assert.equal(key('same'), key('same'));
  });
  const cache = new Map();
  const fakeStore = { open: async () => {}, getAi: async key => cache.get(key), putAi: (key, id, source, target, payload) =>
    cache.set(key, { payload, sourceLang: source, targetLang: target, provider: 'ai' }) };
  let networkCalls = 0;
  const { TranslationService } = load('service/TranslationService', {
    '@kit.LocalizationKit': { i18n: { System: { getSystemLanguage: () => 'en' } } },
    '@kit.PerformanceAnalysisKit': { hilog: silent }, '../model/AppSettings': { appSettings: settings },
    '../model/Translation': translation, '../common/constants/TranslateConstants': translateConstants,
    './HttpClient': {}, './TranslationPolicy': policy, './TranslationStore': { translationStore: fakeStore },
    './TranslateSecretStore': {}, './AiTranslationProtocol': protocol
  });
  const service = new TranslationService();
  service.translateParagraphs = async paragraphs => { networkCalls++; return paragraphs.map(text => '译文' + text); };
  await check('truncated cache hits retain the warning and avoid another network call', async () => {
    const text = 'English sentence. '.repeat(4000);
    const first = await service.translateArticle({}, 'long', text);
    const second = await service.translateArticle({}, 'long', text);
    assert.equal(first.truncated, true); assert.equal(second.truncated, true); assert.equal(second.fromCache, true);
    assert.equal(networkCalls, 1);
  });
  await check('summary becoming full text regenerates translation', async () => {
    const before = networkCalls; await service.translateArticle({}, 'changing', 'An English summary.');
    const full = await service.translateArticle({}, 'changing', 'An English summary.\n\nThe full article content.');
    assert.equal(full.fromCache, false); assert.equal(networkCalls, before + 2);
  });
  const settingConstants = load('common/constants/SettingsConstants');
  const commonConstants = load('common/constants/CommonConstants');
  const feedModel = load('model/Feed', { '../common/constants/SettingsConstants': settingConstants,
    '../common/constants/RssConstants': constants });
  const notifyModel = load('model/Notify');
  const notifySettings = { notifyNewArticles: true };
  const notifyPolicy = load('service/NotifyPolicy', { '../common/constants/SettingsConstants': settingConstants,
    '../common/constants/CommonConstants': commonConstants, '../model/Notify': notifyModel,
    '../model/AppSettings': { appSettings: notifySettings } });
  let queue = [], notificationArticles = new Map(), published = [], dnd = false, failPublish = false;
  let feedLoad = async () => [notificationFeed];
  let publishHook = () => {};
  const notificationFeed = new feedModel.FeedSource('f', 'Feed', 'https://example.com/rss', '');
  const notificationStore = { open: async () => {}, loadQueue: () => queue.slice(), saveQueue: items => { queue = items; },
    loadPolicy: () => new notifyModel.NotifyPolicy(dnd, 0, 1439, false, 20, []) };
  class Publisher {
    async publishNotification(...args) { published.push(args); publishHook(); return !failPublish; }
  }
  const { NotifyService } = load('service/NotifyService', {
    '@kit.NotificationKit': { notificationManager: { isNotificationEnabledSync: () => true } },
    '@kit.PerformanceAnalysisKit': { hilog: silent }, '../model/Notify': notifyModel,
    '../common/constants/CommonConstants': commonConstants, './NotifyPolicy': notifyPolicy,
    './NotifyStore': { notifyStore: notificationStore }, './ArticleServices': { articleRepository: {
      loadById: async id => notificationArticles.get(id) } }, './FeedStore': { feedStore: { load: (...args) => feedLoad(...args) } },
    './NotificationPublisher': { NotificationPublisher: Publisher }
  });
  const context = { resourceManager: { getStringSync: (name, count) => name + ':' + count } };
  function notifyArticle(id) { return new feedModel.Article(id, 'f', 'Feed', id, 'https://example.com/' + id, '', '', 1); }
  await check('DND queue excludes read hidden deleted duplicate and disabled-feed articles', async () => {
    const read = notifyArticle('read'); read.read = true;
    const hidden = notifyArticle('hidden'); hidden.hidden = true;
    const duplicate = notifyArticle('duplicate'); duplicate.canonicalId = 'root';
    const eligible = notifyArticle('eligible');
    notificationArticles = new Map([read, hidden, duplicate, eligible].map(a => [a.id, a]));
    queue = ['deleted', 'read', 'hidden', 'duplicate', 'eligible'].map(id => new notifyModel.NotifyQueueItem(id, 'f', 1));
    published = []; await new NotifyService().flushQueueIfDue(context);
    assert.equal(published.length, 1); assert.equal(published[0][3].endsWith(':1'), true);
    assert.equal(published[0][5], 'eligible'); assert.equal(queue.length, 0);
    notificationFeed.enabled = false; queue = [new notifyModel.NotifyQueueItem('eligible', 'f', 1)];
    published = []; await new NotifyService().flushQueueIfDue(context);
    assert.equal(published.length, 0); assert.equal(queue.length, 0); notificationFeed.enabled = true;
  });
  await check('DND enabled while queue is loading retains notifications without publishing', async () => {
    dnd = false; queue = [new notifyModel.NotifyQueueItem('eligible', 'f', 1)]; published = [];
    feedLoad = async () => { dnd = true; return [notificationFeed]; };
    await new NotifyService().flushQueueIfDue(context);
    assert.equal(published.length, 0); assert.equal(queue.length, 1);
    dnd = false; feedLoad = async () => [notificationFeed];
  });
  await check('notification failures and concurrently queued items remain for a later flush', async () => {
    queue = [new notifyModel.NotifyQueueItem('eligible', 'f', 1)]; failPublish = true;
    await new NotifyService().flushQueueIfDue(context); assert.equal(queue.length, 1);
    failPublish = false; publishHook = () => queue.push(new notifyModel.NotifyQueueItem('new', 'f', 2));
    await new NotifyService().flushQueueIfDue(context);
    assert.equal(queue.length, 1); assert.equal(queue[0].articleId, 'new'); publishHook = () => {};
  });
  await check('new local operation arriving during group expansion is protected by final SQL', async () => {
    reset(); article('root'); article('child', false, false, 'root');
    const original = groups.expandIds;
    groups.expandIds = async ids => {
      const expanded = await original.call(groups, ids); outbox.enqueueState('child', false, undefined); return expanded;
    };
    try { await groups.applyRead(['root'], true, true);
      assert.equal(rows('SELECT COUNT(*) AS n FROM articles WHERE is_read=1')[0].n, 0);
    } finally { groups.expandIds = original; }
  });
  const batchModel = load('model/FeedPreview', { '../common/constants/RssConstants': constants });
  const { BatchFeedImportService } = load('service/BatchFeedImportService', {
    '../model/FeedPreview': batchModel, '../common/constants/RssConstants': constants
  });
  await check('batch import requires explicit selection for multiple feeds and retries only failures', async () => {
    const a = { resolvedUrl: 'https://a.test/rss' }, b = { resolvedUrl: 'https://b.test/rss' };
    let commits = [], fail = true;
    const service = new BatchFeedImportService(async () => [a, b], async preview => {
      commits.push(preview.resolvedUrl); return !fail;
    }, () => constants.FeedError.FETCH_FAILED);
    const item = new batchModel.BatchFeedItem('https://site.test');
    await service.inspect(item, () => true); assert.equal(item.selectedUrl, '');
    await service.commitSelected([item], '', () => true); assert.equal(commits.length, 0);
    item.selectedUrl = b.resolvedUrl; await service.commitSelected([item], '', () => true);
    assert.equal(item.status, 'failed'); fail = false;
    await service.inspect(item, () => true); item.selectedUrl = a.resolvedUrl;
    await service.commitSelected([item], '', () => true); assert.equal(item.status, 'added');
    await service.commitSelected([item], '', () => true); assert.equal(commits.length, 2);
  });
  await check('batch parsing results after closing a panel cannot mutate its rows', async () => {
    const gate = deferred(); let active = true;
    const service = new BatchFeedImportService(async () => gate.promise, async () => true, () => constants.FeedError.NONE);
    const item = new batchModel.BatchFeedItem('https://closed.test');
    const pending = service.inspect(item, () => active); active = false;
    gate.resolve([{ resolvedUrl: 'https://closed.test/rss' }]); await pending;
    assert.equal(item.choices.length, 0);
  });
  let online = true, unmetered = true, downloads = [], contentHook = async () => {};
  const offlineArticles = new Map();
  const offlineSettings = { offlineEnabled: true, offlineWifiOnly: true, offlineFeedIds: ['f'], offlineGroups: [] };
  let lastRecord = '';
  const preferences = { getSync: () => lastRecord, putSync: (_, text) => { lastRecord = text; }, flush: async () => {} };
  const { OfflineDownloadService } = load('service/OfflineDownloadService', {
    '@kit.ArkData': { preferences: { getPreferences: async () => preferences } },
    '../common/constants/PreferencesConstants': load('common/constants/PreferencesConstants'),
    '../model/AppSettings': { appSettings: offlineSettings }, '../common/constants/SettingsConstants': settingConstants,
    './ArticleServices': { articleDatabase: { whenReady: async () => {} }, articleRepository: {
      offlineCandidates: async () => [...offlineArticles.values()], offlineState: async id => offlineArticles.get(id)?.cache || 'none',
      offlineCacheBytes: async () => 0, loadById: async id => offlineArticles.get(id)
    } }, './ArticleContentService': { articleContentService: { ensureReaderHtml: async article => {
      downloads.push(article.id); await contentHook(article); article.cache = 'full';
    } } }, './NetworkStatus': { NetworkStatus: { isOnline: () => online, isUnmetered: () => unmetered } },
    './SettingsStore': { settingsStore: { save() {} } }, './OfflineCacheBudget': { OFFLINE_CACHE_MAX_BYTES: 200000000 }
  });
  await check('offline stop finishes current article and retry resumes only remaining entries', async () => {
    offlineArticles.clear(); for (const id of ['a','b','c']) offlineArticles.set(id, { id, feedId: 'f', readerHtml: '', plainText: '' });
    downloads = []; const service = new OfflineDownloadService(); await service.configure({});
    contentHook = async () => { service.stop(); }; await service.prepare([{ id: 'f', enabled: true, fullTextMode: 'auto' }], true);
    assert.deepEqual(downloads, ['a']); assert.equal(service.reason, 'stopped'); assert.equal(service.retryCount, 2);
    const restored = new OfflineDownloadService(); await restored.configure({});
    assert.equal(restored.reason, 'stopped'); assert.equal(restored.retryCount, 2);
    offlineSettings.offlineEnabled = false; await restored.prepare([]);
    assert.equal(restored.reason, 'stopped'); assert.equal(restored.retryCount, 2);
    offlineSettings.offlineEnabled = true;
    contentHook = async () => {}; await restored.retryLast([{ id: 'f', enabled: true, fullTextMode: 'auto' }]);
    assert.deepEqual(downloads, ['a','b','c']); assert.equal(restored.reason, 'completed'); assert.equal(restored.retryCount, 0);
  });
  await check('offline failures are isolated and retry does not redownload successful articles', async () => {
    for (const article of offlineArticles.values()) article.cache = 'none'; downloads = [];
    const service = new OfflineDownloadService();
    contentHook = async article => { if (article.id === 'b') throw new Error('test failure'); };
    await service.prepare([{ id: 'f', enabled: true, fullTextMode: 'auto' }], true);
    assert.equal(service.failed, 1); assert.equal(service.retryCount, 1); assert.equal(service.reason, 'failed');
    contentHook = async () => {}; await service.retryLast([{ id: 'f', enabled: true, fullTextMode: 'auto' }]);
    assert.deepEqual(downloads, ['a','b','c','b']); assert.equal(service.completed, 1);
  });
  await check('offline network and Wi-Fi gates explain why automatic work is paused', async () => {
    const service = new OfflineDownloadService(); online = false; await service.prepare([]); assert.equal(service.reason, 'network');
    online = true; unmetered = false; await service.prepare([]); assert.equal(service.reason, 'wifi'); unmetered = true;
  });
  await check('discover health restores checked time and failure reason without network requests', async () => {
    let disk = '', fetches = 0;
    const prefs = { getSync: () => disk, putSync: (_, text) => { disk = text; }, flush: async () => {} };
    const { DiscoverHealthService } = load('service/DiscoverHealthService', {
      '@kit.ArkData': { preferences: { getPreferences: async () => prefs } },
      '../common/constants/RssConstants': constants, './DiscoverService': { normalizeFeedKey: s => s.toLowerCase() },
      './FeedService': { feedService: {}, resolveFeedAddress: async () => { fetches++; return []; } }
    });
    const service = new DiscoverHealthService(); await service.open({}); service.start(['https://failed.test/rss']);
    for (let i = 0; i < 10 && service.running; i++) await Promise.resolve();
    assert.equal(service.running, false); assert.equal(fetches, 1);
    const checkedAt = service.result('https://failed.test/rss').checkedAt;
    const restored = new DiscoverHealthService(); await restored.open({});
    assert.equal(restored.result('https://failed.test/rss').checkedAt, checkedAt);
    assert.equal(restored.result('https://failed.test/rss').error, constants.FeedError.NOT_A_FEED);
    assert.equal(fetches, 1);
    prefs.putSync = () => { throw new Error('full disk'); };
    restored.start(['https://second.test/rss','https://third.test/rss','https://fourth.test/rss']);
    for (let i = 0; i < 20 && restored.running; i++) await Promise.resolve();
    assert.equal(restored.running, false); assert.equal(restored.completed, 3);
  });
  await check('backup result includes additions from relationships folders rules and templates', async () => {
    const { BackupSummary } = load('model/Backup', { '../common/constants/RssConstants': constants,
      '../common/constants/SettingsConstants': settingConstants });
    const result = new BackupSummary();
    result.articleTagsAdded = 2; result.smartFoldersAdded = 3; result.rulesAdded = 4; result.templatesAdded = 5;
    assert.equal(result.totalAdded(), 14); assert.equal(result.hasChanges(), true);
  });
  await check('backup import counts all sections and isolates a failed section', async () => {
    const backup = load('model/Backup', { '../common/constants/RssConstants': constants,
      '../common/constants/SettingsConstants': settingConstants });
    const shareModel = load('model/Share');
    let applied = 0;
    const { BackupImportApplier } = load('service/BackupImportApplier', {
      './BackupFeedMapping': { remapBackupFeedReferences() {} },
      '@kit.PerformanceAnalysisKit': { hilog: silent }, '../model/Backup': backup,
      '../model/Share': shareModel, './ArticleServices': { articleDatabase: { whenReady: async () => {}, getStore: () => store },
        articleRepository: { mergeArticlesForBackup: async () => ({ added: 2, updated: 1, skipped: 0, failed: 0 }) },
        highlightStore: { mergeHighlightsForBackup: async () => 1 } },
      './FeedStore': { feedStore: { load: async () => [], save() {} }, mergeFeedsForBackup: () => [] },
      './TagStore': { tagStore: { mergeForBackup: async () => ({ added: 1, mapping: new Map([['tag', 'local-tag']]) }),
        mergeArticleTagsForBackup: async links => links.length } },
      './SmartFolderStore': { smartFolderStore: { mergeForBackup: async () => 3 } },
      './RuleStore': { ruleStore: { mergeForBackup: async () => { throw new Error('injected rule failure'); } } },
      './SettingsStore': {}, './ShareTemplates': { shareTemplates: { open: async () => {}, list: async () => [], saveAll: async () => true } },
      './ThemeController': {}, './LocaleController': {}, '../model/AppSettings': {},
      '../common/constants/RssConstants': constants
    });
    const doc = new backup.BackupDocument();
    doc.articleTags = [new backup.BackupArticleTag('root', 'tag')];
    doc.templates = [new backup.BackupTemplate('t', 'Template', '{url}', 0)];
    const summary = await new BackupImportApplier(() => { applied++; }).applyDocument({}, doc, false);
    assert.equal(summary.articleTagsAdded, 1); assert.equal(summary.smartFoldersAdded, 3);
    assert.equal(summary.rulesAdded, 0); assert.equal(summary.templatesAdded, 1);
    assert.equal(summary.failed, 1); assert.equal(summary.articlesAdded, 2); assert.equal(applied, 1);
  });
  const htmlDom = load('service/HtmlDom');
  const enclosure = load('model/Enclosure');
  const rssParser = load('service/RssParser', {
    '../common/constants/RssConstants': constants, '../common/utils/SummaryText': load('common/utils/SummaryText'),
    '../model/Enclosure': enclosure, './EnclosureCodec': load('service/EnclosureCodec', { '../model/Enclosure': enclosure })
  });
  const htmlSanitizer = load('service/HtmlSanitizer', { './HtmlDom': htmlDom, './RssParser': rssParser });
  const htmlText = load('common/utils/HtmlText');
  const { extractReadable } = load('service/Readability', { './HtmlDom': htmlDom, './HtmlSanitizer': htmlSanitizer,
    '../common/utils/HtmlText': htmlText, '../common/constants/RssConstants': constants });
  await check('complex article preserves code tables lazy images while stripping scripts and large navigation', async () => {
    const navigation = '<nav>' + Array.from({ length: 100 }, (_, i) => `<a href="/nav/${i}">menu ${i}</a>`).join('') + '</nav>';
    const body = '<article><h1>Article heading</h1><p>' + 'Readable text with real paragraphs and details. '.repeat(30) +
      '</p><pre><code>const total = 42;</code></pre><table><tr><th>Metric</th><td>Value</td></tr></table>' +
      '<img data-src="/image.png"><p>' + 'Another paragraph for extraction quality. '.repeat(20) + '</p></article>';
    const output = extractReadable('<html><body>' + navigation + body + '<script>danger()</script></body></html>', 'https://reader.test/story');
    assert.ok(output.includes('<pre>')); assert.ok(output.includes('<table>')); assert.ok(output.includes('const total = 42;'));
    assert.ok(output.includes('https://reader.test/image.png')); assert.ok(!output.includes('menu 99'));
    assert.ok(!output.includes('<script')); assert.ok(!output.includes('danger()'));
  });
  await check('empty unextractable page has no fabricated readable content', async () => {
    assert.equal(extractReadable('<html><head><title>Empty</title></head><body><script>run()</script></body></html>', 'https://reader.test/empty'), '');
  });
  console.log(`Passed ${passed} production-service regression scenarios.`);
})().catch(error => { console.error(error); process.exitCode = 1; }).finally(() => db.close());
