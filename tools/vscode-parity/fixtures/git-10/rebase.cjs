// Exercise the pinned rebase commands and both conflict stops. Only Git output,
// linked gitdir state, the diagnostics hook and the host UI are simulated.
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
const rebase = 'git.rebase', artifact = 'git.repositories.rebase', abort = 'git.rebaseAbort', commit = 'git.commit';
const visible = 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0';
for (const [id, title, when, enablement] of [
  [rebase, 'Rebase Branch...', visible, '!operationInProgress'],
  [artifact, 'Rebase', 'false', '!operationInProgress'],
  [abort, 'Abort Rebase', visible + ' && gitRebaseInProgress', 'gitRebaseInProgress'],
]) {
  const entry = commands.find(c => c.command === id);
  assert.equal(strings[entry.title.slice(1, -1)], title);
  assert.equal(entry.enablement, enablement);
  assert.equal(menus.commandPalette.find(c => c.command === id).when, when);
}
for (const menu of ['scm/title', 'scm/repository']) {
  for (const submenu of ['git.branch', commit]) {
    assert.equal(menus[menu].find(c => c.submenu === submenu).when, 'scmProvider == git');
  }
}
assert.equal(menus['git.branch'].find(c => c.command === rebase).group, '1_merge@2');
assert.equal(menus[commit].find(c => c.command === abort).group, '1_commit@5');
assert.equal(menus['scm/artifact/context'].find(c => c.command === artifact).when, 'scmProvider == git && scmArtifactGroupId == branches');
assert(!commands.some(c => c.command === 'git.rebaseContinue'));

function source(file) {
  return ts.createSourceFile(file, fs.readFileSync(path.join(root, 'src', file + '.ts'), 'utf8'), ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isTypeAliasDeclaration(n) && !ts.isInterfaceDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
const extract = (unit, name) => declaration(unit, name).getText().replace(/^export /, '');
function methods(unit, type, keys) {
  return keys.flatMap(key => {
    const list = declaration(unit, type).members.filter(n => n.name?.text === key && n.body);
    assert(list.length, type + '.' + key);
    return list.map(n => n.getText());
  }).join('\n');
}
const center = source('commands'), operations = source('operation'), provider = source('artifactProvider');
const repo = source('repository'), cli = source('git'), constants = source('api/git.constants');
const code = [
  extract(constants, 'RefType'), extract(constants, 'GitErrorCodes'),
  extract(operations, 'OperationKind'), extract(operations, 'Operation'), extract(operations, 'OperationManager'),
  ...['RefItemSeparator', 'RefItem', 'BranchItem', 'RebaseItem', 'RebaseUpstreamItem', 'RefProcessor', 'RefItemsProcessor'].map(k => extract(center, k)),
  'class Center {', methods(center, 'CommandCenter', ['rebase', 'pickRef', 'artifactRebase', 'rebaseAbort',
    'commit', 'commitWithAnyInput', 'smartCommit',
    'createCommand', 'showErrorNotification']), '}',
  extract(provider, 'sortRefByName'), 'class Artifacts {', methods(provider, 'GitArtifactProvider', ['provideArtifacts']), '}',
  extract(repo, 'RepositoryState'), 'class Repo {',
  methods(repo, 'Repository', ['rebase', 'rebaseAbort', 'getRefs', 'run', 'retryRun', 'rebaseCommit', 'getRebaseCommit',
    'commit', 'commitOperationCleanup']), '}',
  ...['GitError', 'getGitErrorCode', 'REFS_FORMAT', 'REFS_WITH_DETAILS_FORMAT', 'parseRefs'].map(k => extract(cli, k)),
  'class GitRepository {', methods(cli, 'Repository', ['rebase', 'rebaseAbort', 'getRefs',
    'rebaseContinue', 'handleCommitError']), '}',
].join('\n');
const compiled = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const registry = new Map(), picks = [], notifications = [], executed = [];
let choice, showChanges = false;
const window = {
  createQuickPick() {
    const pick = {
      show() { assert.equal(this.busy, true); },
      onDidHide(fn) { this.hide = fn; },
      onDidAccept(fn) {
        assert.equal(this.busy, false);
        this.activeItems = this.items.filter(i => i instanceof types.RebaseItem && i.refId === choice);
        if (choice === undefined) this.hide();
        else { assert.equal(this.activeItems.length, 1); fn(); }
      },
      dispose() { this.disposed = true; },
    };
    picks.push(pick);
    return pick;
  },
  showWarningMessage(...args) { notifications.push(['warning', ...args]); return showChanges ? 'Show Changes' : undefined; },
  showErrorMessage(...args) { notifications.push(['error', ...args]); },
  showInformationMessage(...args) { notifications.push(['information', ...args]); },
};
const mocks = {
  window, Uri: { file: fsPath => ({ fsPath }) }, QuickPickItemKind: { Separator: -1 }, dispose() {},
  Icons: { head: 'head', branch: 'branch' }, coalesce: items => items.filter(Boolean), fromNow: () => 'now',
  path: path.posix, evaluateDiagnosticsCommitHook: () => true,
  fs: {
    exists: (p, cb) => cb(Boolean(step) && p === '/linked/git/rebase-merge'),
    readFile: (p, _, cb) => cb(step && p === '/linked/git/REBASE_HEAD' ? null : new Error('missing'), step + '\n'),
  },
  workspace: { textDocuments: [], getConfiguration: section => ({ get: (key, fallback) => settings[section + '.' + key] ?? fallback }) },
  l10n: { t: (message, ...args) => message.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
  commands: { executeCommand: (...args) => executed.push(args) },
  command: (id, options) => (_, key) => { registry.set(id, { key, options }); },
};
const types = new Function(...Object.keys(mocks), compiled +
  '\nreturn { Center, Artifacts, Repo, GitRepository, GitError, getGitErrorCode, RepositoryState, RebaseItem, OperationManager };')(...Object.values(mocks));

const hash = 'a'.repeat(40), next = 'b'.repeat(40);
const refs = [
  'refs/heads/main', 'refs/tags/main', 'refs/remotes/origin/HEAD', 'refs/remotes/up/main',
  'refs/tags/v1', 'refs/heads/topic', 'refs/remotes/up/feature', 'refs/heads/dir/中文',
  'refs/remotes/up/HEAD', 'refs/tags/topic', 'refs/stash',
];
function rows(args) {
  const format = args[args.indexOf('--format') + 1];
  const withDetails = format.includes('%(authorname)');
  const pattern = args.find(a => a.startsWith('refs/'));
  return refs.filter(r => !pattern || r.startsWith(pattern + '/')).map(r => {
    const fields = [r, hash, ''];
    if (withDetails) fields.push(next, '', '作者', '', '1700000000', '', 'title 😀', '', '[ahead 2, behind 1]');
    return fields.join('\0');
  }).join('\n');
}

let result = {}, step;
const calls = [], progress = [], refresh = [], errors = [];
const git = Object.assign(new types.GitRepository(), {
  _git: { compareGitVersionTo: () => 1 }, dotGit: { path: '/linked/git' },
  async exec(args, options) {
    calls.push(args);
    if (args[0] === 'for-each-ref') return { stdout: rows(args) };
    if (args[0] === 'config') return { stdout: 'configured' };
    assert.equal(args[0], 'rebase');
    assert.deepEqual(options, args[1] === '--continue' ? { env: { GIT_EDITOR: 'true' } } : undefined);
    if ('step' in result) step = result.step;
    if (result.failed) throw new types.GitError({ ...result, gitErrorCode: types.getGitErrorCode(result.stderr || '') });
    return { stdout: result.stdout };
  },
});
function reopen() {
  const manager = new types.OperationManager({ trace() {} });
  return Object.assign(new types.Repo(), {
    root: '/repo', sourceControl: {}, repository: git, state: types.RepositoryState.Idle,
    HEAD: { name: 'main', type: 0, upstream: { remote: 'up', name: 'main' } },
    inputBox: { value: '' }, indexGroup: { resourceStates: [] }, workingTreeGroup: { resourceStates: [] },
    getCommit: id => ({ hash: id, message: id === hash ? 'first 😀' : 'second' }),
    getInputTemplate: () => '', closeDiffEditors() {}, isBranchProtected: () => false,
    _operations: manager,
    _onRunOperation: { fire(kind) {
      if (kind.startsWith('Rebase')) {
        assert(!manager.isIdle() && manager.shouldShowProgress() && !manager.shouldDisableCommands());
        progress.push(kind);
      }
    } },
    _onDidRunOperation: { fire({ error }) {
      assert(manager.isIdle() && !manager.shouldShowProgress());
      if (error) errors.push(error.gitErrorCode);
    } },
    optimisticUpdateEnabled: () => false,
    async updateModelState() {
      this.rebaseCommit = await this.getRebaseCommit();
      refresh.push(this.rebaseCommit?.hash);
    },
  });
}
let repository = reopen();
const artifacts = Object.assign(new types.Artifacts(), { repository, logger: { error(...args) { assert.fail(String(args)); } } });
const dispatcher = Object.assign(new types.Center(), {
  model: { getRepository: arg => arg === repository.sourceControl ? repository : undefined },
  telemetryReporter: { sendTelemetryEvent() {} },
});
const handlers = new Map();
for (const id of [rebase, artifact, abort, commit]) {
  const { key, options } = registry.get(id);
  assert.equal(options.repository, true);
  handlers.set(id, dispatcher.createCommand(id, key, dispatcher[key], options));
}
const run = (id, ...args) => handlers.get(id)(repository.sourceControl, ...args);

(async () => {
  await run(rebase);
  const picker = picks.at(-1);
  assert.equal(picker.placeholder, 'Select a branch to rebase onto');
  assert.equal(picker.sortByLabel, false);
  assert.equal(picker.disposed, true);
  assert.deepEqual(picker.items.map(item => item.label), [
    '$(cloud) up/main', 'branches', '$(git-branch) topic', '$(git-branch) dir/中文',
    'remote branches', '$(cloud) up/feature', '$(cloud) up/HEAD',
  ]);
  assert.equal(picker.items[0].description, '(upstream)');
  assert.equal(picker.items[0].detail, '作者$(circle-small-filled)aaaaaaa$(circle-small-filled)title 😀');
  assert.equal(calls.length, 1);
  assert.deepEqual(calls[0].slice(0, 4), ['for-each-ref', '--sort', '-committerdate', '--format']);
  assert.deepEqual(refresh, []);
  const tracked = repository.HEAD.upstream;
  repository.HEAD.upstream = { remote: 'up', name: 'missing' };
  await run(rebase);
  assert.equal(picks.at(-1).items[0].label, 'branches');
  assert.equal(picks.at(-1).items.find(i => i.refName === 'up/main').description, 'now');
  repository.HEAD.upstream = tracked;

  settings['git.showReferenceDetails'] = false;
  settings['git.branchSortOrder'] = 'alphabetically';
  for (const [ref, target] of [
    ['refs/heads/topic', 'topic'], ['refs/remotes/up/main', 'up/main'], ['refs/remotes/up/feature', 'up/feature'],
  ]) {
    choice = ref;
    await run(rebase);
    assert.deepEqual(calls.at(-2), ['for-each-ref', '--format', '%(refname)%00%(objectname)%00%(*objectname)']);
    assert.deepEqual(calls.at(-1), ['rebase', target]);
    assert.equal(picks.at(-1).items[0].detail, undefined);
  }
  assert.deepEqual(notifications, []);
  const count = picks.length;
  const branches = await artifacts.provideArtifacts('branches');
  assert.deepEqual(branches.map(b => b.id), ['refs/heads/dir/中文', 'refs/heads/main', 'refs/heads/topic']);
  assert.equal(branches[1].icon, 'head');
  await run(artifact);
  assert.equal(calls.at(-1)[0], 'for-each-ref');
  await run(artifact, branches[1]);
  assert.deepEqual(calls.at(-1), ['rebase', 'refs/heads/main']);
  assert.equal(picks.length, count);
  assert.deepEqual(refresh, [undefined, undefined, undefined, undefined]);

  for (const [stderr, expected] of [
    ['error: cannot rebase: You have unstaged changes.\nerror: Please commit or stash them.', 'Git: cannot rebase: You have unstaged changes.'],
    ["fatal: invalid upstream 'topic'", "Git: fatal: invalid upstream 'topic'"],
  ]) {
    result = { failed: true, stderr };
    await run(artifact, branches[2]);
    assert.deepEqual(calls.at(-1), ['rebase', 'refs/heads/topic']);
    assert.deepEqual(notifications.at(-1).slice(0, 3), ['error', expected, { modal: true }]);
    assert.equal(repository.rebaseCommit, undefined);
  }
  const conflict = { failed: true, stdout: 'Auto-merging x\nCONFLICT (content): Merge conflict in x\n' };
  showChanges = true;
  result = { ...conflict, step: hash, stderr: 'error: could not apply aaaaaaa... first' };
  await run(rebase);
  assert.equal(errors.at(-1), 'Conflict');
  assert.deepEqual(notifications.at(-1), ['warning', 'There are merge conflicts. Please resolve them before committing your changes.',
    { modal: false }, 'Show Changes']);
  assert.deepEqual(executed.slice(-2), [['setContext', 'gitRebaseInProgress', true], ['workbench.view.scm']]);
  assert.equal(repository.inputBox.value, 'first 😀');

  // Reopen between stops. A second conflict takes handleCommitError rather
  // than the initial rebase handler, but the refreshed REBASE_HEAD still wins.
  repository = reopen();
  await repository.updateModelState();
  assert.equal(repository.inputBox.value, 'first 😀');
  result = { ...conflict, step: next, stderr: 'error: could not apply bbbbbbb... second' };
  await run(commit, null);
  assert.deepEqual(calls.slice(-3), [
    ['rebase', '--continue'], ['config', '--get-all', 'user.name'], ['config', '--get-all', 'user.email'],
  ]);
  assert.deepEqual(notifications.at(-1).slice(0, 3), ['error', 'Git: could not apply bbbbbbb... second', { modal: true }]);
  assert.equal(repository.inputBox.value, 'second');
  result = { step: undefined };
  await run(commit, null);
  assert.deepEqual(calls.at(-1), ['rebase', '--continue']);
  assert.deepEqual(progress.slice(-3), ['Rebase', 'RebaseContinue', 'RebaseContinue']);
  assert.deepEqual(refresh.slice(-4), [hash, hash, next, undefined]);
  assert.deepEqual(executed.at(-1), ['setContext', 'gitRebaseInProgress', false]);
  assert.equal(repository.inputBox.value, '');

  result = { ...conflict, step: hash };
  await run(rebase);
  result = { failed: true, stderr: 'error: Cannot reset HEAD' };
  await run(abort);
  assert.equal(repository.rebaseCommit.hash, hash);
  assert.equal(notifications.at(-1)[1], 'Git: Cannot reset HEAD');
  result = { step: undefined };
  await run(abort);
  assert.deepEqual(calls.slice(-2), [['rebase', '--abort'], ['rebase', '--abort']]);
  assert.deepEqual(progress.slice(-3), ['Rebase', 'RebaseAbort', 'RebaseAbort']);
  assert.deepEqual(refresh.slice(-3), [hash, hash, undefined]);
  const before = calls.length;
  await run(abort);
  assert.equal(calls.length, before);
  assert.deepEqual(notifications.at(-1), ['information', 'No rebase in progress.']);
  console.log('PASS git-10 rebase: entries, upstream, cancellation, artifacts, progress, errors, reopen, two stops, continue and abort');
})().catch(error => { console.error(error); process.exitCode = 1; });
