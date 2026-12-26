// Execute the pinned stash deletion commands, write lifecycle, error handler and artifact refresh
// with an in-memory editor host and simulated Git responses. No stash is mutated.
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
function parse(file) {
  const src = fs.readFileSync(path.join(extension, 'src', file), 'utf8');
  return ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => (!ts.isTypeAliasDeclaration(n) && n.name?.text === name) ||
    (ts.isVariableStatement(n) && n.declarationList.declarations[0].name.text === name));
}
function methods(unit, type, names) {
  const cls = declaration(unit, type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
const commands = parse('commands.ts'), git = parse('git.ts');
const operations = declaration(parse('operation.ts'), 'Operation').declarationList.declarations[0].initializer;
const source = [
  'const Operation = { ' + operations.properties.find(p => p.name.text === 'Stash').getText() + ' };',
  declaration(parse('uri.ts'), 'fromGitUri').getText().replace(/^export /, ''),
  declaration(parse('util.ts'), 'filterEvent').getText().replace(/^export /, ''),
  declaration(parse('artifactProvider.ts'), 'GitArtifactProvider').getText().replace(/^export /, ''),
  declaration(commands, 'StashItem').getText(),
  ...['STASH_FORMAT', 'stashRegex', 'parseGitStashes', 'getGitErrorCode'].map(key => declaration(git, key).getText()),
  'class Center {', methods(commands, 'CommandCenter', ['createCommand', 'showErrorNotification',
    'pickStash', 'getStashFromUri', 'stashDrop', 'stashDropAll', 'stashDropEditor', '_stashDrop', 'artifactStashDrop']),
  '} class Repo {', methods(parse('repository.ts'), 'Repository',
    ['run', 'retryRun', 'getStashes', 'dropStash']),
  '} class Backend {', methods(git, 'Repository', ['getStashes', 'dropStash']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const bindings = new Map(), events = [];
let pick, selectedRepo, confirm, duringConfirmation, failure;
const mocks = {
  command: (id, options = {}) => (_, key) => { bindings.set(id, { key, options }); },
  l10n: { t: (s, value) => s.replace('{0}', value) },
  GitError: class extends Error {}, GitErrorCodes: new Proxy({}, { get: (_, key) => key }),
  OperationKind: { Stash: 'stash' }, RepositoryState: { Idle: 'idle' },
  Icons: {}, workspace: {}, EventEmitter: class { fire(groups) { events.push(groups); } },
  timeout: ms => events.push(['delay', ms]),
  commands: { executeCommand: id => events.push(id) },
  window: {
    async showQuickPick(items, { placeHolder }) {
      const rows = await items;
      assert.equal(placeHolder, 'Pick a stash to drop');
      events.push(rows.map(item => item.label));
      return rows[pick];
    },
    showInformationMessage(message) { events.push(message); },
    showWarningMessage(text, options, ...buttons) {
      assert.deepEqual(options, { modal: true });
      assert.deepEqual(buttons, ['Yes']);
      events.push(text);
      duringConfirmation?.();
      return confirm ? buttons[0] : undefined;
    },
    showErrorMessage(text, options, ...buttons) {
      assert.deepEqual(options, { modal: true });
      assert.deepEqual(buttons, ['Open Git Log', 'Show Command Output']);
      events.push(text);
    },
  },
};
const { Center, Repo, Backend, GitArtifactProvider, getGitErrorCode } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Repo,Backend,GitArtifactProvider,getGitErrorCode};')(...Object.values(mocks));
const [a, b, c, d] = Array.from('abcd', value => value.repeat(40));
function repository(root, entries) {
  const repo = new Repo();
  repo.root = root;
  repo.entries = entries;
  repo.state = 'idle';
  repo._operations = { start() {}, end() {} };
  repo._onRunOperation = { fire() {} };
  repo.historyProvider = { onDidChangeHistoryItemRefs() {} };
  repo.onDidRunOperation = fn => { repo._onDidRunOperation = { fire: fn }; };
  new GitArtifactProvider(repo, {});
  repo.optimisticUpdateEnabled = () => false;
  repo.updateModelState = () => events.push(['refresh', root]);
  repo.repository = new Backend();
  repo.repository.exec = args => {
    events.push([root, ...args]);
    if (args[1] === 'list') {
      return { stdout: repo.entries.map((oid, n) =>
        [oid, a + ' ' + c, 'stash@{' + n + '}', 'On main: same', '1', '2'].join('\n') + '\0').join('') };
    }
    if (failure) throw failure;
    if (args[1] === 'clear') repo.entries.length = 0;
    else {
      assert.equal(args[1], 'drop');
      const index = Number(/^stash@\{(\d+)\}$/.exec(args[2])[1]);
      if (!repo.entries.splice(index, 1).length) throw { stderr: 'No stash found.' };
    }
  };
  return repo;
}
const left = repository('/left', [a, b]), right = repository('/right', [c]);
const center = new Center(), invoke = new Map();
center.telemetryReporter = { sendTelemetryEvent() {} };
center.model = {
  getRepository: arg => [left, right].find(repo => arg === repo || arg === repo.root),
  pickRepository: async () => selectedRepo,
};
for (const [id, { key, options }] of bindings) {
  invoke.set(id, center.createCommand(id, key, center[key], options));
  assert.equal(contributes.commands.find(c => c.command === id).enablement, '!operationInProgress');
}
const single = 'git.stashDrop', all = 'git.stashDropAll', editor = 'git.stashDropEditor';
const row = 'git.repositories.stashDrop';
const uri = (repo, ref) => ({ scheme: 'git-stash', query: JSON.stringify({ path: repo.root, ref }) });
const list = repo => [repo.root, 'stash', 'list', '--format=%H%n%P%n%gd%n%gs%n%at%n%ct', '-z'];
const drop = (repo, n) => [repo.root, 'stash', 'drop', 'stash@{' + n + '}'];
const clear = repo => [repo.root, 'stash', 'clear'];
const refreshed = repo => [['refresh', repo.root], ['stashes']];
const picker = ['#0: same', '#1: same'];
const question = 'Are you sure you want to drop the stash: same?';
const clearQuestion = count => 'Are you sure you want to drop ALL stashes? There ' +
  (count === 1 ? 'is 1 stash' : 'are ' + count + ' stashes') +
  ' that will be subject to pruning, and MAY BE IMPOSSIBLE TO RECOVER.';
const close = 'workbench.action.closeActiveEditor';
function check(...expected) { assert.deepEqual(events.splice(0), expected); }
(async () => {
  const menus = contributes.menus;
  for (const command of [single, all]) {
    assert(menus['git.stash'].some(e => e.command === command));
    assert.match(menus.commandPalette.find(e => e.command === command).when, /gitOpenRepositoryCount/);
  }
  assert.match(menus['editor/title'].find(e => e.command === editor).when, /resourceScheme == git-stash/);
  assert.match(menus['scm/artifact/context'].find(e => e.command === row).when, /scmArtifactGroupId == stashes/);
  const page = uri(right, 'stash@{0}'), artifact = { id: 'stash@{1}', name: 'same' };

  await invoke.get(single)(left); // dismiss picker
  check(list(left), picker);
  pick = 1;
  await invoke.get(single)(left);
  await invoke.get(editor)(page);
  await invoke.get(row)(left, artifact);
  await invoke.get(all)(left);
  check(list(left), picker, question, list(right), question, question, list(left), clearQuestion(2));
  assert.deepEqual([left.entries, right.entries], [[a, b], [c]]);

  confirm = true;
  selectedRepo = left;
  await invoke.get(editor)(page);
  check(list(right), question, drop(right, 0), ...refreshed(right), close);
  assert.deepEqual([left.entries, right.entries], [[a, b], []]);
  await invoke.get(editor)(page); // missing entry cannot close the page
  await invoke.get(editor)(uri(left, 'invalid'));
  await invoke.get(row)(left, { id: 'invalid' });
  await invoke.get(all)(right);
  await invoke.get(single)(right);
  check(list(right), list(right), 'There are no stashes in the repository.',
    list(right), ['$(info) This repository has no stashes.']);

  right.entries = [c];
  await invoke.get(single)(); // repository picker chose left
  check(list(left), picker, question, drop(left, 1), ...refreshed(left));
  assert.deepEqual([left.entries, right.entries], [[a], [c]]);
  await invoke.get(all)(right);
  check(list(right), clearQuestion(1), clear(right), ...refreshed(right));
  assert.deepEqual([left.entries, right.entries], [[a], []]);

  // Upstream reuses the selected position after confirmation. An insertion
  // changes which object is dropped. A clear also affects newly inserted rows.
  left.entries = [a, b];
  duringConfirmation = () => left.entries.unshift(d);
  await invoke.get(row)(left, artifact);
  check(question, drop(left, 1), ...refreshed(left));
  assert.deepEqual(left.entries, [d, b]);
  right.entries = [c, a];
  duringConfirmation = () => right.entries.unshift(b);
  await invoke.get(all)(right);
  check(list(right), clearQuestion(2), clear(right), ...refreshed(right));
  assert.deepEqual([left.entries, right.entries], [[d, b], []]);
  duringConfirmation = undefined;

  const stderr = 'Another git process seems to be running in this repository';
  failure = { stderr, gitErrorCode: getGitErrorCode(stderr) };
  assert.equal(failure.gitErrorCode, 'RepositoryIsLocked');
  await invoke.get(editor)(uri(left, 'stash@{1}'));
  const attempts = [];
  for (let retry = 1; retry <= 10; retry++) {
    attempts.push(drop(left, 1), ['delay', retry * retry * 50]);
  }
  check(list(left), question, ...attempts, drop(left, 1), ...refreshed(left), 'Git: ' + stderr);
  failure = { stderr: 'No stash found.' };
  await invoke.get(row)(left, artifact);
  check(question, drop(left, 1), ...refreshed(left), 'Git: No stash found.');
  assert.equal(failure.gitErrorCode, 'NoStashFound');
  failure = { stderr: 'cannot lock ref refs/stash' };
  await invoke.get(all)(left);
  check(list(left), clearQuestion(2), clear(left), ...refreshed(left), 'Git: cannot lock ref refs/stash');
  assert.deepEqual([left.entries, right.entries], [[d, b], []]);
  console.log('PASS four drop commands, two repositories, single/count prompts, cancel, positional drift, lock failures, refresh and editor close');
})().catch(error => { console.error(error); process.exitCode = 1; });
