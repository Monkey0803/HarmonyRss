const fs = require('node:fs');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const ts = require(process.env.HARMONYRSS_TYPESCRIPT_PATH || '/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript');
const path = require('node:path');
const root = process.env.HARMONYRSS_SOURCE_ROOT || process.cwd();
function load(file, deps) {
  const code = ts.transpileModule(fs.readFileSync(path.join(root, file), 'utf8'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021 }
  }).outputText;
  const module = { exports: {} };
  vm.runInNewContext(code, { exports: module.exports, module, require: (id) => {
    if (!(id in deps)) throw new Error('Unexpected dependency: ' + id);
    return deps[id];
  }, console, Map, JSON, Array, Object, Number });
  return module.exports;
}
(async () => {
  const constants = load('entry/src/main/ets/common/constants/PreferencesConstants.ets', {}).PreferencesConstants;
  const wc = load('entry/src/main/ets/common/constants/WidgetConstants.ets', {}).WidgetConstants;
  let disk = '[]', memory = disk;
  const pref = { getSync: () => memory, putSync: (_, value) => { memory = value; }, flush: async () => { disk = memory; } };
  const store = load('entry/src/main/ets/service/WidgetFormStore.ets', {
    '@kit.ArkData': { preferences: { getPreferences: async () => pref } },
    '../common/constants/PreferencesConstants': { PreferencesConstants: constants }
  }).WidgetFormStore;
  const updates = [], pending = [];
  const originalAdd = store.add.bind(store);
  store.add = (...args) => { const p = originalAdd(...args); pending.push(p); return p; };
  const context = { config: { colorMode: 0 }, resourceManager: { getConfigurationSync: () => ({ colorMode: 0 }) } };
  const provider = { updateForm: async (id, data) => updates.push({ id, data }) };
  const theme = { ThemeColorPrefs: { read: async () => '#123456' } };
  const math = { ThemeColorMath: { roles: () => ({ accent: '#123456' }) } };
  const colors = load('entry/src/main/ets/model/WidgetThemeColors.ets', { '../common/utils/ThemeColorMath': math });
  const ability = new (load('entry/src/main/ets/form/RssWidgetAbility.ets', {
    '@kit.FormKit': { FormExtensionAbility: class { constructor() { this.context = context; } },
      formBindingData: { createFormBindingData: data => data }, formProvider: provider,
      formInfo: { FormParam: { IDENTITY_KEY: 'id', DIMENSION_KEY: 'dimension' }, FormDimension: { Dimension_2_2: 1 } } },
    '@kit.AbilityKit': { ConfigurationConstant: { ColorMode: { COLOR_MODE_DARK: 1 } } },
    '@kit.PerformanceAnalysisKit': { hilog: { info() {}, error() {}, warn() {} } },
    '../service/ArticleServices': { articleDatabase: { open: async () => {} },
      articleRepository: { widgetSnapshot: async () => ({ unread: 1, titles: ['title'], ids: ['article'], lastFetchedAt: 0 }) } },
    '../common/constants/WidgetConstants': { WidgetConstants: wc },
    '../common/utils/DateUtil': { DateUtil: { clock: () => '' } },
    '../service/ThemeColorPrefs': theme, '../service/WidgetFormStore': { WidgetFormStore: store },
    '../common/utils/ThemeColorMath': math, '../model/WidgetThemeColors': colors
  }).default)();
  const settle = async () => { await Promise.all(pending); for (let i = 0; i < 20; i++) await Promise.resolve(); };
  ability.onAddForm({ parameters: { id: 'new-card', dimension: 1 } });
  await settle();
  assert.deepEqual(Array.from(await store.list(context)), ['new-card'], 'onAddForm must register card');
  assert.equal(updates[0].data.themeAccentLight, '#123456', 'initial refresh must include light accent');
  assert.equal(updates[0].data.themeAccentDark, '#123456', 'initial refresh must include dark accent');
  assert.deepEqual(JSON.parse(disk), ['new-card'], 'registration must flush to disk');
  console.log('PASS new-card registration and persistence');
  ability.onUpdateForm('old-card'); await settle();
  ability.onFormEvent('message-card', JSON.stringify({ [wc.PARAM_EVENT]: wc.EVENT_REFRESH })); await settle();
  ability.onUpdateForm('old-card'); await settle();
  assert.deepEqual(JSON.parse(disk), ['new-card', 'old-card', 'message-card']);
  console.log('PASS legacy-card repair, message refresh and deduplication');
  ability.onUpdateForm(''); await settle();
  assert.equal(JSON.parse(disk).length, 3);
  const sync = load('entry/src/main/ets/service/WidgetThemeSync.ets', {
    '@kit.FormKit': { formBindingData: { createFormBindingData: data => data }, formProvider: provider },
    '@kit.LocalizationKit': { resourceManager: { ColorMode: { DARK: 1 } } },
    './ThemeColorPrefs': theme, './WidgetFormStore': { WidgetFormStore: store },
    '../common/utils/ThemeColorMath': math, '../model/WidgetThemeColors': colors
  }).WidgetThemeSync;
  updates.length = 0; await sync.push(context);
  assert.deepEqual(updates.map(u => u.id), ['new-card', 'old-card', 'message-card']);
  assert(updates.every(u => u.data.themeAccent === '#123456'));
  assert(updates.every(u => u.data.themeAccentLight === '#123456'), 'theme push must include light accent');
  assert(updates.every(u => u.data.themeAccentDark === '#123456'), 'theme push must include dark accent');
  console.log('PASS registered cards receive theme update');
  ability.onRemoveForm('new-card'); for (let i = 0; i < 20; i++) await Promise.resolve();
  memory = disk;
  assert.deepEqual(Array.from(await store.list(context)), ['old-card', 'message-card']);
  console.log('PASS removal persisted; blank id ignored');
  await Promise.all([store.add(context, 'parallel-A'), store.add(context, 'parallel-B')]);
  assert.deepEqual(JSON.parse(disk), ['old-card', 'message-card', 'parallel-A', 'parallel-B'], 'parallel registration must retain both ids');
  await Promise.all([store.add(context, 'parallel-C'), store.remove(context, 'parallel-A')]);
  assert.deepEqual(JSON.parse(disk), ['old-card', 'message-card', 'parallel-B', 'parallel-C']);
  console.log('PASS concurrent registration and interleaved removal');
})().catch(e => { console.error(e); process.exitCode = 1; });
