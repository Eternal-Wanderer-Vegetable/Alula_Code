// Run the pinned graph context menu and Git extension against a mock host,
// process responses and a linked worktree gitdir. operation.cjs covers commit.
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
const { commands, menus } = json('package.json').contributes;
const strings = json('package.nls.json');
const pick = 'git.cherryPick', graph = 'git.graph.cherryPick', abort = 'git.cherryPickAbort';
const visible = 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0';
for (const [id, title, when] of [
  [pick, 'Cherry Pick...', visible],
  [graph, 'Cherry Pick', 'false'],
  [abort, 'Abort Cherry Pick', visible + ' && gitCherryPickInProgress'],
]) {
  const entry = commands.find(c => c.command === id);
  assert.equal(strings[entry.title.slice(1, -1)], title);
  assert.equal(entry.enablement, '!operationInProgress');
  assert.equal(menus.commandPalette.find(c => c.command === id).when, when);
}
const menu = 'scm/historyItem/context';
assert.deepEqual(menus[menu].find(c => c.command === graph),
  { command: graph, when: 'scmProvider == git', group: '4_modify@1' });
assert(!commands.some(c => c.command === 'git.cherryPickContinue'));
assert(!menus['git.commit'].some(c => c.command === abort));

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
const center = source('commands'), operations = source('operation'), repo = source('repository'), cli = source('git');
const scm = '../../../src/vs/workbench/contrib/scm/browser/';
const code = [
  extract(source(scm + 'util'), 'isSCMHistoryItemViewModelTreeElement'),
  'class Pane {', methods(source(scm + 'scmHistoryViewPane'), 'SCMHistoryViewPane', ['_onContextMenu']), '}',
  extract(source('api/git.constants'), 'GitErrorCodes'), extract(cli, 'GitError'), extract(cli, 'getGitErrorCode'),
  extract(operations, 'OperationKind'), extract(operations, 'Operation'), extract(operations, 'OperationManager'),
  'class Center {', methods(center, 'CommandCenter', ['cherryPick', 'cherryPick2', 'cherryPickAbort',
    'createCommand', 'showErrorNotification']), '}',
  extract(repo, 'RepositoryState'), 'class Repo {', methods(repo, 'Repository', ['cherryPick', 'cherryPickAbort',
    'run', 'retryRun', 'cherryPickInProgress', 'isCherryPickInProgress']), '}',
  'class Git {', methods(cli, 'Repository', ['cherryPick', 'cherryPickAbort']), '}',
].join('\n');
const compiled = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const registry = new Map(), prompts = [], notifications = [], executed = [];
let input, active = false, showChanges = false;
const mocks = {
  path: path.posix, fs: { exists(p, cb) { assert.equal(p, '/main/.git/worktrees/linked/CHERRY_PICK_HEAD'); cb(active); } },
  window: {
    showInputBox(options) { prompts.push(options); return input; },
    showWarningMessage(...args) { notifications.push(['warning', ...args]); return showChanges ? 'Show Changes' : undefined; },
    showErrorMessage(...args) { notifications.push(['error', ...args]); },
    showInformationMessage(...args) { notifications.push(['information', ...args]); },
  },
  DisposableStore: class {}, MenuRegistry: { getMenuItems: () => [] }, isIMenuItem: () => false,
  MenuId: { SCMHistoryItemContext: menu, SCMHistoryItemRefContext: 'scm/historyItemRef/context' },
  getFlatContextMenuActions: groups => groups.flatMap(group => group[1]),
  l10n: { t: (message, ...args) => message.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
  commands: { executeCommand: (...args) => executed.push(args) },
  command: (id, options) => (_, key) => { registry.set(id, { key, options }); },
};
const types = new Function(...Object.keys(mocks), compiled +
  '\nreturn { Pane, Center, Repo, Git, GitError, getGitErrorCode, RepositoryState, OperationManager };')(...Object.values(mocks));

const calls = [], responses = [], refresh = [], errors = [];
const manager = new types.OperationManager({ trace() {} });
const git = Object.assign(new types.Git(), {
  dotGit: { path: '/main/.git/worktrees/linked' },
  async exec(args) {
    calls.push(args);
    const result = responses.shift() ?? { active: false };
    if ('active' in result) active = result.active;
    if (result.stderr) throw new types.GitError({ ...result, gitErrorCode: types.getGitErrorCode(result.stderr) });
  },
});
const provider = { historyProvider: { get() {} } };
const repository = Object.assign(new types.Repo(), {
  root: '/linked', sourceControl: provider, state: types.RepositoryState.Idle, repository: git,
  _cherryPickInProgress: false, _operations: manager,
  _onRunOperation: { fire(kind) {
    assert.equal(kind, 'CherryPick');
    assert(!manager.isIdle() && manager.shouldShowProgress() && !manager.shouldDisableCommands());
  } },
  _onDidRunOperation: { fire({ error }) {
    assert(manager.isIdle() && !manager.shouldShowProgress());
    if (error) errors.push(error.gitErrorCode);
  } },
  optimisticUpdateEnabled: () => false,
  async updateModelState() {
    this.cherryPickInProgress = await this.isCherryPickInProgress();
    refresh.push(this.cherryPickInProgress);
  },
});
const dispatcher = Object.assign(new types.Center(), {
  model: { getRepository: arg => arg === provider ? repository : undefined },
  telemetryReporter: { sendTelemetryEvent() {} },
});
const handlers = new Map();
for (const id of [pick, graph, abort]) {
  const { key, options } = registry.get(id);
  assert.equal(options.repository, true);
  handlers.set(id, dispatcher.createCommand(id, key, dispatcher[key], options));
}
const run = (id, ...args) => handlers.get(id)(provider, ...args);

function graphAction(kind, historyItem) {
  let action;
  const pane = Object.assign(new types.Pane(), {
    _contextMenuDisposables: {}, scopedContextKeyService: { createOverlay: keys => keys },
    _menuService: { getMenuActions(id, _, options) {
      assert.equal(id, menu);
      assert.equal(options.arg, provider);
      assert.equal(options.shouldForwardArgs, true);
      return [['4_modify', [item => handlers.get(graph)(options.arg, item)]]];
    } },
    contextMenuService: { showContextMenu(options) {
      assert.equal(options.getActionsContext(), historyItem);
      action = () => options.getActions()[0](options.getActionsContext());
    } },
  });
  pane._onContextMenu({ element: {
    type: 'historyItemViewModel', repository: { provider }, historyItemViewModel: { kind, historyItem },
  } });
  return action;
}

const hash = 'abc123de'.repeat(5);
const empty = 'The previous cherry-pick is now empty, possibly due to conflict resolution.';
const warning = ['warning', 'There were merge conflicts while cherry picking the changes. Resolve the conflicts before committing them.',
  { modal: false }, 'Open Git Log', 'Show Command Output', 'Show Changes'];
(async () => {
  await run(pick);
  assert.deepEqual(prompts[0], { placeHolder: 'Commit Hash', prompt: 'Please provide the commit hash', ignoreFocusOut: true });
  input = '';
  await run(pick);
  await run(graph);
  assert.equal(graphAction('incoming-changes', { id: 'incoming' }), undefined);
  assert.equal(graphAction('outgoing-changes', { id: 'outgoing' }), undefined);
  assert.deepEqual(calls, []);

  input = hash.substring(0, 8);
  await run(pick);
  assert.deepEqual(calls.at(-1), ['cherry-pick', input]);
  const selected = graphAction('node', { id: hash, displayId: 'abc123d', subject: '中文 😀' });
  await selected();
  assert.deepEqual(calls.at(-1), ['cherry-pick', hash]);
  assert.equal(prompts.length, 3);
  assert.deepEqual(refresh, [false, false]);
  assert.deepEqual(notifications, []);

  // The fixed version passes raw input, even whitespace, and classifies
  // every non-empty failure as a conflict regardless of CHERRY_PICK_HEAD.
  input = '  ' + hash + '  ';
  responses.push({ stderr: 'fatal: bad revision' });
  await run(pick);
  assert.deepEqual(calls.at(-1), ['cherry-pick', input]);
  assert.deepEqual(notifications.at(-1), warning);
  responses.push({ stderr: 'error: commit ' + hash + ' is a merge but no -m option was given.\nfatal: cherry-pick failed' });
  await graphAction('HEAD', { id: hash, parentIds: ['b'.repeat(40), 'c'.repeat(40)] })();
  assert.deepEqual(calls.at(-1), ['cherry-pick', hash]);
  assert.deepEqual(notifications.at(-1), warning);
  assert.deepEqual(errors, ['CherryPickConflict', 'CherryPickConflict']);
  assert.deepEqual(refresh.slice(-2), [false, false]);
  assert.deepEqual(executed, []);

  // Automatic abort is inside the single CherryPick operation. Its failure
  // must surface and keep the active state until an explicit abort succeeds.
  responses.push({ active: true, stderr: empty });
  await selected();
  assert.deepEqual(calls.slice(-2), [['cherry-pick', hash], ['cherry-pick', '--abort']]);
  assert.equal(errors.at(-1), 'CherryPickEmpty');
  assert.deepEqual(notifications.at(-1), ['information', 'The changes are already present in the current branch.', { modal: false }]);
  assert.equal(repository.cherryPickInProgress, false);
  assert.equal(refresh.length, 5);
  responses.push({ active: true, stderr: empty }, { stderr: 'error: Unable to reset HEAD' });
  await selected();
  assert.deepEqual(calls.slice(-2), [['cherry-pick', hash], ['cherry-pick', '--abort']]);
  assert.deepEqual(notifications.at(-1).slice(0, 3), ['error', 'Git: Unable to reset HEAD', { modal: true }]);
  assert.equal(repository.cherryPickInProgress, true);
  await run(abort);
  assert.deepEqual(calls.at(-1), ['cherry-pick', '--abort']);
  assert.deepEqual(refresh.slice(-2), [true, false]);

  showChanges = true;
  responses.push({ active: true, stderr: 'error: could not apply abc123d... changes', stdout: 'CONFLICT (content): Merge conflict in x' });
  await selected();
  assert.equal(errors.at(-1), 'CherryPickConflict');
  assert.deepEqual(notifications.at(-1), warning);
  assert.deepEqual(executed.slice(-2), [['setContext', 'gitCherryPickInProgress', true], ['workbench.view.scm']]);
  assert.equal(repository.cherryPickInProgress, true);
  responses.push({ stderr: 'error: Entry x not uptodate. Cannot merge.' });
  await run(abort);
  assert.equal(notifications.at(-1)[1], 'Git: Entry x not uptodate. Cannot merge.');
  assert.equal(repository.cherryPickInProgress, true);
  await run(abort);
  assert.deepEqual(calls.slice(-3), [['cherry-pick', hash], ['cherry-pick', '--abort'], ['cherry-pick', '--abort']]);
  assert.deepEqual(refresh.slice(-3), [true, true, false]);
  assert.deepEqual(executed.at(-1), ['setContext', 'gitCherryPickInProgress', false]);

  // The palette condition hides Abort when idle. The handler itself still tries.
  responses.push({ stderr: 'error: no cherry-pick or revert in progress' });
  await run(abort);
  assert.deepEqual(calls.at(-1), ['cherry-pick', '--abort']);
  assert.equal(notifications.at(-1)[1], 'Git: no cherry-pick or revert in progress');
  assert.equal(repository.cherryPickInProgress, false);
  assert.equal(responses.length, 0);
  console.log('PASS git-10 pick: input, cancellation, graph context, success, invalid merge, empty, conflict, refresh and abort');
})().catch(error => { console.error(error); process.exitCode = 1; });
