// Execute the pinned Git extension and SCM template listener. Status, Git
// processes, files and host UI are in-memory services, including linked gitdirs.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(),
  '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const root = path.join(checkout, 'extensions/git');
const json = file => JSON.parse(fs.readFileSync(path.join(root, file), 'utf8'));
const { commands, menus, configuration } = json('package.json').contributes;
const strings = json('package.nls.json');
const settings = Object.fromEntries(Object.entries(configuration.properties).map(([key, value]) => [key, value.default]));
const commit = 'git.commit';
const aborts = [
  ['git.mergeAbort', 'gitMergeInProgress', 'Abort Merge', 'merge'],
  ['git.rebaseAbort', 'gitRebaseInProgress', 'Abort Rebase', 'rebase'],
  ['git.cherryPickAbort', 'gitCherryPickInProgress', 'Abort Cherry Pick', 'cherry-pick'],
];
assert.equal(settings['git.useEditorAsCommitInput'], true);
assert.equal(commands.find(c => c.command === commit).enablement, '!operationInProgress');
assert.equal(menus['scm/title'].find(c => c.command === commit).when, 'scmProvider == git');
for (const [id, key, title] of aborts) {
  const entry = commands.find(c => c.command === id);
  assert.equal(strings[entry.title.slice(1, -1)], title);
  assert.equal(entry.enablement, id === 'git.cherryPickAbort' ? '!operationInProgress' : key);
  assert.equal(menus.commandPalette.find(c => c.command === id).when,
    'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0 && ' + key);
  assert.equal(menus[commit].some(c => c.command === id), id === 'git.rebaseAbort');
}

function source(file) {
  return ts.createSourceFile(file, fs.readFileSync(path.join(root, 'src', file + '.ts'), 'utf8'), ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isTypeAliasDeclaration(n) && !ts.isInterfaceDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
const extract = (unit, name) => declaration(unit, name).getText().replace(/^export /, '');
function members(unit, type, names) {
  const list = declaration(unit, type).members;
  return names.map(name => {
    const matches = list.filter(m => m.name?.text === name);
    assert(matches.length, type + '.' + name);
    return matches.map(m => m.getText()).join('\n');
  }).join('\n');
}
function statement(unit, prefix) {
  function find(n) {
    if (ts.isStatement(n) && n.getText().startsWith(prefix)) return n;
    return ts.forEachChild(n, find);
  }
  return find(unit);
}
const repo = source('repository'), actions = source('actionButton'), cli = source('git');
const constants = source('api/git.constants'), operations = source('operation'), center = source('commands');
const model = source('model');
const input = source('../../../src/vs/workbench/contrib/scm/browser/scmInput');
const template = statement(input, "let commitTemplate = ''");
const body = template.parent.statements;
const acceptInput = statement(repo, 'this._sourceControl.acceptInputCommand =');
const continueId = /git\.(?:merge|rebase|cherryPick)Continue/;
assert(!commands.some(c => continueId.test(c.command)));
assert(!continueId.test(center.text));
const code = [
  ...['RefType', 'Status', 'GitErrorCodes'].map(k => extract(constants, k)),
  extract(operations, 'OperationKind'), extract(operations, 'Operation'), extract(repo, 'RepositoryState'),
  extract(actions, 'isActionButtonStateEqual'), extract(actions, 'ActionButton'),
  'class StatusBar {', members(source('statusbar'), 'CheckoutStatusBar', ['command', 'getIcon', 'getTooltip']), '}',
  'class Post {', members(source('postCommitCommands'), 'CommitCommandsCenter', ['getPrimaryCommand', 'getSecondaryCommands',
    'getCommitCommands', 'getGlobalStateKey', 'getPostCommitCommandStringFromStorage', 'getPostCommitCommandStringFromSetting',
    'executePostCommitCommand', 'isRememberPostCommitCommandEnabled']), '}',
  'class Center {', members(center, 'CommandCenter', ['commit', 'commitWithAnyInput', 'smartCommit', 'abortMerge',
    'rebaseAbort', 'cherryPickAbort', 'commitMessageDiscard', 'commitMessageAccept', '_closeEditorTab',
    'createCommand', 'showErrorNotification']), '}',
  extract(model, 'RepositoryPick'), 'class Model {',
  members(model, 'Model', ['getOpenRepository', 'getRepository', 'pickRepository']), '}',
  'class Repo { initialize(input, textModel) {', acceptInput.getText(), template.getText(),
  body[body.indexOf(template) + 1].getText(), '}',
  members(repo, 'Repository', ['_rebaseCommit', '_mergeInProgress', '_cherryPickInProgress', 'rebaseCommit', 'mergeInProgress',
    'cherryPickInProgress', 'getRebaseCommit', 'isMergeInProgress', 'isCherryPickInProgress', 'validateInput', 'getInputTemplate',
    'headLabel', 'headShortName', 'updateInputBoxPlaceholder', '_updateModelState', 'run', 'retryRun',
    'commit', 'commitOperationCleanup', 'mergeAbort', 'rebaseAbort', 'cherryPickAbort']), '}',
  extract(cli, 'GitError'), 'class Git {', members(cli, 'Repository', ['getMergeMessage', 'getSquashMessage',
    'getCommitTemplate', 'stripCommitMessageComments', 'commit', 'handleCommitError', 'rebaseContinue',
    'mergeAbort', 'rebaseAbort', 'cherryPickAbort']), '}',
].join('\n');
const compiled = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const disk = new Map(), registered = new Map(), context = new Map(), info = [], prompts = [];
const window = { showInformationMessage: message => { info.push(message); }, showInputBox: opts => { prompts.push(opts); } };
const uri = fsPath => ({ fsPath, toString: () => fsPath });
class TabInputText { constructor(uri) { this.uri = uri; } }
const mocks = {
  path: path.posix, os: { homedir: () => '/home' }, Uri: class { static file = uri; }, TabInputText, window,
  ApiRepository: class {}, Repository: class {}, memoize() {},
  fs: {
    exists: (p, cb) => cb(disk.has(p)),
    readFile(p, encoding, cb) {
      const error = disk.has(p) ? null : new Error('missing ' + p);
      if (cb) return cb(error, disk.get(p));
      if (error) throw error;
      return disk.get(p);
    },
  },
  workspace: { textDocuments: [], onDidChangeConfiguration() {},
    getConfiguration: section => ({ get: (k, fallback) => settings[section + '.' + k] ?? fallback }) },
  l10n: { t(s, ...args) {
    if (typeof s !== 'string') { args = s.args; s = s.message; }
    return s.replace(/\{(\d+)\}/g, (_, i) => args[i] ?? _);
  } },
  commands: { executeCommand(id, key, value) { if (id === 'setContext') context.set(key, value); } },
  command: (id, options) => (_, method) => { registered.set(id, { method, options }); },
  evaluateDiagnosticsCommitHook: () => true, SourceControlInputBoxValidationType: { Warning: 'warning' },
  EventEmitter: class { fire() {} }, autorun: fn => fn, CancellationError: class {}, Range: class {},
};
const { Repo, Center, ActionButton, StatusBar, Git, GitError, Post, RepositoryState, Model } = new Function(...Object.keys(mocks),
  compiled + '\nreturn {Repo, Center, ActionButton, StatusBar, Git, GitError, Post, RepositoryState, Model};')(...Object.values(mocks));
const commandCenter = new Center();
const run = (id, ...args) => commandCenter[registered.get(id).method](...args);
const hash = 'a'.repeat(40), next = 'b'.repeat(40);
const commits = new Map([[hash, 'original 😀\n\nbody'], [next, 'next change']]);

function fixture(root, gitdir = root + '/.git') {
  const calls = [], busy = [], box = { value: '' }, scm = { inputBox: box };
  let templateChanged;
  const f = { calls, busy, box, scm, dir: gitdir + '/', conflicts: true, staged: false };
  const git = Object.assign(new Git(), {
    repositoryRoot: root, dotGit: { path: gitdir },
    getHEADRef: () => ({ name: 'main', type: 0, upstream: { name: 'main' } }),
    getRemotes() {}, getSubmodules() {}, getWorktrees() {},
    async exec(args, options) {
      if (args[0] === 'config') return { stdout: args[2] === 'commit.template' ? 'message.txt\n' : 'configured' };
      calls.push({ args, options });
      if (f.fail) throw new GitError({ stderr: f.fail });
      for (const name of ['REBASE_HEAD', 'rebase-merge', 'rebase-apply', 'CHERRY_PICK_HEAD', 'MERGE_HEAD', 'MERGE_MSG']) {
        disk.delete(f.dir + name);
      }
      f.staged = f.conflicts = false;
    },
  });
  const repository = Object.assign(new Repo(), {
    root, repository: git, inputBox: box, sourceControl: scm, _sourceControl: scm,
    state: RepositoryState.Idle, getCommit(id) { if (!commits.has(id)) throw new Error('bad commit'); return { hash: id, message: commits.get(id) }; },
    repositoryDisposables: { add(fn) { templateChanged = fn; } },
    operations: { isRunning: kind => f.running === kind, getOperations: () => [] },
    _operations: { start(op) { f.running = op.kind; }, end() { f.running = undefined; } },
    _onRunOperation: { fire() { actions.onDidChangeOperations(); busy.push(actions.button); } },
    _onDidRunOperation: { fire() { actions.onDidChangeOperations(); } },
    onDidRunGitStatus() {}, onDidChangeOperations() {}, onDidChangeBranchProtection() {},
    optimisticUpdateEnabled: () => false, isBranchProtected: () => false, closeDiffEditors() {},
    appendAICoAuthorTrailer: msg => msg, initIsUsingVirtualFileSystem() {}, getRefs() {},
    getStatus() {}, _updateResourceGroupsState() {
      this.HEAD = this._HEAD;
      this.mergeGroup = { resourceStates: f.conflicts ? [{}] : [] };
      this.indexGroup = { resourceStates: f.staged ? [{ resourceUri: uri(root + '/staged') }] : [] };
      this.untrackedGroup = this.workingTreeGroup = { resourceStates: [] };
    },
    _onDidChangeStatus: { fire() {
      repository.updateInputBoxPlaceholder();
      actions.onDidRunGitStatus();
      templateChanged();
    } },
    updateModelState() { return this._updateModelState(); },
  });
  const post = repository.commitCommandCenter = Object.assign(new Post(), {
    repository, onDidChange() {}, globalState: { get() {}, update() {} }, _onDidChange: { fire() {} },
    postCommitCommandsProviderRegistry: { getPostCommitCommandsProviders: () => [] },
  });
  const actions = new ActionButton(repository, post, { trace() {} });
  const status = Object.assign(new StatusBar(), { repository, state: {} });
  repository.initialize({ visible: true, repository: { provider: { commitTemplate: { read: () => scm.commitTemplate } } } },
    { getValue: () => box.value, setValue: value => { box.value = value; } });
  return Object.assign(f, { repository, refresh: () => repository.updateModelState(), button: () => actions.button,
    label: () => status.command.title, execute: () => run(commit, repository, actions.button.command.arguments[1]) });
}

function checkContinue(f, operation, enabled) {
  const button = f.button();
  assert.deepEqual(button.command, { command: commit, title: '$(check) Continue', tooltip: 'Continue ' + operation,
    arguments: [f.scm, null] });
  assert.deepEqual(button.secondaryCommands, []);
  assert.equal(button.enabled, enabled);
}
const normalCommit = ['-c', 'user.useConfigOnly=true', 'commit', '--quiet'];
(async () => {
  const merge = fixture('/merge'), cherry = fixture('/pick'), rebase = fixture('/linked', '/main/.git/worktrees/linked');
  for (const id of [commit, ...aborts.map(a => a[0])]) assert.equal(registered.get(id).options.repository, true);
  assert.equal(merge.button(), undefined);
  disk.set(merge.dir + 'MERGE_HEAD', hash);
  disk.set(merge.dir + 'MERGE_MSG', '  Merge branch topic\n\n  # Conflicts:\n#\tfile\n');
  disk.set(merge.dir + 'SQUASH_MSG', 'squash');
  disk.set('/merge/message.txt', 'template\n# note');
  await merge.refresh();
  assert.equal(context.get('gitMergeInProgress'), true);
  assert.equal(merge.box.value, 'Merge branch topic');
  assert.equal(merge.box.placeholder, 'Message ({0} to commit on "main")');
  assert.equal(merge.label(), '$(git-branch-conflicts) main!');
  assert.deepEqual(merge.scm.acceptInputCommand, { command: commit, title: 'Commit', arguments: [merge.scm] });
  checkContinue(merge, 'Merge', false);

  // The pinned enabled expression ORs in other committable changes even
  // with an unresolved file. Git can still reject the actual commit.
  merge.box.value = 'draft 😀';
  merge.staged = true;
  await merge.refresh();
  checkContinue(merge, 'Merge', true);
  merge.fail = 'Committing is not possible because you have unmerged files.';
  await assert.rejects(merge.execute(), { gitErrorCode: 'UnmergedChanges' });
  assert.equal(merge.box.value, 'draft 😀');
  assert.equal(merge.repository.mergeInProgress, true);
  merge.fail = undefined;
  merge.staged = merge.conflicts = false;
  await merge.refresh();
  checkContinue(merge, 'Merge', true);
  await merge.execute();
  assert.deepEqual(merge.calls.at(-1), { args: [...normalCommit, '--allow-empty-message', '--file', '-'], options: { input: 'draft 😀' } });
  assert.equal(merge.busy[0].enabled, false);
  assert.equal(merge.busy[0].command.tooltip, 'Continuing Merge...');
  assert.equal(merge.box.value, 'squash');
  disk.delete(merge.dir + 'SQUASH_MSG');
  await merge.refresh();
  assert.equal(merge.box.value, 'template');
  assert.equal(context.get('gitMergeInProgress'), false);
  assert.equal(merge.button().command.title, '$(check) Commit');

  disk.set(rebase.dir + 'REBASE_HEAD', hash + '\n');
  disk.set(rebase.dir + 'MERGE_MSG', 'not used in the linked gitdir');
  await rebase.refresh();
  assert.equal(rebase.repository.rebaseCommit, undefined);
  assert.equal(rebase.box.value, '');
  disk.set(rebase.dir + 'rebase-merge', true);
  await rebase.refresh();
  assert.equal(context.get('gitRebaseInProgress'), true);
  assert.equal(rebase.label(), '$(git-branch-conflicts) main! (Rebasing)');
  assert.equal(rebase.box.value, commits.get(hash));
  assert.equal(rebase.repository.validateInput(rebase.box.value, 0), undefined);
  checkContinue(rebase, 'Rebase', false);
  rebase.box.value = 'typed over';
  await rebase.refresh();
  assert.equal(rebase.box.value, 'typed over');
  assert.match(rebase.repository.validateInput(rebase.box.value, 0).message, /not possible to change the commit message/);
  disk.set(rebase.dir + 'REBASE_HEAD', next);
  rebase.conflicts = false;
  await rebase.refresh();
  assert.equal(rebase.box.value, commits.get(next));
  checkContinue(rebase, 'Rebase', true);
  rebase.fail = 'could not apply next change';
  await assert.rejects(rebase.execute(), { stderr: rebase.fail });
  assert.equal(rebase.box.value, commits.get(next));
  checkContinue(rebase, 'Rebase', true);
  rebase.fail = undefined;
  rebase.box.value = 'ignored by rebase';
  await rebase.execute();
  assert.deepEqual(rebase.calls.at(-1), { args: ['rebase', '--continue'], options: { env: { GIT_EDITOR: 'true' } } });
  assert.equal(rebase.busy[0].command.tooltip, 'Continuing Rebase...');
  assert.equal(rebase.box.value, '');
  assert.equal(context.get('gitRebaseInProgress'), false);

  disk.set(cherry.dir + 'CHERRY_PICK_HEAD', hash);
  disk.set(cherry.dir + 'MERGE_MSG', 'pick title\n# Conflicts:\n# path\n');
  await cherry.refresh();
  assert.equal(cherry.box.value, 'pick title');
  assert.equal(cherry.button().command.title, '$(check) Commit');
  assert.equal(cherry.button().enabled, false);
  assert.equal(cherry.label(), '$(git-branch) main');
  cherry.conflicts = false;
  cherry.staged = true;
  await cherry.refresh();
  assert.equal(cherry.button().enabled, true);
  assert.equal(cherry.button().command.tooltip, 'Commit Changes on "main"');
  cherry.box.value = '';
  settings['git.useEditorAsCommitInput'] = false;
  await cherry.execute();
  assert.equal(prompts[0].prompt, 'Please provide a commit message');
  assert.equal(cherry.calls.length, 0);
  settings['git.useEditorAsCommitInput'] = true;
  cherry.fail = 'Aborting commit due to empty commit message.';
  await assert.rejects(cherry.execute(), { gitErrorCode: 'EmptyCommitMessage' });
  assert.deepEqual(cherry.calls[0], { args: normalCommit, options: {} });
  assert.equal(cherry.repository.cherryPickInProgress, true);
  cherry.fail = undefined;
  cherry.box.value = 'new title';
  await cherry.execute();
  assert.deepEqual(cherry.calls.at(-1), { args: [...normalCommit, '--allow-empty-message', '--file', '-'], options: { input: 'new title' } });
  assert.equal(context.get('gitCherryPickInProgress'), false);

  // Reopening and external changes require a new status read. The action
  // itself carries a source control object, not a persistent operation ID.
  disk.set(rebase.dir + 'rebase-apply', true);
  disk.set(rebase.dir + 'REBASE_HEAD', 'invalid');
  await rebase.refresh();
  assert.equal(rebase.repository.rebaseCommit, undefined);
  disk.set(rebase.dir + 'REBASE_HEAD', hash);
  const reopened = fixture('/linked', '/main/.git/worktrees/linked');
  await reopened.refresh();
  checkContinue(reopened, 'Rebase', false);
  const held = reopened.button().command;
  assert.equal(reopened.box.value, commits.get(hash));
  disk.delete(rebase.dir + 'REBASE_HEAD');
  await reopened.refresh();
  assert.equal(reopened.box.value, '');
  assert.equal(reopened.button().command.title, '$(check) Commit');
  await run('git.rebaseAbort', reopened.repository);
  assert.equal(info.at(-1), 'No rebase in progress.');
  assert.equal(reopened.calls.length, 0);

  // The pinned dispatcher falls back to pickRepository on a stale SCM
  // object. With one other repo left, this can target an ordinary commit.
  const live = new Model();
  live.openRepositories = [reopened, cherry];
  assert.equal(live.getRepository(held.arguments[0]), reopened.repository);
  const dispatcher = Object.assign(new Center(), { model: live, telemetryReporter: { sendTelemetryEvent() {} } });
  const { method, options } = registered.get(held.command);
  const dispatch = dispatcher.createCommand(held.command, method, dispatcher[method], options);
  live.openRepositories = [cherry];
  cherry.staged = true;
  await cherry.refresh();
  cherry.box.value = 'unrelated draft';
  assert.equal(live.getRepository(held.arguments[0]), undefined);
  await dispatch(...held.arguments);
  assert.deepEqual(cherry.calls.at(-1), { args: [...normalCommit, '--allow-empty-message', '--file', '-'],
    options: { input: 'unrelated draft' } });
  assert.equal(reopened.calls.length, 0);

  for (const [i, [id, key, , op]] of aborts.entries()) {
    const f = [merge, rebase, cherry][i];
    disk.set(f.dir + ['MERGE_HEAD', 'REBASE_HEAD', 'CHERRY_PICK_HEAD'][i], hash);
    await f.refresh();
    assert.equal(context.get(key), true);
    await run(id, f.repository);
    assert.deepEqual(f.calls.at(-1).args, [op, '--abort']);
    assert.equal(context.get(key), false);
  }

  const messageUri = uri('/merge/.git/COMMIT_EDITMSG');
  const tab = { input: new TabInputText(messageUri) }, events = [];
  window.tabGroups = { all: [{ tabs: [tab] }], close: tabs => { assert.deepEqual(tabs, [tab]); events.push('close'); } };
  window.visibleTextEditors = [{ document: { uri: messageUri, languageId: 'git-commit', lineCount: 1,
    lineAt: () => ({ range: { start: 0, end: 6 } }), save: () => { events.push('save'); return true; } },
    edit(fn) { fn({ delete: () => events.push('clear') }); return true; } }];
  await run('git.commitMessageDiscard', messageUri);
  await run('git.commitMessageAccept', messageUri);
  assert.deepEqual(events, ['clear', 'save', 'close', 'close']);
  console.log('PASS git-10 operation: status, linked rebase, SCM drafts, commit/continue, cancellation, errors, external end, reopen and aborts');
})().catch(error => { console.error(error); process.exitCode = 1; });
