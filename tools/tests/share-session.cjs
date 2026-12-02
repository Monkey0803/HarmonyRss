/* Production sharing state with controllable OS/template boundaries; no clipboard or network access. */
const assert = require('node:assert/strict');
const { load } = require('./arkts-runtime.cjs');
const model = load('model/Share');
const targets = load('service/ShareTargets', { '../model/Share': model });
let execute, copy, shareText, exportArticle, exportAll, articleContext;
let openTemplates = async () => {}, listTemplates = async () => [];
const service = { execute: (...args) => execute(...args), articleContext: a => articleContext(a),
  exportArticleHighlights: (...args) => exportArticle(...args), exportAllHighlights: (...args) => exportAll(...args) };
const { ShareViewModel } = load('viewmodel/ShareViewModel', { '../model/Share': model,
  '../service/ShareTargets': targets, '../service/ShareService': { shareService: service },
  '../service/ShareTemplates': { shareTemplates: { open: (...args) => openTemplates(...args), list: () => listTemplates() },
    render: (template, ctx) => ctx.title + ':template' },
  '../service/ArticleActions': { articleActions: { copyText: (...args) => copy(...args), shareText: (...args) => shareText(...args) } }
});
function deferred() { let resolve; let reject; const promise = new Promise((a,b) => { resolve=a; reject=b; }); return { promise, resolve, reject }; }
function context(id) { return new model.ShareContext(model.ShareKind.ARTICLE, id, 'https://example.com/' + id, '', '', [], 'body-' + id, '', '', id, 'Feed'); }
const template = new model.ShareTemplate('t', 'Template', '{title}');
let passed = 0;
const watchdog = setTimeout(() => { console.error('Share session tests timed out before completion'); process.exitCode = 1; }, 5000);
async function check(name, run) { openTemplates = async () => {}; listTemplates = async () => [];
  await run(); passed++; console.log('PASS ' + name); }
(async () => {
  for (const action of ['target', 'template', 'articleExport', 'allExport']) {
    await check(action + ' completion from a closed session cannot overwrite or unlock the new session', async () => {
      const calls = [];
      const effect = () => { const d = deferred(); calls.push(d); return d.promise; };
      execute = exportArticle = exportAll = effect;
      copy = shareText = async () => { await effect(); return true; };
      const vm = new ShareViewModel(); await vm.open({}, context('A')); vm.templates = [template];
      const run = () => action === 'target' ? vm.runTarget('system', {}) :
        action === 'template' ? vm.runTemplate('t', true, {}) :
        action === 'articleExport' ? vm.exportThisArticle({}) : vm.exportAll({});
      const first = run(); vm.close(); await vm.open({}, context('B')); vm.templates = [template];
      const second = run(); assert.equal(calls.length, 2); assert.equal(vm.busy, true);
      calls[0].resolve(new model.ShareResult(true, action, false, 'old-result'));
      assert.equal((await first).superseded, true);
      assert.equal(vm.busy, true); assert.notEqual(vm.lastResult.messageKey, 'old-result');
      calls[1].resolve(new model.ShareResult(true, action, false, 'new-result'));
      assert.equal((await second).superseded, false); assert.equal(vm.busy, false);
      assert.equal(vm.context.title, 'B');
    });
  }
  await check('duplicate taps remain blocked; rejected OS action produces failure and releases busy', async () => {
    const gate = deferred(); let calls = 0;
    execute = () => { calls++; return gate.promise; };
    const vm = new ShareViewModel(); await vm.open({}, context('A'));
    const first = vm.runTarget('system', {});
    assert.equal((await vm.runTarget('system', {})).messageKey, 'share_toast_busy'); assert.equal(calls, 1);
    gate.reject(new Error('OS action failed'));
    const failed = await first; assert.equal(failed.ok, false); assert.equal(vm.busy, false);
    assert.equal(failed.messageKey, 'toast_action_failed');
  });
  await check('late article-context lookup cannot open the earlier article', async () => {
    const gate = deferred(); articleContext = a => a.id === 'A' ? gate.promise : Promise.resolve(context('B'));
    const vm = new ShareViewModel(); const first = vm.openArticle({}, { id: 'A' });
    assert.equal(await vm.openArticle({}, { id: 'B' }), true);
    gate.resolve(context('A')); assert.equal(await first, false); assert.equal(vm.context.title, 'B');
  });
  await check('close during template initialization does not reopen a panel', async () => {
    const gate = deferred(); openTemplates = () => gate.promise;
    const vm = new ShareViewModel(); const opening = vm.open({}, context('A'));
    vm.close(); gate.resolve(); assert.equal(await opening, false); assert.equal(vm.context.articleId, '');
  });
  await check('out-of-order template reload keeps the latest list', async () => {
    const calls = []; listTemplates = () => { const d = deferred(); calls.push(d); return d.promise; };
    const vm = new ShareViewModel(); const first = vm.reloadTemplates(); const second = vm.reloadTemplates();
    calls[1].resolve([new model.ShareTemplate('new','New','new')]); await second;
    calls[0].resolve([new model.ShareTemplate('old','Old','old')]); await first;
    assert.equal(vm.templates[0].id, 'new');
  });
  assert.equal(passed, 8);
  console.log('Passed ' + passed + ' share session scenarios');
})().catch(e => { console.error(e); process.exitCode = 1; }).finally(() => clearTimeout(watchdog));
