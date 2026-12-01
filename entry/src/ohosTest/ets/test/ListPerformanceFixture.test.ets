/* Explicit opt-in, device-only list fixture. Never runs in the normal unit suite. */
import { describe, it, expect } from '@ohos/hypium';
import { abilityDelegatorRegistry } from '@kit.TestKit';
import { common, application } from '@kit.AbilityKit';
import { TestContext } from './TestContext';
import { relationalStore } from '@kit.ArkData';
import { fileIo as fs } from '@kit.CoreFileKit';

const PERF_BACKUP_DIR: string = '/data/storage/el2/base/haps/entry/files/list-perf-backup-20261201-v2';
const PERF_PREF_DIR: string = '/data/storage/el2/base/haps/entry/preferences';
const PERF_PREF_PATH: string = PERF_PREF_DIR + '/hds_app_settings_v1';
const PERF_DB_PATH: string = '/data/storage/el2/database/entry/rdb/harmony_rss.db';
const PERF_IMAGE_PATH: string = '/data/storage/el2/base/haps/entry/files/list-perf-fixture.png';
const PERF_IMAGE_SECOND_PATH: string = '/data/storage/el2/base/haps/entry/files/list-perf-fixture-second.png';

class ListPerfPreferenceFile {
  name: string = '';
  content: string = '';
}

class ListPerfTableDigest {
  name: string = '';
  rows: number = 0;
  hash: number = 2166136261;
}

class ListPerfManifest {
  count: number = 0;
  unread: number = 0;
  prefFiles: ListPerfPreferenceFile[] = [];
  tables: ListPerfTableDigest[] = [];
}

function writePerfText(path: string, content: string): void {
  const file: fs.File = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    fs.writeSync(file.fd, content);
    fs.fsyncSync(file.fd);
  } finally {
    fs.closeSync(file);
  }
}

async function mainModuleContext(): Promise<common.Context> {
  const ability: common.UIAbilityContext | undefined = TestContext.value;
  if (ability === undefined) {
    throw new Error('UIAbilityContext unavailable');
  }
  return application.createModuleContext(ability, 'entry');
}

async function openOriginalPerfDb(context: common.Context): Promise<relationalStore.RdbStore> {
  if (!fs.accessSync(PERF_DB_PATH)) {
    throw new Error('Original main-module database missing');
  }
  const config: relationalStore.StoreConfig = {
    name: 'harmony_rss.db', rootDir: '/data/storage/el2/database/entry/rdb',
    securityLevel: relationalStore.SecurityLevel.S1
  };
  const store: relationalStore.RdbStore = await relationalStore.getRdbStore(context, config);
  const paths: relationalStore.ResultSet = await store.querySql('PRAGMA database_list');
  try {
    if (!paths.goToFirstRow() || paths.getString(2) !== PERF_DB_PATH) {
      throw new Error('Unexpected original database path');
    }
  } finally {
    paths.close();
  }
  return store;
}

async function openPerfDb(context: common.Context): Promise<relationalStore.RdbStore> {
  const config: relationalStore.StoreConfig = {
    name: 'list_perf_working.db', securityLevel: relationalStore.SecurityLevel.S1
  };
  return await relationalStore.getRdbStore(context, config);
}

function publishPerfDb(path: string): void {
  // Main ability must be force-stopped. Only the test working store is open in this process.
  const staging: string = PERF_DB_PATH + '.listperf-staging';
  fs.copyFileSync(path, staging);
  const stagedFile: fs.File = fs.openSync(staging, fs.OpenMode.READ_WRITE);
  try {
    fs.fsyncSync(stagedFile.fd);
  } finally {
    fs.closeSync(stagedFile);
  }
  fs.renameSync(staging, PERF_DB_PATH);
  const suffixes: string[] = ['-wal', '-shm', '-dwr', '-compare'];
  for (let i: number = 0; i < suffixes.length; i += 1) {
    const sidecar: string = PERF_DB_PATH + suffixes[i];
    if (fs.accessSync(sidecar)) {
      fs.unlinkSync(sidecar);
    }
  }
}

async function perfCounts(store: relationalStore.RdbStore): Promise<ListPerfManifest> {
  const result: ListPerfManifest = new ListPerfManifest();
  const rs: relationalStore.ResultSet = await store.querySql(
    'SELECT COUNT(*), SUM(CASE WHEN is_read=0 THEN 1 ELSE 0 END) FROM articles');
  try {
    if (rs.goToFirstRow()) {
      result.count = rs.getLong(0);
      result.unread = rs.getLong(1);
    }
  } finally {
    rs.close();
  }
  return result;
}

function perfSqlIdentifier(name: string): string {
  return '"' + name.replace(/"/g, '""') + '"';
}

/** Deterministic, order-independent logical checksum of every SQLite table and cell. */
async function digestPerfTables(store: relationalStore.RdbStore): Promise<ListPerfTableDigest[]> {
  const tables: string[] = [];
  const names: relationalStore.ResultSet = await store.querySql(
    "SELECT name FROM sqlite_master WHERE type='table' ORDER BY name");
  try {
    while (names.goToNextRow()) {
      tables.push(names.getString(0));
    }
  } finally {
    names.close();
  }
  const result: ListPerfTableDigest[] = [];
  for (let i: number = 0; i < tables.length; i += 1) {
    const columns: string[] = [];
    const info: relationalStore.ResultSet = await store.querySql('PRAGMA table_info(' + perfSqlIdentifier(tables[i]) + ')');
    try {
      while (info.goToNextRow()) {
        columns.push('quote(' + perfSqlIdentifier(info.getString(1)) + ')');
      }
    } finally {
      info.close();
    }
    if (columns.length === 0) {
      continue;
    }
    const digest: ListPerfTableDigest = new ListPerfTableDigest();
    digest.name = tables[i];
    const rows: relationalStore.ResultSet = await store.querySql('SELECT ' + columns.join(" || '|' || ") +
      ' AS row_text FROM ' + perfSqlIdentifier(tables[i]) + ' ORDER BY row_text');
    try {
      while (rows.goToNextRow()) {
        const text: string = rows.getString(0) + '\n';
        digest.rows += 1;
        for (let j: number = 0; j < text.length; j += 1) {
          digest.hash = Math.imul(digest.hash ^ text.charCodeAt(j), 16777619) >>> 0;
        }
      }
    } finally {
      rows.close();
    }
    result.push(digest);
  }
  return result;
}

async function backupPerfOriginal(context: common.Context): Promise<void> {
  if (fs.accessSync(PERF_BACKUP_DIR)) {
    throw new Error('Backup already exists; refusing to overwrite original data');
  }
  fs.mkdirSync(PERF_BACKUP_DIR);
  fs.mkdirSync(PERF_BACKUP_DIR + '/preferences');
  const store: relationalStore.RdbStore = await openOriginalPerfDb(context);
  let manifest: ListPerfManifest = new ListPerfManifest();
  try {
    manifest = await perfCounts(store);
    const files: string[] = fs.listFileSync(PERF_PREF_DIR);
    for (let i: number = 0; i < files.length; i += 1) {
      const record: ListPerfPreferenceFile = new ListPerfPreferenceFile();
      record.name = files[i];
      record.content = fs.readTextSync(PERF_PREF_DIR + '/' + files[i]);
      fs.copyFileSync(PERF_PREF_DIR + '/' + files[i], PERF_BACKUP_DIR + '/preferences/' + files[i]);
      manifest.prefFiles.push(record);
    }
    manifest.tables = await digestPerfTables(store);
  } finally {
    await store.close();
  }
  // rootDir instances are read-only and cannot backup on this device. Replay a stopped raw snapshot
  // in an isolated writable working store, then verify every logical table before accepting it.
  fs.mkdirSync(PERF_BACKUP_DIR + '/raw');
  const workingPath: string = context.databaseDir + '/rdb/list_perf_working.db';
  const suffixes: string[] = ['', '-wal', '-shm', '-dwr', '-compare'];
  for (let i: number = 0; i < suffixes.length; i += 1) {
    const source: string = PERF_DB_PATH + suffixes[i];
    const target: string = workingPath + suffixes[i];
    if (fs.accessSync(target)) {
      fs.unlinkSync(target);
    }
    if (fs.accessSync(source)) {
      fs.copyFileSync(source, PERF_BACKUP_DIR + '/raw/harmony_rss.db' + suffixes[i]);
      if (suffixes[i] === '' || suffixes[i] === '-wal') {
        fs.copyFileSync(source, target);
      }
    }
  }
  const working: relationalStore.RdbStore = await openPerfDb(context);
  try {
    expect(JSON.stringify(await digestPerfTables(working))).assertEqual(JSON.stringify(manifest.tables));
    await working.backup(PERF_BACKUP_DIR + '/articles.original.db');
  } finally {
    await working.close();
  }
  writePerfText(PERF_BACKUP_DIR + '/manifest.json', JSON.stringify(manifest));
  writePerfText(PERF_BACKUP_DIR + '/READY', 'Backup completed before fixture writes');
  console.info('LIST_PERF_BACKUP count=' + manifest.count + ' unread=' + manifest.unread +
    ' tables=' + manifest.tables.length + ' prefFiles=' + manifest.prefFiles.length);
}

function putPerfXml(xml: string, key: string, tag: string, content: string): string {
  const stringPattern: RegExp = new RegExp('<string key="' + key + '">[\\s\\S]*?</string>', 'g');
  const numberPattern: RegExp = new RegExp('<(?:bool|double|int|long) key="' + key + '"[^>]*/>', 'g');
  const clean: string = xml.replace(stringPattern, '').replace(numberPattern, '');
  const node: string = tag === 'string' ? '<string key="' + key + '">' + content + '</string>' :
    '<' + tag + ' key="' + key + '" value="' + content + '"/>';
  return clean.replace('</preferences>', node + '</preferences>');
}

async function configurePerf(context: common.Context, group: string, layout: string): Promise<void> {
  if (!['none', 'feed', 'date'].includes(group) || !['text', 'thumb', 'card'].includes(layout)) {
    throw new Error('Unsupported list configuration');
  }
  let xml: string = fs.readTextSync(PERF_PREF_PATH);
  xml = putPerfXml(xml, 'listGroupMode', 'string', group);
  xml = putPerfXml(xml, 'listRowLayout', 'string', layout);
  xml = putPerfXml(xml, 'homeFilter', 'string', 'all');
  xml = putPerfXml(xml, 'listNewestFirst', 'bool', 'true');
  xml = putPerfXml(xml, 'archiveRule', 'string', 'off');
  xml = putPerfXml(xml, 'lastTabIndex', 'double', '0');
  xml = putPerfXml(xml, 'autoRefresh', 'string', 'off');
  xml = putPerfXml(xml, 'retentionMode', 'string', 'forever');
  xml = putPerfXml(xml, 'lastRetentionRun', 'double', Date.now().toString());
  xml = putPerfXml(xml, 'feedsMigrated', 'bool', 'true');
  xml = putPerfXml(xml, 'feedsMirrorDirty', 'bool', 'false');
  xml = putPerfXml(xml, 'rssFeeds', 'string', '[]');
  xml = putPerfXml(xml, 'cloudSyncEnabled', 'bool', 'false');
  xml = putPerfXml(xml, 'notifyNewArticles', 'bool', 'false');
  xml = putPerfXml(xml, 'notifyDigestEnabled', 'bool', 'false');
  xml = putPerfXml(xml, 'diagnosticsEnabled', 'bool', 'true');
  writePerfText(PERF_PREF_PATH, xml);
  const diagPath: string = PERF_PREF_DIR + '/hds_diagnostics_v1';
  if (fs.accessSync(diagPath)) {
    writePerfText(diagPath, putPerfXml(fs.readTextSync(diagPath), 'lastFrameAt', 'double', '0'));
  }
}

async function seedPerfUnsafe(context: common.Context, store: relationalStore.RdbStore, count: number,
  group: string, layout: string, mockUrl: string = ''): Promise<void> {
  if (![1000, 5000, 10000].includes(count)) {
    throw new Error('Only 1000, 5000 and 10000 article fixtures are supported');
  }
  // Permission and backup validation precede every destructive operation on the test copy.
  if (!fs.accessSync(PERF_BACKUP_DIR + '/READY')) {
    throw new Error('Original backup missing; run backup first');
  }
  if (fs.accessSync(PERF_BACKUP_DIR + '/RESTORED')) {
    throw new Error('Original already restored; fixture lifecycle is closed');
  }
  await configurePerf(context, group, layout);
  await store.restore(PERF_BACKUP_DIR + '/articles.original.db');
  const injected: common.UIAbilityContext | undefined = TestContext.value;
  if (injected === undefined) {
    throw new Error('Test resource context unavailable');
  }
  const bytes: Uint8Array = await injected.resourceManager.getMediaContent($r('app.media.bg_aurora'));
  const secondBytes: Uint8Array = await injected.resourceManager.getMediaContent($r('app.media.bg_sunset'));
  const image: fs.File = fs.openSync(PERF_IMAGE_PATH, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    fs.writeSync(image.fd, bytes.buffer);
  } finally {
    fs.closeSync(image);
  }
  const secondImage: fs.File = fs.openSync(PERF_IMAGE_SECOND_PATH,
    fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC);
  try {
    fs.writeSync(secondImage.fd, secondBytes.buffer);
  } finally {
    fs.closeSync(secondImage);
  }
  store.beginTransaction();
  try {
    const tables: string[] = ['articles', 'articles_fts', 'articles_fts_cjk', 'articles_trash',
      'article_tags', 'highlights', 'feeds', 'remote_accounts', 'remote_article_map', 'sync_outbox',
      'sync_records', 'sync_state'];
    for (let i: number = 0; i < tables.length; i += 1) {
      store.executeSync('DELETE FROM ' + tables[i]);
    }
    for (let i: number = 0; i < 20; i += 1) {
      store.executeSync('INSERT INTO feeds(id,title,url,enabled,position) VALUES(?,?,?,?,?)',
        ['perfqa-feed-' + i, 'PerfQA 来源 ' + i, i === 0 && mockUrl.length > 0 ? mockUrl :
          'https://perfqa.invalid/' + i, i === 0 && mockUrl.length > 0 ? 1 : 0, i]);
    }
    const now: number = 1796112000000;
    for (let i: number = 0; i < count; i += 1) {
      const id: string = 'perfqa-article-' + i;
      store.executeSync('INSERT INTO articles(id,feed_id,feed_title,title,link,summary,published_at,' +
        'is_read,is_starred,is_saved,fetched_at,image_url,author,link_key,title_key) ' +
        'VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)', [id, 'perfqa-feed-' + (i % 20), 'PerfQA 来源 ' + (i % 20),
        'PerfQA ' + i + ' 万篇列表性能测试：稳定节点与精准更新', 'https://perfqa.invalid/' + id,
        '固定摘要：覆盖中英文截断与图片占位。Article list performance sample.', now - i * 600000,
        i % 5 === 0 ? 1 : 0, i % 17 === 0 ? 1 : 0, i % 29 === 0 ? 1 : 0, now,
        i % 3 === 0 ? '' : 'file://' + (i % 3 === 1 ? PERF_IMAGE_PATH : PERF_IMAGE_SECOND_PATH), '作者 ' + (i % 7), 'https://perfqa.invalid/' + id, id]);
    }
    store.commit();
  } catch (error) {
    store.rollBack();
    throw new Error('Fixture transaction failed: ' + error.message);
  }
  const actual: ListPerfManifest = await perfCounts(store);
  expect(actual.count).assertEqual(count);
  const staged: string = PERF_BACKUP_DIR + '/fixture.ready.db';
  await store.backup(staged);
  publishPerfDb(staged);
  console.info('LIST_PERF_SEEDED count=' + actual.count + ' group=' + group + ' layout=' + layout);
}

async function seedPerf(context: common.Context, store: relationalStore.RdbStore, count: number,
  group: string, layout: string, mockUrl: string = ''): Promise<void> {
  if (!fs.accessSync(PERF_BACKUP_DIR + '/READY') || fs.accessSync(PERF_BACKUP_DIR + '/RESTORED') ||
    fs.accessSync(PERF_BACKUP_DIR + '/SEEDING')) {
    throw new Error('No ready fixture lifecycle, or previous seed interrupted; restore first');
  }
  writePerfText(PERF_BACKUP_DIR + '/SEEDING', 'Process death recovery: run explicit restore before continuing');
  try {
    await seedPerfUnsafe(context, store, count, group, layout, mockUrl);
    fs.unlinkSync(PERF_BACKUP_DIR + '/SEEDING');
  } catch (error) {
    // A SQL/image/preferences failure must never leave original articles paired with fixture settings.
    await restorePerf(context);
    throw new Error('Fixture failed; originals restored: ' + error.message);
  }
}

async function restorePerf(context: common.Context, closeLifecycle: boolean = true): Promise<void> {
  if (!fs.accessSync(PERF_BACKUP_DIR + '/READY')) {
    throw new Error('No complete backup available');
  }
  if (fs.accessSync(PERF_BACKUP_DIR + '/RESTORED')) {
    throw new Error('Fixture lifecycle already closed; refusing to overwrite subsequently added real data');
  }
  const manifest: ListPerfManifest = JSON.parse(fs.readTextSync(PERF_BACKUP_DIR + '/manifest.json'));
  publishPerfDb(PERF_BACKUP_DIR + '/articles.original.db');
  const original: relationalStore.RdbStore = await openOriginalPerfDb(context);
  let actual: ListPerfManifest = new ListPerfManifest();
  try {
    actual = await perfCounts(original);
    expect(actual.count).assertEqual(manifest.count);
    expect(actual.unread).assertEqual(manifest.unread);
    expect(JSON.stringify(await digestPerfTables(original))).assertEqual(JSON.stringify(manifest.tables));
  } finally {
    await original.close();
  }
  const existing: string[] = fs.listFileSync(PERF_PREF_DIR);
  const originalNames: string[] = manifest.prefFiles.map((record: ListPerfPreferenceFile): string => record.name);
  for (let i: number = 0; i < existing.length; i += 1) {
    if (!originalNames.includes(existing[i])) {
      fs.unlinkSync(PERF_PREF_DIR + '/' + existing[i]);
    }
  }
  for (let i: number = 0; i < manifest.prefFiles.length; i += 1) {
    const record: ListPerfPreferenceFile = manifest.prefFiles[i];
    fs.copyFileSync(PERF_BACKUP_DIR + '/preferences/' + record.name, PERF_PREF_DIR + '/' + record.name);
    expect(fs.readTextSync(PERF_PREF_DIR + '/' + record.name)).assertEqual(record.content);
  }
  writePerfText(PERF_BACKUP_DIR + (closeLifecycle ? '/RESTORED' : '/RESTORE_VERIFIED'),
    'Original database all-table logical checksums and exact preference bytes verified');
  if (fs.accessSync(PERF_BACKUP_DIR + '/SEEDING')) {
    fs.unlinkSync(PERF_BACKUP_DIR + '/SEEDING');
  }
  if (fs.accessSync(PERF_IMAGE_PATH)) {
    fs.unlinkSync(PERF_IMAGE_PATH);
  }
  if (fs.accessSync(PERF_IMAGE_SECOND_PATH)) {
    fs.unlinkSync(PERF_IMAGE_SECOND_PATH);
  }
  console.info('LIST_PERF_RESTORED count=' + actual.count + ' unread=' + actual.unread + ' preferences=exact');
}

async function cleanupPerfWorking(context: common.Context): Promise<void> {
  const stagedSuffixes: string[] = ['', '-wal', '-shm', '-dwr', '-compare'];
  for (let i: number = 0; i < stagedSuffixes.length; i += 1) {
    const staged: string = PERF_BACKUP_DIR + '/fixture.ready.db' + stagedSuffixes[i];
    if (fs.accessSync(staged)) {
      fs.unlinkSync(staged);
    }
  }
  const workingPath: string = context.databaseDir + '/rdb/list_perf_working.db';
  if (fs.accessSync(workingPath)) {
    await relationalStore.deleteRdbStore(context, 'list_perf_working.db');
  }
  // The first path probe created this empty app-root store; the initial raw snapshot had no such file.
  const probePath: string = context.databaseDir + '/rdb/harmony_rss.db';
  if (probePath !== PERF_DB_PATH && fs.accessSync(probePath)) {
    const probeConfig: relationalStore.StoreConfig = {
      name: 'harmony_rss.db', securityLevel: relationalStore.SecurityLevel.S1
    };
    const probe: relationalStore.RdbStore = await relationalStore.getRdbStore(context, probeConfig);
    let empty: boolean = false;
    try {
      const tables: relationalStore.ResultSet = await probe.querySql(
        "SELECT COUNT(*) FROM sqlite_master WHERE type='table'");
      try {
        empty = tables.goToFirstRow() && tables.getLong(0) === 0;
      } finally {
        tables.close();
      }
    } finally {
      await probe.close();
    }
    if (empty) {
      await relationalStore.deleteRdbStore(context, 'harmony_rss.db');
    }
  }
}

export default function listPerformanceFixtureTest(): void {
  const args: abilityDelegatorRegistry.AbilityDelegatorArgs = abilityDelegatorRegistry.getArguments();
  const action: string = args.parameters['listPerfAction'] ?? args.parameters['-s listPerfAction'] ?? '';
  if (action.length === 0) {
    return;
  }
  describe('ListPerformanceFixture', () => {
    it('explicit_device_fixture_operation', 0, async () => {
      const context: common.Context = await mainModuleContext();
      console.info('LIST_PERF_PATHS db=' + context.databaseDir + ' prefs=' + context.preferencesDir);
      if (action === 'probe') {
        expect(fs.accessSync(PERF_DB_PATH)).assertTrue();
        expect(fs.accessSync(PERF_PREF_PATH)).assertTrue();
        return;
      }
      if (action === 'backup') {
        await backupPerfOriginal(context);
        return;
      }
      if (action === 'restore' || action === 'restoreCheck') {
        await restorePerf(context, action === 'restore');
        if (action === 'restore') {
          await cleanupPerfWorking(context);
        }
        return;
      }
      const store: relationalStore.RdbStore = await openPerfDb(context);
      try {
        if (action === 'seed') {
          await seedPerf(context, store, Number(args.parameters['listPerfCount'] ?? args.parameters['-s listPerfCount'] ?? '0'),
            args.parameters['listPerfGroup'] ?? args.parameters['-s listPerfGroup'] ?? 'none', args.parameters['listPerfLayout'] ?? args.parameters['-s listPerfLayout'] ?? 'thumb',
            args.parameters['listPerfMockUrl'] ?? args.parameters['-s listPerfMockUrl'] ?? '');
        } else if (action === 'configure') {
          if (!fs.accessSync(PERF_BACKUP_DIR + '/READY') || fs.accessSync(PERF_BACKUP_DIR + '/RESTORED') ||
            fs.accessSync(PERF_BACKUP_DIR + '/SEEDING')) {
            throw new Error('No active fixture lifecycle');
          }
          writePerfText(PERF_BACKUP_DIR + '/SEEDING', 'Configuration interrupted: restore before continuing');
          try {
            await configurePerf(context, args.parameters['listPerfGroup'] ?? args.parameters['-s listPerfGroup'] ?? 'none',
              args.parameters['listPerfLayout'] ?? args.parameters['-s listPerfLayout'] ?? 'thumb');
            fs.unlinkSync(PERF_BACKUP_DIR + '/SEEDING');
          } catch (error) {
            await restorePerf(context);
            throw new Error('Configuration failed; originals restored: ' + error.message);
          }
        } else {
          throw new Error('Unsupported explicit fixture action');
        }
      } finally {
        await store.close();
        if (fs.accessSync(PERF_BACKUP_DIR + '/RESTORED')) {
          await cleanupPerfWorking(context);
        }
      }
    });
  });
}
