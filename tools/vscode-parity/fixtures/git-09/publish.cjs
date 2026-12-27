// Pinned Git extension commands, Repository and Git methods. Only the UI,
// events, publishers and process adapter are substitutes. Git runs locally.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { spawnSync } = require('node:child_process');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
assert.equal(fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const ext = path.join(ref, 'extensions/git');
const { configuration, commands, menus } = JSON.parse(fs.readFileSync(path.join(ext, 'package.json'), 'utf8')).contributes;
const props = configuration.properties;
function source(file) {
  const text = fs.readFileSync(path.join(ext, 'src', file + '.ts'), 'utf8');
  return ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isInterfaceDeclaration(n) && !ts.isTypeAliasDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
function extract(unit, ...names) {
  return names.map(name => declaration(unit, name).getText().replace(/^export /, '')).join('\n');
}
function methods(unit, type, ...names) {
  const { members } = declaration(unit, type);
  return names.map(name => members.find(n => n.name?.text === name && n.body).getText()).join('\n');
}
function compile() {
  const cli = source('git'), repo = source('repository'), center = source('commands');
  const code = [
    extract(source('util'), 'assign', 'filterEvent', 'mapEvent', 'done', 'toDisposable', 'dispose', 'combinedDisposable'),
    extract(source('decorators'), 'decorate', '_throttle', 'throttle'),
    extract(source('api/git.constants'), 'GitErrorCodes', 'RefType', 'ForcePushMode'),
    extract(source('operation'), 'OperationKind', 'Operation'),
    extract(cli, 'GitConfigParser', 'parseGitRemotes', 'GitError', 'getGitErrorCode', 'sanitizePath'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'getBranch', 'push', 'getRemotes', 'getRemotesFS', 'getRemotesGit'), '}',
    extract(repo, 'RepositoryState', 'timeout'),
    'class Repository {', methods(repo, 'Repository', 'run', 'retryRun', 'push', 'pushTo', '_push'), '}',
    extract(center, 'PushType', 'AddRemoteItem'),
    'class Center {', methods(center, 'CommandCenter', '_push', 'push', 'publish', 'createCommand', 'showErrorNotification'), '}',
    extract(source('api/api1'), 'ApiInputBox', 'ApiChange', 'ApiRepositoryState', 'ApiRepositoryUIState',
      'ApiRepository', 'ApiGit', 'ApiImpl'),
    'class Model {', methods(source('model'), 'Model', 'registerRemoteSourcePublisher', 'getRemoteSourcePublishers',
      'firePublishEvent'), '}',
    'class Button {', methods(source('actionButton'), 'ActionButton', 'button', 'getCommitActionButton',
      'getCommitActionButtonPrimaryCommand', 'getCommitActionButtonSecondaryCommands', 'getPublishBranchActionButton',
      'getSyncChangesActionButton'), '}',
    'class Bar {', methods(source('statusbar'), 'SyncStatusBar', 'command', 'updateEnablement', 'onDidRunGitStatus',
      'onDidChangeRemoteSourcePublishers'), '}',
    '({ Git, Backend, Repository, RepositoryState, Center, Model, ApiImpl, ApiRepository, Button, Bar, RefType })',
  ].join('\n');
  return new vm.Script(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText);
}

function manifest() {
  const id = 'git.publish';
  assert.equal(commands.find(c => c.command === id).enablement, '!operationInProgress');
  assert.equal(menus.commandPalette.find(c => c.command === id).when, 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0');
  for (const name of ['scm/title', 'scm/repository']) {
    assert(menus[name].some(m => m.submenu === 'git.branch' && m.when === 'scmProvider == git'));
  }
  assert(menus['git.branch'].some(m => m.command === id && m.group === '4_publish@1'));
  assert(menus['scm/history/title'].some(m => m.command === id && m.group === 'navigation@903' &&
    m.when === 'scmProvider == git && !scmCurrentHistoryItemRefHasRemote'));
  assert.equal(props['git.enableStatusBarSync'].default, true);
  assert.equal(props['git.showActionButton'].default.publish, true);
}

function setup(tmp) {
  const env = {
    PATH: process.env.PATH, HOME: tmp, USERPROFILE: tmp, XDG_CONFIG_HOME: tmp, TMP: tmp, TEMP: tmp,
    GIT_CONFIG_GLOBAL: path.join(tmp, 'empty'), GIT_CONFIG_NOSYSTEM: '1', GIT_TERMINAL_PROMPT: '0',
    GIT_ALLOW_PROTOCOL: 'file', GIT_DEFAULT_HASH: 'sha1', LC_ALL: 'C', GIT_MERGE_AUTOEDIT: 'no',
    GIT_AUTHOR_NAME: 'Fixture', GIT_COMMITTER_NAME: 'Fixture',
    GIT_AUTHOR_EMAIL: 'fixture@example.invalid', GIT_COMMITTER_EMAIL: 'fixture@example.invalid',
  };
  for (const key of ['SYSTEMROOT', 'COMSPEC', 'WINDIR']) if (process.env[key]) env[key] = process.env[key];
  function run(cwd, args) {
    const p = spawnSync('git', args, { cwd, env, windowsHide: true, timeout: 30000, input: '', encoding: 'utf8' });
    assert(Number.isInteger(p.status));
    return { exitCode: p.status, stdout: p.stdout, stderr: p.stderr };
  }
  function git(cwd, ...args) {
    const result = run(cwd, args);
    assert.equal(result.exitCode, 0, args[0] + ': ' + result.stderr);
    return result.stdout.trimEnd();
  }
  const root = path.join(tmp, 'work');
  const local = (...args) => git(root, ...args);
  git(tmp, 'init', '-qb', 'main', root);
  const file = path.join(root, '中文 😀.txt');
  fs.writeFileSync(file, 'base\n');
  local('add', '--all');
  local('commit', '-qm', 'base');
  const base = local('rev-parse', 'HEAD');
  function bare(name) {
    const dir = path.join(tmp, name + '.git').split(path.sep).join('/');
    git(tmp, 'clone', '-q', '--bare', '--no-hardlinks', root, dir);
    const read = ref => git(dir, 'for-each-ref', '--format=%(objectname)', ref);
    return { dir, branch: ref => read('refs/heads/' + ref),
      competing: () => git(dir, 'commit-tree', base + '^{tree}', '-p', base, '-m', 'competing'),
      update: (ref, value) => git(dir, 'update-ref', 'refs/heads/' + ref, value) };
  }
  const left = bare('origin'), right = bare('backup');
  local('checkout', '-qb', 'topic/one');
  local('commit', '-qm', 'local', '--allow-empty');
  const tip = local('rev-parse', 'HEAD');
  const tracking = branch => local('for-each-ref', '--format=%(upstream)', 'refs/heads/' + branch);
  return { root, local, left, right, tip, tracking, run: args => run(root, args) };
}

async function host({ root, local, run }) {
  const registry = new Map(), state = new Map(), settings = {};
  const calls = [], results = [], warnings = [], errors = [], choices = [], events = [], changes = [];
  const pick = {}, noop = () => {};
  const logger = { trace: noop, warn: noop, info: noop, error: noop };
  const types = compile().runInNewContext({
    isWindows: process.platform === 'win32', isMacintosh: process.platform === 'darwin',
    fs: { readFile: fs.promises.readFile }, path, command: (id, options) => (_, key) => { registry.set(id, { key, options }); },
    process: { env: {} }, console: logger, setTimeout, commands: { executeCommand: noop },
    GitBaseApi: { getAPI: () => ({ registerRemoteSourceProvider: () => ({ dispose: noop }) }) },
    Uri: { file: fsPath => ({ fsPath }) }, CancellationError: class extends Error {},
    l10n: { t(text, ...args) {
      if (typeof text !== 'string') { args = text.args ?? []; text = text.message; }
      return text.replace(/\{(\d+)\}/g, (_, i) => args[i]);
    } },
    workspace: { getConfiguration(section) {
      assert.equal(section, 'git');
      return { get: name => settings[name] ?? props['git.' + name]?.default };
    } },
    window: {
      showQuickPick(items, { placeHolder }) {
        choices.push({ placeHolder, items: Array.from(items, i => [i.label, i.description, i.alwaysShow]) });
        return items.find(i => i.label === pick.label);
      },
      showWarningMessage(text, ...args) { warnings.push([text, ...args]); return pick.warning; },
      showErrorMessage(text) { errors.push(text); },
    },
    cp: { spawn(_, args, options) {
      assert.equal(options.cwd, root);
      if (args[0] === 'push') {
        assert(!args.some(a => a.startsWith('--force') || a.startsWith('+')));
        calls.push(args.join(' '));
      }
      return run(Array.from(args));
    } },
    exec: child => child,
  }, { contextCodeGeneration: { strings: false, wasm: false } });
  const { Git, Backend, Repository, RepositoryState, Center, Model, ApiImpl, Button, Bar } = types;
  const git = Object.assign(new Git(), { path: 'fixture', env: {}, commandsToLog: [], userAgent: 'test',
    log: noop, compareGitVersionTo: () => 1 });
  const backend = Object.assign(new Backend(), { git, _git: git, root, repositoryRoot: root, logger,
    dotGit: { path: path.join(root, '.git') } });
  const repo = Object.assign(new Repository(), {
    state: RepositoryState.Idle, repository: backend, root, sourceControl: {}, pushErrorHandlerRegistry: { getPushErrorHandlers: () => [] },
    _operations: { start: noop, end: noop }, _onRunOperation: { fire: noop },
    _onDidRunOperation: { fire: e => results.push(e) }, optimisticUpdateEnabled: () => false,
    async updateModelState() {
      this.remotes = await backend.getRemotes();
      const name = local('rev-parse', '--abbrev-ref', 'HEAD');
      this.HEAD = name === 'HEAD' ? { commit: local('rev-parse', 'HEAD') } : await backend.getBranch(name);
    },
  });
  await repo.updateModelState();
  const model = Object.assign(new Model(), {
    getRepository: item => item === repo ? item : undefined,
    remoteSourcePublishers: new Set(),
    _onDidAddRemoteSourcePublisher: { fire: p => changes.push('+' + p.name) },
    _onDidRemoveRemoteSourcePublisher: { fire: p => changes.push('-' + p.name) },
    _onDidPublish: { fire: e => events.push(e) },
  });
  const api = new ApiImpl({ model });
  const button = Object.assign(new Button(), {
    repository: repo, logger, state: { HEAD: repo.HEAD },
    postCommitCommandCenter: { getPrimaryCommand: () => ({ command: 'git.commit' }), getSecondaryCommands: () => [] },
  });
  const bar = Object.assign(new Bar(), { repository: repo, remoteSourcePublisherRegistry: model, state: {} });
  function status() {
    bar.updateEnablement();
    bar.onDidRunGitStatus();
    bar.onDidChangeRemoteSourcePublishers();
    return bar.command;
  }
  const center = Object.assign(new Center(), {
    logger, model, telemetryReporter: { sendTelemetryEvent: noop },
    addRemote: () => { pick.added = true; },
    globalState: { get: (key, fallback) => state.get(key) ?? fallback, update: (key, value) => state.set(key, value) },
  });
  for (const id of ['git.publish', 'git.push']) {
    const { key, options } = registry.get(id);
    assert(options.repository);
    center.createCommand(id, key, center[key], options);
  }
  return { repo, button, status, api, calls, results, warnings, errors, choices, events, changes, pick, state, settings,
    publish: () => center.publish(repo), push: () => center.push(repo), ...types };
}

async function providers(h) {
  const { repo, settings, button, status, api, events, pick, choices, warnings, errors } = h;
  assert.equal(status(), undefined);
  assert.equal(button.button.command.command, 'git.publish');
  assert.equal(button.button.command.arguments[0], repo.sourceControl);
  assert.equal(button.button.command.tooltip, 'Publish Branch "topic/one"');
  button.state.repositoryHasChangesToCommit = true;
  assert.equal(button.button.command.command, 'git.commit');
  button.state.repositoryHasChangesToCommit = false;
  for (const flag of ['isCommitInProgress', 'isMergeInProgress', 'isRebaseInProgress']) {
    button.state[flag] = true;
    assert.equal(button.getPublishBranchActionButton(), undefined);
    button.state[flag] = false;
  }
  button.state.isSyncInProgress = true;
  assert(!button.button.enabled && button.button.command.title.startsWith('$(sync~spin)'));
  button.state.isSyncInProgress = false;
  settings.showActionButton = { ...props['git.showActionButton'].default, publish: false };
  assert.notEqual(button.button.command.command, 'git.publish');
  delete settings.showActionButton;
  await h.publish();
  assert.equal(warnings.at(-1)[0], 'Your repository has no remotes configured to publish to.');
  const received = [];
  const publisher = { name: 'Local', icon: 'cloud', async publishRepository(...args) {
    assert.equal(args.length, 1);
    const [item] = args;
    assert(item instanceof h.ApiRepository);
    assert.equal(item.rootUri.fsPath, repo.root);
    assert.equal(item.state.HEAD.name, 'topic/one');
    received.push(item);
  } };
  const first = api.registerRemoteSourcePublisher(publisher);
  assert.equal(status().tooltip, 'Publish to Local');
  await h.publish();
  assert.equal(choices.length, 0);
  assert.equal(received.length, 1);
  // A resolved provider emits the event even when it set no tracking ref.
  assert.equal(events[0].branch, 'topic/one');
  assert(events[0].repository instanceof h.ApiRepository);
  assert.equal(events[0].repository.state.HEAD.upstream, undefined);
  const other = api.registerRemoteSourceProvider({
    name: 'Failing', getRemoteSources: () => [],
    async publishRepository() { throw new Error('fixture publisher failure'); },
  });
  assert.equal(status().tooltip, 'Publish to...');
  await h.publish();
  assert.equal(choices.at(-1).placeHolder, 'Pick a provider to publish the branch "topic/one" to:');
  assert.deepEqual(choices.at(-1).items, [
    ['$(cloud) Publish to Local', undefined, true], ['Publish to Failing', undefined, true],
  ]);
  assert.equal(events.length, 1);
  pick.label = 'Publish to Failing';
  await h.publish();
  assert.match(errors.at(-1), /fixture publisher failure/);
  assert.equal(events.length, 1);
  pick.label = '$(cloud) Publish to Local';
  await h.publish();
  assert.equal(received.length, 2);
  assert.equal(events.length, 2);
  await h.push();
  assert.equal(warnings.at(-1)[1], 'Add Remote');
  assert.equal(received.length, 2);
  first.dispose();
  other.dispose();
  assert.deepEqual(h.changes, ['+Local', '+Failing', '-Local', '-Failing']);
  assert.equal(status(), undefined);
  assert.deepEqual(h.calls, []);
}

async function exercise(tmp) {
  const fixture = setup(tmp);
  const { local, left, right, tip, tracking } = fixture;
  const h = await host(fixture);
  const { repo, status, pick, events, calls, choices, results } = h;
  await providers(h);
  const switchTo = async branch => {
    local('checkout', '-qb', branch);
    await repo.updateModelState();
    h.button.state.HEAD = repo.HEAD;
    assert.equal(status().command, 'git.publish');
  };
  local('remote', 'add', 'origin', left.dir);
  await repo.updateModelState();
  assert.equal(status().tooltip, 'Publish Branch');
  h.settings.enableStatusBarSync = false;
  assert.equal(status(), undefined);
  h.settings.enableStatusBarSync = true;
  const previous = choices.length;
  await h.publish();
  assert.equal(choices.length, previous);
  assert.equal(calls.at(-1), 'push -u origin topic/one');
  assert.equal(left.branch('topic/one'), tip);
  assert.equal(tracking('topic/one'), 'refs/remotes/origin/topic/one');
  assert.equal(status().command, 'git.sync');
  h.button.state.HEAD = repo.HEAD;
  assert.equal(h.button.getPublishBranchActionButton(), undefined);

  local('remote', 'add', 'backup', right.dir);
  await switchTo('topic/two');
  const count = events.length;
  pick.label = undefined;
  await h.publish();
  assert.equal(choices.at(-1).placeHolder, 'Pick a remote to publish the branch "topic/two" to:');
  const add = '$(plus) Add a new remote...';
  assert.deepEqual(choices.at(-1).items, [
    ['origin', left.dir, undefined], ['backup', right.dir, undefined], [add, '', true],
  ]);
  pick.label = add;
  await h.publish();
  assert.equal(pick.added, true); // simulated cancellation in Add Remote
  assert.equal(events.length, count);
  assert.equal(tracking('topic/two'), '');
  assert.equal(calls.length, 1);
  pick.label = 'backup';
  await h.publish();
  assert.equal(calls.at(-1), 'push -u backup topic/two');
  assert.equal(left.branch('topic/two'), '');
  assert.equal(right.branch('topic/two'), tip);
  assert.equal(local('config', '--get', 'branch.topic/two.remote'), 'backup');
  assert.equal(local('config', '--get', 'branch.topic/two.merge'), 'refs/heads/topic/two');
  assert.equal(local('rev-parse', '@{upstream}'), tip);
  assert.equal(events.at(-1).branch, 'topic/two');

  await switchTo('from-push');
  await h.push();
  assert.equal(results.at(-1).error.gitErrorCode, 'NoUpstreamBranch');
  const [message, opts, yes, always] = h.warnings.at(-1);
  assert(message.includes('has no remote branch') && opts.modal);
  assert.deepEqual([yes, always], ['OK', "OK, Don't Ask Again"]);
  assert.equal(tracking('from-push'), '');
  pick.warning = always;
  await h.push();
  assert.equal(h.state.get('confirmBranchPublish'), false);
  assert.deepEqual(calls.slice(-2), ['push', 'push -u backup from-push']);
  assert.equal(tracking('from-push'), 'refs/remotes/backup/from-push');
  assert.equal(right.branch('from-push'), tip);
  const before = h.warnings.length;
  await switchTo('without-prompt');
  await h.push();
  assert.equal(h.warnings.length, before);
  assert.equal(right.branch('without-prompt'), tip);

  const success = events.length;
  const competing = left.competing();
  left.update('diverged', competing);
  pick.label = 'origin';
  await switchTo('diverged');
  await h.publish();
  assert.equal(results.at(-1).error.gitErrorCode, 'PushRejected');
  assert.equal(left.branch('diverged'), competing);
  assert.equal(tracking('diverged'), '');
  fs.writeFileSync(path.join(right.dir, 'hooks', 'pre-receive'), '#!/bin/sh\necho "Permission denied" >&2\nexit 1\n', { mode: 0o755 });
  await switchTo('denied');
  pick.label = 'backup';
  await h.publish();
  assert.match(results.at(-1).error.stderr, /Permission denied/);
  assert.equal(right.branch('denied'), '');
  assert.equal(tracking('denied'), '');

  local('checkout', '-q', '--detach', tip);
  await repo.updateModelState();
  h.button.state.HEAD = repo.HEAD;
  assert.equal(h.button.getPublishBranchActionButton(), undefined);
  assert.equal(status().command, '');
  // The direct command itself still forwards the empty branch to Git.
  pick.label = 'origin';
  await h.publish();
  assert.equal(calls.at(-1), 'push -u origin');
  assert(results.at(-1).error);
  assert.equal(events.length, success);
  assert.equal(local('rev-parse', 'HEAD'), tip);
}

async function main() {
  manifest();
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'alula-publish-'));
  try {
    await exercise(tmp);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 3 });
  }
}
main().then(() => {
  console.log('PASS pinned publish, providers, SCM, status bar, upstream, push hand-off, cancellation, rejection and detached HEAD');
}, error => {
  console.error(error);
  process.exitCode = 1;
});
