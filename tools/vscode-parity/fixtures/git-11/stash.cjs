// Run the pinned Git version gate, stash commands and both repository layers.
// The resource groups, dirty documents, editor tabs and Git responses are in memory.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

const extension = path.join(checkout, 'extensions/git');
const { contributes } = JSON.parse(fs.readFileSync(path.join(extension, 'package.json'), 'utf8'));
const properties = contributes.configuration.properties;
function parse(file) {
  const src = fs.readFileSync(path.join(extension, 'src', file), 'utf8');
  return ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true);
}
function methods(unit, type, names) {
  const cls = unit.statements.find(n => ts.isClassDeclaration(n) && n.name?.text === type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
function versionGate(node) {
  if (ts.isCallExpression(node) && node.arguments[1]?.text === 'gitVersion2.35') {
    return node.arguments[2].getText();
  }
  return ts.forEachChild(node, versionGate);
}
const git = parse('git.ts'), util = parse('util.ts');
const source = [
  ...['Versions', 'normalizePath', 'pathEquals', 'isDescendant'].map(name =>
    util.statements.find(n => n.name?.text === name).getText().replace(/^export /, '')),
  'class Git {', methods(git, 'Git', ['compareGitVersionTo']), '}',
  'function canStage(git) { return ' + versionGate(parse('main.ts')) + '; }',
  'class Center {', methods(parse('commands.ts'), 'CommandCenter',
    ['_stash', 'stash', 'stashStaged', 'stashIncludeUntracked']),
  '} class Repo {', methods(parse('repository.ts'), 'Repository', ['createStash', 'closeDiffEditors']),
  '} class Backend {', methods(git, 'Repository', ['createStash']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;
const bindings = new Map(), events = [], settings = {};
let message, answer, error;
const root = '/repo', partial = '/repo/partial', work = '/repo/work', extra = '/repo/new';
class Diff {
  constructor(scheme, fsPath) {
    this.original = { scheme: 'git' };
    this.modified = { scheme, fsPath };
  }
}
const tabs = [['git', partial], ['file', partial], ['file', work], ['file', extra],
  ['file', '/elsewhere']].map(([scheme, name]) => ({ input: new Diff(scheme, name) }));
const workspace = {
  textDocuments: [],
  getConfiguration(section, uri) {
    assert.deepEqual([section, uri], ['git', root]);
    return { get: key => settings[key] ?? properties['git.' + key].default };
  },
};
const mocks = {
  workspace, Uri: { file: value => value }, path: path.posix, normalize: path.posix.normalize,
  sep: '/', isWindows: false, isMacintosh: false,
  command: (id, options) => (_, key) => { assert(options.repository); bindings.set(id, key); },
  Operation: { Stash: readOnly => ({ readOnly }) }, GitErrorCodes: { NoLocalChanges: 'NoLocalChanges' },
  l10n: { t: (s, value) => s.replace('{0}', value) },
  TabInputTextDiff: Diff, TabInputNotebookDiff: class {}, TabInputTextMultiDiff: class {},
  window: {
    showInformationMessage(text) { events.push(text); },
    showWarningMessage(text, options, ...buttons) {
      assert.deepEqual(options, { modal: true });
      assert.deepEqual(buttons, ['Save All & Stash', 'Stash Anyway']);
      events.push(['warning', text.split('\n')[0]]);
      return buttons[answer];
    },
    showInputBox(options) {
      assert.equal(options.prompt, 'Optionally provide a stash message');
      assert.equal(options.placeHolder, 'Stash message');
      events.push(['input', options.value]);
      return message;
    },
    tabGroups: {
      all: [{ tabs }],
      close(selected, preserveFocus) {
        assert(preserveFocus);
        events.push(['close', ...selected.map(t => tabs.indexOf(t))]);
      },
    },
  },
};
const { Git, canStage, Center, Repo, Backend } = new Function(...Object.keys(mocks),
  code + '\nreturn {Git,canStage,Center,Repo,Backend};')(...Object.values(mocks));
const center = new Center(), repo = new Repo();
repo.root = root;
repo.repository = new Backend();
repo.run = (operation, fn) => { assert.equal(operation.readOnly, false); return fn(); };
repo.repository.exec = args => { events.push(args); if (error) throw error; };
repo.sourceControl = { commitTemplate: 'template' };
repo.inputBox = { value: 'draft' };
const normal = 'git.stash', include = 'git.stashIncludeUntracked', staged = 'git.stashStaged';
function group(...files) {
  return { resourceStates: files.map(fsPath => ({ resourceUri: { fsPath } })) };
}
function doc(fsPath, overrides = {}) {
  return { uri: { fsPath }, isDirty: true, isUntitled: false,
    save() { events.push(['save', fsPath]); return true; }, ...overrides };
}
function invoke(command) { return center[bindings.get(command)](repo); }
async function check(command, result, ...expected) {
  const draft = repo.inputBox.value;
  assert.equal(await invoke(command), result);
  assert.deepEqual(events.splice(0), expected);
  assert.equal(repo.inputBox.value, draft);
}
const none = 'There are no changes to stash.', noStage = 'There are no staged changes to stash.';
const one = ['warning', "The following file has unsaved changes which won't be included in the stash if you proceed: partial."];
const two = ['warning', 'There are 2 unsaved files.'];
const prompt = ['input', undefined], push = ['stash', 'push'];
(async () => {
  for (const command of [normal, include, staged]) {
    const enablement = contributes.commands.find(c => c.command === command).enablement;
    assert.equal(enablement, '!operationInProgress' + (command === staged ? ' && gitVersion2.35' : ''));
    for (const menu of ['commandPalette', 'git.stash', 'git.repositories.stash']) {
      const item = contributes.menus[menu].find(c => c.command === command);
      assert.equal((item.when || '').includes('gitVersion2.35'), command === staged);
    }
  }
  for (const [version, expected] of [['2.34.9', false], ['2.35.0-rc1', false],
    ['2.35', true], ['2.35.0.windows.1', true], ['2.46.1', true]]) {
    assert.equal(canStage(Object.assign(new Git(), { version })), expected);
  }
  assert.equal(properties['git.promptToSaveFilesBeforeStash'].default, 'always');
  assert.equal(properties['git.useCommitInputAsStashMessage'].default, false);
  assert.equal(properties['git.closeDiffOnOperation'].default, false);
  assert.equal(properties['git.untrackedChanges'].default, 'mixed');

  workspace.textDocuments = [doc(partial), doc(work), doc('/repo-other/dirty'),
    doc('/repo/new', { isUntitled: true }), doc('/repo/clean', { isDirty: false })];
  repo.indexGroup = group();
  repo.workingTreeGroup = group();
  repo.untrackedGroup = group();
  await check(normal, false, none);
  await check(include, false, none);
  await check(staged, false, noStage);
  repo.untrackedGroup = group(extra);
  await check(normal, false, none);
  await check(include, false, two); // cancel the save prompt
  repo.workingTreeGroup = group(partial, work);
  await check(staged, false, noStage);
  answer = 0;
  await check(normal, false, two, ['save', partial], ['save', work], prompt); // cancel message
  message = '';
  settings.promptToSaveFilesBeforeStash = 'staged';
  await check(normal, true, prompt, push);

  repo.indexGroup = group(partial);
  settings.promptToSaveFilesBeforeStash = 'always';
  settings.closeDiffOnOperation = true;
  await check(normal, true, one, ['save', partial], prompt, push, ['close', 0, 1, 2]);
  answer = 1;
  message = ' keep 😀 ';
  await check(include, true, one, prompt, [...push, '-u', '-m', message], ['close', 0, 1, 2, 3]);
  settings.useCommitInputAsStashMessage = true;
  await check(staged, true, one, ['input', 'draft'], [...push, '-S', '-m', message], ['close', 0]);
  settings.promptToSaveFilesBeforeStash = 'never';
  settings.closeDiffOnOperation = false;
  repo.inputBox.value = 'template';
  message = ' ';
  await check(normal, true, prompt, [...push, '-m', ' ']);

  // The pinned command awaits save() but does not inspect a resolved false.
  settings.promptToSaveFilesBeforeStash = 'staged';
  workspace.textDocuments = [doc(partial, { save() { events.push('save rejected'); return false; } })];
  answer = 0;
  message = '';
  await check(staged, true, one, 'save rejected', prompt, [...push, '-S']);
  workspace.textDocuments = [];
  repo.inputBox.value = 'draft';
  message = 'retry';
  error = { stderr: 'You do not have the initial commit yet' };
  await check(normal, false, ['input', 'draft'], [...push, '-m', message],
    'The repository does not have any commits. Please make an initial commit before creating a stash.');
  for (const stderr of ['No local changes to save', 'index failure']) {
    error = { stderr };
    await assert.rejects(invoke(normal), e => e === error);
    assert.equal(error.gitErrorCode, stderr.startsWith('No local') ? 'NoLocalChanges' : undefined);
    assert.deepEqual(events.splice(0), [['input', 'draft'], [...push, '-m', message]]);
    assert.equal(repo.inputBox.value, 'draft');
  }
  console.log('PASS Git 2.35 menu gate, three stash push modes, resource groups, dirty saves, cancellation, commit input, diff closing and errors');
})().catch(error => { console.error(error); process.exitCode = 1; });
