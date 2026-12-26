// Exercise the pinned commands, name prompt, generator and final Git argv
// without checking out anything in the reference source tree.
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
function methods(unit, type, names) {
  const cls = unit.statements.find(n => ts.isClassDeclaration(n) && n.name?.text === type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
const commands = parse('commands.ts');
const source = [
  commands.statements.find(n => ts.isFunctionDeclaration(n) && n.name.text === 'sanitizeBranchName').getText(),
  'class Center {',
  methods(commands, 'CommandCenter', ['branch','branchFrom','artifactGroupCreateBranch',
    'artifactCreateFrom','_branch','promptForBranchName']),
  '} class Repo {',
  methods(parse('git.ts'), 'Repository', ['branch']),
  methods(parse('repository.ts'), 'Repository', ['generateRandomBranchName']),
  '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;
const calls = [], config = { branchPrefix:'dev/', branchWhitespaceChar:'_', branchValidationRegex:'^dev/' };
let pick, input, box, cancel;
class RefItem { constructor(ref) { this.refName = ref; } }
const mocks = {
  Uri: { file: path => path },
  command: () => () => {},
  l10n: { t: (s,v) => s.replace('{0}',v) },
  workspace: { getConfiguration: () => ({ get: (key, fallback) => config[key] ?? fallback }) },
  window: {
    showQuickPick: async items => (await items)[pick],
    createInputBox: () => box = {
      show() { this.initial = this.value; },
      dispose() {},
      onDidHide(fn) { if (cancel) fn(); },
      onDidAccept(fn) { this.accept = fn; },
      onDidChangeValue(fn) {
        if (cancel) return;
        this.value = input;
        fn(input);
        this.accept();
      },
      onDidTriggerButton() {},
    },
  },
  RefItem, HEADItem: class {}, RefProcessor: class {},
  RefItemsProcessor: class { processRefs() { return [new RefItem('release'), new RefItem('origin/topic/part')]; } },
  RefType: { Head:0, RemoteHead:1, Tag:2 },
  dispose() {}, ThemeIcon: class {}, QuickInputButtonLocation: {}, InputBoxValidationSeverity:{Info:1},
  adjectives:['quiet'], animals:['fox'], colors:['blue'], NumberDictionary:{generate:()=>['123']},
  uniqueNamesGenerator: ({dictionaries,separator}) => dictionaries.flat().join(separator),
};
const { Center, Repo, sanitizeBranchName } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Repo,sanitizeBranchName};')(...Object.values(mocks));
const center = new Center(), repo = new Repo();
repo.exec = args => calls.push(args);
repo.getRefs = query => query.pattern === 'refs/heads' ? [{name:'dev/old'}] : [];
(async () => {
  assert.equal(sanitizeBranchName(' --one two..three.lock ', '-'), 'one-two-three-');
  input = 'dev/new branch';
  const id = 'f'.repeat(40);
  for (const [method, index, argument, ref] of [
    ['branch', null, undefined, 'HEAD'], ['branch', null, {id}, id],
    ['branchFrom', 0, undefined, 'HEAD'], ['branchFrom', 1, undefined, 'release'],
    ['branchFrom', 2, undefined, 'origin/topic/part'],
    ['artifactGroupCreateBranch', null, undefined, 'HEAD'], ['artifactCreateFrom', null, {id}, id],
  ]) {
    pick = index;
    await center[method](repo,argument);
    assert.deepEqual(calls.pop(), ['checkout','-q','-b','dev/new_branch','--no-track',ref]);
    assert.equal(box.initial,'dev/');
    assert.deepEqual(box.valueSelection,[4,4]);
    assert.equal(box.validationMessage.severity,1);
  }
  input = 'dev/old';
  await center.promptForBranchName(repo);
  assert.match(box.validationMessage,/already exists/);
  input = 'other';
  await center.promptForBranchName(repo);
  assert.match(box.validationMessage,/regex/);
  cancel = true;
  await center.branch(repo);
  pick = -1;
  await center.branchFrom(repo);
  assert.equal(calls.length, 0);
  config['branchRandomName.enable'] = true;
  config['branchRandomName.dictionary'] = ['colors','animals','numbers'];
  await center.promptForBranchName(repo);
  assert.equal(box.initial,'dev/blue_fox_123');
  assert.deepEqual(box.valueSelection,[4,16]);
  let attempts = 0;
  repo.getRefs = () => { attempts++; return [{}]; };
  assert.equal(await repo.generateRandomBranchName(),undefined);
  assert.equal(attempts,5);
  console.log('PASS 7 branch sources, --no-track, input, duplicate, regex, cancel and random retries');
})().catch(error => { console.error(error); process.exitCode = 1; });
