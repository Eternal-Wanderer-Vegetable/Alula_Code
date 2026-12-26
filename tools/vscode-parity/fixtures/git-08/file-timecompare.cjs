// Exercise the pinned command methods with an in-memory host and no OS clipboard writes.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

const dir = path.join(checkout, 'extensions/git');
const manifest = JSON.parse(fs.readFileSync(path.join(dir, 'package.json')));
const menu = manifest.contributes.menus['timeline/item/context'];
const names = new Set(menu.map(item => item.command).filter(id => id.startsWith('git.timeline.')));
assert.equal(names.size, 6);
const text = fs.readFileSync(path.join(dir, 'src/commands.ts'), 'utf8');
const unit = ts.createSourceFile('commands.ts', text, ts.ScriptTarget.Latest, true);
const center = unit.statements.find(n => ts.isClassDeclaration(n) && n.name.text === 'CommandCenter');
const methods = center.members.filter(n => ts.isMethodDeclaration(n) &&
  /^(timeline|resolveTimeline|_resolveTimeline)/.test(n.name.text));
const source = 'class TestCenter {\n' + methods.map(n => n.getText(unit)).join('\n') + '\n}';
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;
const registered = new Set(), calls = [], clipboard = [];
const mocks = {
  command: id => () => { registered.add(id); },
  path,
  GitTimelineItem: { is: i => !!i.ref || i.ref === '' },
  commands: { executeCommand: (...args) => calls.push(args) },
  env: { clipboard: { writeText: text => clipboard.push(text) } },
  l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
  ViewColumn: { Active: 1 },
  Uri: { from: value => value },
  toGitUri: (uri, ref) => ({ uri, ref }),
  subject: message => message.split('\n')[0],
  toMultiFileDiffEditorUris: file => file,
};
const Center = new Function(...Object.keys(mocks), code + '\nreturn TestCenter;')(...Object.values(mocks));
assert.deepEqual(registered, names);
const instance = new Center();
const uri = { fsPath: '/repo/改名.txt', toString() { return this.fsPath; } };
const rootUri = { fsPath: '/repo' };
const first = { ref: '1'.repeat(40), shortRef: '11111111', message: 'first\n\n正文 😀',
  previousRef: 'empty', contextValue: 'git:file:commit', rootUri };
const last = { ...first, ref: '2'.repeat(40), previousRef: first.ref, shortRef: '22222222' };
const working = { ref: '', previousRef: '~' };
instance.model = { getRepository: root => root === rootUri && ({
  root: '/repo',
  getCommit: () => ({ hash: first.ref, parents: [], message: first.message }),
  getEmptyTree: () => 'empty',
  diffBetweenWithStats: (left, right) => [{ left, right, path: 'old.txt' }],
}) };

(async () => {
  await instance.timelineSelectForCompare(first, uri);
  assert.deepEqual(calls.pop(), ['setContext', 'git.timeline.selectedForCompare', true]);
  await instance.timelineCompareWithSelected(last, { ...uri, fsPath: '/another/改名.txt' });
  assert.equal(calls.length, 0);
  await instance.timelineCompareWithSelected(last, uri);
  assert.deepEqual(calls.pop().slice(0, 3), ['vscode.diff', { uri, ref: first.ref }, { uri, ref: last.ref }]);
  await instance.timelineCompareWithSelected(working, uri);
  assert.equal(calls.pop()[2], uri);
  await instance.timelineSelectForCompare(working, uri);
  await instance.timelineCompareWithSelected(first, uri);
  assert.equal(calls.pop()[1], uri);
  await instance.timelineCopyCommitId(first);
  await instance.timelineCopyCommitMessage(first);
  assert.deepEqual(clipboard, [first.ref, first.message]);
  await instance.timelineViewCommit(first, uri);
  const [command, input] = calls.pop();
  assert.equal(command, '_workbench.openMultiDiffEditor');
  assert.deepEqual(input.resources, [{ left: 'empty', right: first.ref, path: 'old.txt' }]);
  assert.equal(input.reveal.modifiedUri.ref, first.ref);
  await instance.timelineOpenDiff(first, uri);
  const diff = calls.pop();
  assert.equal(diff[1].ref, 'empty');
  assert.equal(diff[4].preserveFocus, true);
  console.log('PASS', [...registered], clipboard, input.title);
})().catch(error => { console.error(error); process.exitCode = 1; });
