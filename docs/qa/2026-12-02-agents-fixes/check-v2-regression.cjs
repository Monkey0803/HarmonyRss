const fs = require('node:fs');
const {spawnSync} = require('node:child_process');
const assert = require('node:assert/strict');
const text = fs.readFileSync('AGENTS.md', 'utf8');
const command = text.slice(text.indexOf('### 自查命令')).match(/```sh\n([\s\S]*?)\n```/)[1];
const actual = spawnSync('zsh', ['-c',command], {encoding:'utf8'});
assert.equal(actual.status, 1, actual.stdout + actual.stderr);
console.log('PASS current project: no forbidden V1 matches');
const pattern = command.match(/\n  '([^\n]+)' \\\n/)[1];
const samples = [
 ['allowed V2', '@Entry\n@ComponentV2\nstruct A { @BuilderParam content: () => void; @Local n: number = 0; }', false],
 ['block comment', '/*\n@Component\n@State n: number;\nLocalStorage\n*/', false],
 ['line comment', '// @State LocalStorage HdsListItem', false],
 ['strings', 'const s = "@State HdsListItem"; const t = \'LocalStorage\'; const u = `@Component`;', false],
 ['escaped quotes', 'const s = "\\\" @State LocalStorage";', false],
 ['V1 after block comment', '/* comment */ @State n: number = 0;', true],
 ['V1 on same line', '@Entry @Component struct A {}', true],
 ['decorator newline', '@Entry\n(storage)\n@ComponentV2 struct A {}', true],
 ['container', 'const data = new LocalStorage();', true],
 ['forbidden imported component', 'import { HdsListItem } from "@kit.UIDesignKit";', true],
 ['all V1 decorators', '@Component @State @Prop @Link @Provide @Consume @Observed @ObjectLink @Watch @Track @Reusable @StorageLink @StorageProp @LocalStorageLink @LocalStorageProp', true],
 ['V2 container', 'AppStorageV2.connect(Model); PersistenceV2.connect(Model);', false]
];
for(const [name,source,expected] of samples) {
 const result = spawnSync('rg', ['-n','-U','--pcre2',pattern], {input:source,encoding:'utf8'});
 assert.equal(result.status, expected ? 0 : 1, name + ': ' + result.stderr);
 console.log('PASS ' + name);
}
