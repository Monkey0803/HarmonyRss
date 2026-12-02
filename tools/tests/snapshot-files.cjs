/* Production snapshot IO against real files; simulate valid short IO and interrupted writes. */
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { TextEncoder, TextDecoder } = require('node:util');
const { load, silent } = require('./arkts-runtime.cjs');
const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'harmonyrss-snapshots-'));
const context = { filesDir: directory };
let maxWrite = Infinity, maxRead = Infinity, failAfter = Infinity, written = 0, failRename = false, failSync = false, zeroWrite = false;
const settings = load('common/constants/SettingsConstants');
const constants = load('common/constants/RssConstants', { './SettingsConstants': settings });
const model = load('model/Backup', { '../common/constants/RssConstants': constants, '../common/constants/SettingsConstants': settings });
let readCalls = 0, readTextCalls = 0, disallowFallback = false;
const fileIo = {
  OpenMode: { READ_ONLY: fs.constants.O_RDONLY, READ_WRITE: fs.constants.O_RDWR, CREATE: fs.constants.O_CREAT, TRUNC: fs.constants.O_TRUNC, EXCL: fs.constants.O_EXCL },
  accessSync(p) { try { fs.accessSync(p); return true; } catch (e) { if (e.code === 'ENOENT') return false; throw e; } },
  mkdirSync: (p, recursive) => fs.mkdirSync(p, { recursive }),
  open: async (p, flags) => ({ fd: fs.openSync(p, flags) }),
  close: async f => fs.closeSync(f.fd), closeSync: f => fs.closeSync(f.fd),
  async write(fd, bytes) {
    if (written >= failAfter) throw new Error('injected disk full');
    const b = typeof bytes === 'string' ? Buffer.from(bytes) : Buffer.from(bytes);
    const count = zeroWrite ? 0 : Math.min(b.length, maxWrite, failAfter - written);
    const size = fs.writeSync(fd, b, 0, count); written += size; return size;
  },
  async read(fd, bytes) { readCalls++; return fs.readSync(fd, Buffer.from(bytes), 0, Math.min(bytes.byteLength, maxRead), null); },
  stat: async p => { const s = typeof p === 'number' ? fs.fstatSync(p) : fs.statSync(p); return { size: s.size, mtime: s.mtimeMs / 1000 }; },
  listFile: async p => fs.readdirSync(p), readText: async p => { readTextCalls++; if (disallowFallback) throw new Error('fallback disabled for short-read verification'); return fs.readFileSync(p, 'utf8'); },
  unlink: async p => fs.unlinkSync(p),
  fsync: async fd => { if (failSync) throw new Error('injected sync failure'); fs.fsyncSync(fd); },
  rename: async (from, to) => { if (failRename) throw new Error('injected rename failure'); fs.renameSync(from, to); }
};
const files = load('service/BackupFiles', { '@kit.CoreFileKit': { fileIo },
  '@kit.ArkTS': { util: { generateRandomUUID: require('node:crypto').randomUUID, TextEncoder: { create: () => ({ encodeInto: s => new TextEncoder().encode(s) }) },
    TextDecoder: { create: () => ({ decodeToString: b => new TextDecoder().decode(b) }) } } },
  '@kit.PerformanceAnalysisKit': { hilog: silent }, '../common/constants/RssConstants': constants,
  '../model/Backup': model, './CloudBackupFiles': {} });
let passed = 0;
function reset() { maxWrite = maxRead = failAfter = Infinity; written = 0; failRename = failSync = zeroWrite = false; readCalls = readTextCalls = 0; disallowFallback = false; }
async function check(name, run) { reset(); await run(); passed++; console.log('PASS ' + name); }
const old = JSON.stringify({ body: '原来的恢复点🙂' });
const replacement = JSON.stringify({ body: '新恢复点中文🙂'.repeat(2000) });
(async () => {
  await check('partial UTF8 writes and reads are completed before publishing', async () => {
    maxWrite = 7; maxRead = 5; disallowFallback = true;
    const p = await files.writeSnapshot(context, 'short-io.json', replacement);
    assert.ok(p); assert.equal(await files.readSnapshot(p), replacement);
    assert.ok(readCalls > 1); assert.equal(readTextCalls, 0);
  });
  await check('failed replacement leaves previous restore point intact and removes temp file', async () => {
    const p = await files.writeSnapshot(context, 'preserve.json', old); written = 0; failAfter = 9;
    assert.equal(await files.writeSnapshot(context, 'preserve.json', replacement), '');
    reset(); assert.equal(await files.readSnapshot(p), old);
    assert.equal(fs.readdirSync(path.dirname(p)).some(n => n.includes('.tmp-')), false);
  });
  await check('zero progress, sync failure and rename failure never publish or truncate old file', async () => {
    for (const failure of ['zeroWrite','failSync','failRename']) {
      reset(); const p = await files.writeSnapshot(context, 'failure.json', old);
      reset(); if (failure === 'zeroWrite') zeroWrite = true;
      if (failure === 'failSync') failSync = true;
      if (failure === 'failRename') failRename = true;
      assert.equal(await files.writeSnapshot(context, 'failure.json', replacement), '');
      reset(); assert.equal(await files.readSnapshot(p), old);
    }
  });
  await check('daily overwrite publishes a complete new file', async () => {
    const p = await files.writeSnapshot(context, 'daily.json', old);
    assert.equal(await files.writeSnapshot(context, 'daily.json', replacement), p);
    assert.equal(await files.readSnapshot(p), replacement);
  });
  await check('interrupted temporary file is not a visible restore point', async () => {
    fs.writeFileSync(path.join(directory, 'backups', 'daily.json.tmp-interrupted'), 'partial');
    assert.equal((await files.listSnapshots(context)).some(s => s.fileName.includes('.tmp-')), false);
  });
  await check('retention sorts newest first and prunes only supplied entries', async () => {
    const before = new Set((await files.listSnapshots(context)).map(s => s.path));
    for (let i = 0; i < 5; i++) await files.writeSnapshot(context, 'qa-prune-' + i + '.json', String(i));
    const entries = (await files.listSnapshots(context)).filter(s => s.fileName.startsWith('qa-prune-')).reverse();
    assert.equal(await files.pruneSnapshots(entries, 2), 3);
    const left = (await files.listSnapshots(context));
    assert.deepEqual(Array.from(left.filter(s => s.fileName.startsWith('qa-prune-')), s => s.fileName), ['qa-prune-4.json','qa-prune-3.json']);
    for (const p of before) assert.equal(fs.existsSync(p), true);
    assert.equal(await files.pruneSnapshots(left.filter(s => s.fileName.startsWith('qa-prune-')), 2), 0);
  });
  console.log('Passed ' + passed + ' snapshot IO scenarios');
})().catch(e => { console.error(e); process.exitCode = 1; }).finally(() => fs.rmSync(directory, { recursive: true, force: true }));
