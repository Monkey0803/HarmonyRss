/* Host adapter for running production ArkTS services at deterministic platform boundaries. */
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require(process.env.HARMONYRSS_TYPESCRIPT_PATH ||
  '/Applications/DevEco-Studio.app/Contents/tools/hvigor/hvigor/node_modules/typescript');
const root = path.resolve(__dirname, '../..');
const silent = { info() {}, warn() {}, error() {} };
function load(file, deps = {}) {
  const source = fs.readFileSync(path.join(root, 'entry/src/main/ets', file + '.ets'), 'utf8');
  const code = ts.transpileModule(source, { compilerOptions: {
    module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2021, experimentalDecorators: true
  } }).outputText;
  const module = { exports: {} };
  vm.runInNewContext(code, { module, exports: module.exports, require(id) {
    if (!(id in deps)) throw new Error('Unexpected dependency: ' + id + ' in ' + file);
    return deps[id];
  }, console: silent, ObservedV2: c => c, Trace() {}, setTimeout, clearTimeout,
  $r: name => ({ id: name }), Map, Set, Date, Math, JSON, Array, Object, Number, Error });
  return module.exports;
}
function resultSet(data) {
  let index = -1;
  const names = Object.keys(data[0] || {});
  return { goToNextRow: () => ++index < data.length,
    getString: col => String(data[index][typeof col === 'number' ? names[col] : col]),
    getLong: col => Number(data[index][typeof col === 'number' ? names[col] : col]),
    getColumnIndex: name => names.indexOf(name), close() {} };
}
module.exports = { load, resultSet, silent };
