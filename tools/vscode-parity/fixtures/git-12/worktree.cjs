// Run the pinned worktree commands, validation, Git argv and post-write refresh.
// Git, filesystem-related setup and editor services are simulated in memory.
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
const repository = parse('repository.ts'), util = parse('util.ts');
const repoMembers = declaration(repository, 'Repository').members;
const source = [
  'const Operation = { ' + operations.properties.find(p => p.name.text === 'Worktree').getText() + ' };',
  ...['normalizePath', 'pathEquals', 'filterEvent'].map(key => declaration(util, key).getText().replace(/^export /, '')),
  declaration(parse('artifactProvider.ts'), 'GitArtifactProvider').getText().replace(/^export /, ''),
  declaration(git, 'getGitErrorCode').getText(),
  ...['CheckoutCommandItem', 'CreateBranchItem', 'RefItemSeparator', 'RefItem', 'RefProcessor',
    'RefItemsProcessor', 'sanitizeBranchName'].map(key => declaration(commands, key).getText()),
  'class Center {', methods(commands, 'CommandCenter', ['createWorktree', 'artifactGroupCreateWorktree',
    '_createWorktree', 'getWorktreeCommitishAndBranch', 'pickRef', 'promptForBranchName', 'getWorktreePath',
    'handleWorktreeBranchAlreadyUsed', 'handleWorktreeAlreadyExists', 'handleWorktreeConflict']),
  '} class Repository {',
  ...['WORKTREE_ROOT_STORAGE_KEY', 'HEAD', 'worktrees'].map(key => repoMembers.find(n => n.name?.text === key).getText()),
  methods(repository, 'Repository', ['run', 'retryRun', 'createWorktree', '_setupWorktree', '_updateModelState']),
  '} class Backend {', methods(git, 'Repository', ['addWorktree']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const root = '/src/repo', defaults = root + '.worktrees/', occupied = '/src/occupied';
const current = 'refs/heads/main', local = 'refs/heads/dev/topic/part', busy = 'refs/heads/used';
const remote = 'refs/remotes/origin/next', tag = 'refs/tags/release';
const config = { branchPrefix: 'dev/', branchWhitespaceChar: '-', branchValidationRegex: '',
  showReferenceDetails: true };
const bindings = new Map(), events = [], inputs = [];
let choice, branch, destination, folder, answer, stored, stderr, trees;
function quickPick() {
  return {
    show() {}, dispose() {},
    onDidHide(fn) { this.cancel = fn; },
    onDidAccept(fn) {
      assert.equal(this.placeholder, 'Select a branch or tag to create the new worktree from');
      assert.equal(this.sortByLabel, false);
      assert.match(this.items[0].label, /Create new branch/);
      assert.deepEqual(this.items.map(item => item.refId).filter(Boolean), [current, local, busy, remote, tag]);
      if (!choice) return this.cancel();
      this.activeItems = [choice === 'new' ? this.items[0] : this.items.find(item => item.refId === choice)];
      fn();
    },
  };
}
function inputBox() {
  return {
    show() {
      this.initial = this.value;
      this.selection = this.valueSelection;
      inputs.push(this);
    },
    dispose() {},
    onDidHide(fn) { this.cancel = fn; },
    onDidAccept(fn) { this.accept = fn; },
    onDidChangeValue(fn) { this.change = fn; },
    onDidTriggerButton(fn) {
      const isPath = this.placeholder === 'Worktree path';
      const submit = value => {
        if (value === null) return this.cancel();
        this.value = value ?? this.initial;
        this.change(this.value);
        if (typeof this.validationMessage === 'string') this.cancel();
        else this.accept();
      };
      if (isPath && folder !== undefined) fn().then(() => submit(this.value));
      else submit(isPath ? destination : branch);
    },
  };
}
const mocks = {
  command: (id, options) => (_, key) => { bindings.set(id, { key, options }); },
  l10n: { t: (s, ...values) => s.replace(/\{(\d+)\}/g, (_, i) => values[i]) },
  Uri: { file: fsPath => ({ fsPath }) }, path: path.posix, normalize: path.posix.normalize,
  isWindows: false, isMacintosh: false, dispose() {}, ThemeIcon: class {}, Icons: {},
  GitError: class extends Error {}, GitErrorCodes: new Proxy({}, { get: (_, key) => key }),
  OperationKind: { Worktree: 'worktree' }, RepositoryState: { Idle: 'idle' }, CancellationError: class {},
  RefType: { Head: 0, RemoteHead: 1, Tag: 2 }, QuickPickItemKind: { Separator: 1 },
  InputBoxValidationSeverity: { Info: 1, Warning: 2 }, QuickInputButtonLocation: {},
  EventEmitter: class { fire(groups) { events.push(groups); } },
  workspace: { getConfiguration: () => ({ get: (key, fallback) => config[key] ?? fallback }) },
  window: {
    createQuickPick: quickPick, createInputBox: inputBox,
    showOpenDialog(options) {
      events.push(['folder', options.defaultUri.fsPath, options.canSelectFiles, options.canSelectFolders]);
      return folder ? [{ fsPath: folder }] : undefined;
    },
    showWarningMessage(text, options, ...buttons) {
      assert.deepEqual(options, { modal: true });
      events.push([text, ...buttons]);
      return buttons[answer];
    },
  },
};
const { Center, Repository, Backend, GitArtifactProvider, getGitErrorCode } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Repository,Backend,GitArtifactProvider,getGitErrorCode};')(...Object.values(mocks));
const center = new Center(), repo = new Repository(), backend = new Backend();
center.globalState = repo.globalState = {
  get(key) { assert.equal(key, 'worktreeRoot:' + root); return stored; },
  update(key, value) { stored = value; },
};
center.model = {
  openRepository: (...args) => events.push(['lookup', ...args]),
  getRepository: path => path === occupied ? { root: path } : undefined,
};
center.openWorktreeInNewWindow = target => events.push(['open', target.root]);
const refs = [
  { type: 0, name: 'main' }, { type: 0, name: 'dev/topic/part' }, { type: 0, name: 'used' },
  { type: 1, name: 'origin/HEAD' }, { type: 1, name: 'origin/next' }, { type: 2, name: 'release' },
];
Object.assign(repo, {
  repository: backend, root, state: 'idle', _operations: { start() {}, end() {} }, _onRunOperation: { fire() {} },
  historyProvider: { onDidChangeHistoryItemRefs() {} }, onDidRunOperation(fn) { repo._onDidRunOperation = { fire: fn }; },
  optimisticUpdateEnabled: () => false, updateModelState: () => repo._updateModelState(),
  _sourceControl: {}, _updateResourceGroupsState() {}, _onDidChangeStatus: { fire: () => events.push('status') },
  getStatus: () => ({}), getRebaseCommit() {}, isMergeInProgress() {}, isCherryPickInProgress() {},
  getInputTemplate() {}, initIsUsingVirtualFileSystem() {}, generateRandomBranchName() {},
  getRefs(query) {
    if (query.pattern) return refs.filter(ref => ref.type === 0);
    if ('includeCommitDetails' in query) assert.equal(query.includeCommitDetails, true);
    return refs;
  },
  _symlinkWorktreeFolders: () => [], _copyWorktreeIncludeFiles() {}, _runWorktreeCreatedTasks() {},
});
new GitArtifactProvider(repo, {});
Object.assign(backend, {
  getHEADRef: () => ({ name: 'main' }), getRemotes: () => [], getSubmodules: () => [],
  getWorktrees: () => trees.slice(),
  exec(args) {
    events.push(args);
    if (stderr) throw Object.assign(new mocks.GitError(stderr), { stderr, gitErrorCode: getGitErrorCode(stderr) });
    trees.push({ path: args.at(-2) });
  },
});
const command = 'git.createWorktree', group = 'git.repositories.createWorktree';
function run(pick, options = {}) {
  choice = pick;
  ({ branch, destination, folder, answer, stored, stderr } = options);
  inputs.length = 0;
  trees = [{ path: occupied, ref: busy }, ...(options.registered || []).map(path => ({ path }))];
  repo._worktrees = trees.slice();
  repo._HEAD = backend.getHEADRef();
  repo.kind = options.kind || 'repository';
  return center[bindings.get(options.id || command).key](repo);
}
function check(...expected) {
  assert.deepEqual(events.splice(0), expected);
  assert.deepEqual(repo.worktrees, trees);
  assert.equal(repo.HEAD.name, 'main');
}
const add = (...args) => ['worktree', 'add', ...args];
const refresh = ['status', ['worktrees']];
const currentWarning = ['Branch "main" is already checked out in the current repository.', 'Create New Branch'];
const conflict = [['lookup', occupied, true, true], ['Branch "used" is already checked out in the worktree at "/src/occupied".',
  'Open Worktree in Current Window', 'Open Worktree in New Window']];
(async () => {
  const menus = contributes.menus;
  for (const id of [command, group]) {
    assert.equal(contributes.commands.find(c => c.command === id).enablement, '!operationInProgress');
  }
  assert.deepEqual(bindings.get(command).options.repositoryFilter, ['repository', 'submodule']);
  assert.match(menus.commandPalette.find(c => c.command === command).when, /gitOpenRepositoryCount/);
  assert.equal(menus['git.worktrees'].find(c => c.command === command).when, 'scmProviderContext == repository');
  assert.match(menus['scm/artifactGroup/context'].find(c => c.command === group).when, /scmArtifactGroup == worktrees/);
  assert.equal(contributes.configuration.properties['git.detectWorktrees'].default, false);

  await run(undefined); check();
  await run('new', { branch: null }); check();
  await run('new', { branch: 'main' }); check();
  assert.match(inputs[0].validationMessage, /already exists/);
  await run(local, { destination: null }); check();
  await run(local, { folder: null }); check(['folder', '/src', false, true]);
  await run(current); check(currentWarning);
  await run(busy, { answer: 1 }); check(...conflict, ['open', occupied]);
  assert.equal(inputs.length, 0);

  await run('new', { branch: 'dev/new name/part' });
  check(add('-b', 'dev/new-name/part', defaults + 'new-name-part', 'HEAD'), ...refresh);
  assert.equal(inputs[0].initial, 'dev/');
  await run(current, { answer: 0, branch: 'dev/from-current', destination: '/测试 目录/新 工作树' });
  check(currentWarning, add('-b', 'dev/from-current', '/测试 目录/新 工作树', 'HEAD'), ...refresh);
  assert.equal(stored, undefined);
  await run(local, { id: group });
  check(add(defaults + 'topic-part', 'dev/topic/part'), ...refresh);
  assert.equal(inputs[0].initial.slice(...inputs[0].selection), 'topic-part');
  await run(remote, { kind: 'worktree' }); check(add('/src/origin-next', 'origin/next'), ...refresh);
  await run(tag, { stored: '/last', folder: '/中文 space' });
  check(['folder', '/last', false, true], add('/中文 space/release', 'release'), ...refresh);
  assert.equal(inputs[0].initial, '/last/release');
  assert.equal(stored, '/中文 space');

  // Registered collisions warn and get a suffix. Unregistered nonempty paths go to Git.
  await run(local, { destination: '/used', registered: ['/used', '/used-1'] });
  check(add('/used-2', 'dev/topic/part'), ...refresh);
  assert.equal(inputs[0].validationMessage.severity, 2);
  await run(local, { destination: '/nonempty', stderr: "fatal: '/nonempty' already exists" });
  check(add('/nonempty', 'dev/topic/part'), ...refresh, ['lookup', '/nonempty', true, true]);
  assert.equal(trees.length, 1);
  await run(local, { stderr: "fatal: 'used' is already used by worktree at '/src/occupied'" });
  check(add(defaults + 'topic-part', 'dev/topic/part'), ...refresh, ...conflict);
  await assert.rejects(run(tag, { stderr: 'fatal: invalid reference: release' }), /invalid reference/);
  check(add(defaults + 'release', 'release'), ...refresh);
  assert.equal(trees.length, 1);
  console.log('PASS worktree commands, branch and ref picker, path defaults and collisions, cancellation, occupation, Git failures and refresh');
})().catch(error => { console.error(error); process.exitCode = 1; });
