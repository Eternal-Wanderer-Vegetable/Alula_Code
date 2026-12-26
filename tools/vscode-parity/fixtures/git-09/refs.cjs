// Run the pinned picker, sort and artifact commands with an in-memory extension host.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

function parse(file) {
  const src = fs.readFileSync(path.join(checkout, 'extensions/git/src', file), 'utf8');
  return ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true);
}
function extract(unit, name) {
  return unit.statements.find(n => ts.isFunctionDeclaration(n) && n.name.text === name).getText();
}
const unit = parse('commands.ts');
const center = unit.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'CommandCenter');
const methods = center.members.filter(n => ts.isMethodDeclaration(n) &&
  /^artifact(CompareWith|Copy(CommitHash|BranchName|TagName))$/.test(n.name.text));
assert.equal(methods.length, 4);
const source = [
  extract(unit, 'createCheckoutItems'), extract(parse('artifactProvider.ts'), 'sortRefByName'),
  'class Center {', ...methods.map(n => n.getText()), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;
const clipboard = [], config = {}, calls = [], queries = [];
const types = ['local', 'remote', 'tags'];
const mocks = {
  command: () => () => {},
  l10n: { t: text => text },
  workspace: { getConfiguration: () => ({ get: key => config[key] }) },
  getCheckoutRefProcessor: (_, type) => types.includes(type) && type,
  getRemoteRefItemButtons: () => [],
  CheckoutItemsProcessor: class {
    constructor(_, processors) { this.processRefs = () => processors; }
  },
  RefType: { Head: 0, RemoteHead: 1, Tag: 2 },
  RefProcessor: class { constructor(kind) { this.kind = kind; } },
  RefItemsProcessor: class {
    constructor(_, processors) { this.processRefs = () => processors.map(p => p.kind); }
  },
  BranchItem: class { constructor(ref) { this.ref = ref; } },
  env: { clipboard: { writeText: text => clipboard.push(text) } },
};
const { createCheckoutItems, sortRefByName, Center } = new Function(...Object.keys(mocks),
  code + '\nreturn {createCheckoutItems, sortRefByName, Center};')(...Object.values(mocks));
const left = { name: 'origin/topic/part', commit: 'a'.repeat(40) };
const right = { name: 'release', id: 'b'.repeat(40) };
const repo = {
  getRefs: query => { queries.push(query); return []; },
  getCommit: id => ({ hash: id }),
};
(async () => {
  const names = ['main', 'topic/part', 'a', 'topic/nested/x', 'alpha/b'];
  assert.deepEqual(names.map(name => ({name})).sort(sortRefByName).map(r => r.name),
    ['alpha/b', 'topic/nested/x', 'topic/part', 'main', 'a']);
  for (const value of [undefined, [], 'all', 'local', 'tags', ['tags', 'remote']]) {
    config.checkoutType = value;
    const expected = !value?.length || value === 'all' ? types : [].concat(value);
    for (const detached of [false, true]) {
      config.showReferenceDetails = detached;
      assert.deepEqual(await createCheckoutItems(repo, detached),
        expected.filter(k => !detached || k !== 'tags'));
      assert.equal(queries.pop().includeCommitDetails, detached);
    }
  }
  const instance = new Center();
  instance._openChangesBetweenRefs = (...args) => calls.push(args);
  config.checkoutType = 'local';
  for (const item of [undefined, new mocks.BranchItem(left)]) {
    instance.pickRef = async picks => {
      assert.deepEqual(await picks, [0, 1, 2]);
      return item;
    };
    await instance.artifactCompareWith(repo, right);
  }
  assert.deepEqual(calls, [[repo, { id: left.commit, displayId: left.name },
    { id: right.id, displayId: right.name }]]);
  await instance.artifactCopyBranchName(repo, left);
  await instance.artifactCopyTagName(repo, right);
  await instance.artifactCopyCommitHash(repo, right);
  assert.deepEqual(clipboard, [left.name, right.name, right.id]);
  console.log('PASS sort, 12 checkout/detail combinations, compare direction, cancel and copy');
})().catch(error => { console.error(error); process.exitCode = 1; });
