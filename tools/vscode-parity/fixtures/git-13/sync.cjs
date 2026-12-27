// Pinned TS commands, operation manager, commit choices and button logic.
// The host supplies UI state, memento, events, commit input/cleanup and
// a synchronous process adapter. All remotes are local scratch repositories.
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
const ids = ['git.sync', 'git.syncRebase'];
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
  const ctor = declaration(repo, 'Repository').members.find(ts.isConstructorDeclaration);
  const statements = ctor.body.statements;
  const listener = statements.findIndex(n => n.declarationList?.declarations[0].name.text === 'onSuccessfulPush');
  assert(listener > 0);
  const code = [
    extract(source('util'), 'assign', 'dispose', 'filterEvent', 'done'),
    extract(source('decorators'), 'decorate', '_throttle', 'throttle'),
    extract(source('api/git.constants'), 'GitErrorCodes', 'RefType', 'Status', 'ForcePushMode'),
    extract(source('operation'), 'OperationKind', 'Operation', 'OperationManager'),
    extract(cli, 'GitConfigParser', 'parseGitRemotes', 'GitError', 'getGitErrorCode', 'sanitizePath'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'getBranch', 'getRemotes', 'getRemotesFS', 'getRemotesGit',
      'fetch', 'fetchTags', 'pull', 'push', 'commit', 'handleCommitError'), '}',
    extract(repo, 'RepositoryState', 'timeout'),
    'class Repository { listen() {', statements[listener].getText(), statements[listener + 1].getText(), '}',
    methods(repo, 'Repository', 'run', 'retryRun', 'sync', '_sync', 'maybeAutoStash', 'checkIfMaybeRebased',
      '_pullAndHandleTagConflict', 'handleTagConflict', 'fetchAll', '_fetch', 'push', '_push', 'commit',
      'syncLabel', 'syncTooltip', 'isBranchProtected'), '}',
    extract(center, 'PushType'),
    'class Center {', methods(center, 'CommandCenter', 'sync', 'syncRebase', '_sync', 'syncAll',
      'push', '_push', 'commit', 'commitStaged', 'commitAmend', 'createCommand', 'showErrorNotification'), '}',
    extract(source('postCommitCommands'), 'GitPostCommitCommandsProvider', 'CommitCommandsCenter'),
    'class Action {', methods(source('actionButton'), 'ActionButton', 'button', 'getCommitActionButton',
      'getCommitActionButtonPrimaryCommand', 'getCommitActionButtonSecondaryCommands', 'getPublishBranchActionButton',
      'getSyncChangesActionButton', 'onDidChangeOperations'), '}',
    'class Bar {', methods(source('statusbar'), 'SyncStatusBar', 'command', 'onDidChangeOperations', 'updateEnablement'), '}',
    '({ Git, Backend, Repository, RepositoryState, Center, GitPostCommitCommandsProvider, CommitCommandsCenter,',
    '   OperationManager, Action, Bar })',
  ].join('\n');
  return new vm.Script(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText);
}
const script = compile();

function manifest() {
  for (const id of ids) {
    assert.equal(commands.find(c => c.command === id).enablement, '!operationInProgress');
    assert.equal(menus.commandPalette.find(c => c.command === id).when,
      'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0');
  }
  for (const menu of ['scm/title', 'scm/repository']) {
    assert(menus[menu].some(m => m.submenu === 'git.pullpush' && m.when === 'scmProvider == git'));
  }
  assert.deepEqual(menus['git.pullpush'].filter(m => ids.includes(m.command)), [
    { command: 'git.sync', group: '1_sync@1' },
    { command: 'git.syncRebase', when: 'gitState == idle', group: '1_sync@2' },
  ]);
  assert.equal(props['git.confirmSync'].default, true);
  assert.equal(props['git.confirmSync'].scope, undefined);
  assert.deepEqual(props['git.postCommitCommand'].enum, ['none', 'push', 'sync']);
  assert.equal(props['git.showActionButton'].default.sync, true);
  for (const key of ['followTagsWhenSync', 'rebaseWhenSync', 'postCommitCommand', 'rememberPostCommitCommand',
    'pullTags', 'autoStash', 'fetchOnPull', 'supportCancellation', 'enableStatusBarSync', 'showProgress']) {
    assert.equal(props['git.' + key].scope, 'resource');
    assert.equal(props['git.' + key].default, key === 'postCommitCommand' ? 'none' :
      ['pullTags', 'enableStatusBarSync', 'showProgress'].includes(key));
  }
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
  function run(cwd, args, input = '') {
    const p = spawnSync('git', args, { cwd, env, windowsHide: true, timeout: 30000, input, encoding: 'utf8' });
    assert(Number.isInteger(p.status));
    return { exitCode: p.status, stdout: p.stdout, stderr: p.stderr };
  }
  function git(cwd, ...args) {
    const result = run(cwd, args);
    assert.equal(result.exitCode, 0, args[0] + ': ' + result.stderr);
    return result.stdout.trimEnd();
  }
  const seed = path.join(tmp, 'seed');
  git(tmp, 'init', '-qb', 'main', seed);
  function stage(root, file, text) {
    fs.writeFileSync(path.join(root, file), text + '\n');
    git(root, 'add', '--', file);
  }
  function commit(root, file, text) {
    stage(root, file, text);
    git(root, 'commit', '-qm', text);
    return git(root, 'rev-parse', 'HEAD');
  }
  const base = commit(seed, 'data', 'base');
  git(seed, 'branch', 'deploy');
  return name => {
    const root = path.join(tmp, name), peer = root + '-peer';
    const origin = (root + ' 上游.git').split(path.sep).join('/');
    git(tmp, 'clone', '-q', '--bare', '--no-hardlinks', seed, origin);
    git(tmp, 'clone', '-q', '--no-hardlinks', origin, root);
    const local = (...args) => git(root, ...args);
    const remote = (ref = 'refs/heads/deploy') => git(origin, 'for-each-ref', '--format=%(objectname)', ref);
    local('branch', '--set-upstream-to=origin/deploy', 'main');
    local('config', 'pull.rebase', 'false');
    local('config', 'user.name', 'Fixture');
    local('config', 'user.email', 'fixture@example.invalid');
    function upstream(file, text) {
      if (!fs.existsSync(peer)) git(tmp, 'clone', '-q', '-b', 'deploy', '--no-hardlinks', origin, peer);
      const tip = commit(peer, file, text);
      git(peer, 'push', '-q', 'origin', 'HEAD:deploy');
      local('fetch', '-q', 'origin');
      return tip;
    }
    return { root, origin, local, remote, base, upstream,
      tagBase: tag => git(origin, 'tag', tag, base), oid: (ref = 'HEAD') => local('rev-parse', ref),
      edit: (file, text) => commit(root, file, text), stage: text => stage(root, 'staged', text),
      run(args, input) {
        if (['fetch', 'pull', 'push'].includes(args[0])) {
          assert.equal(local('remote', 'get-url', '--all', 'origin'), origin);
          if (args[0] === 'push') {
            assert.equal(local('remote', 'get-url', '--push', '--all', 'origin'), origin);
            assert(/^push( --follow-tags)?( origin main:deploy)?$/.test(args.join(' ')));
          }
        }
        return run(root, args, input);
      } };
  };
}

async function host(work, settings = {}, storage = new Map()) {
  const { root } = work;
  const registry = new Map(), pending = new Map(), pick = {};
  const calls = [], progress = [], updates = [], posts = [], results = [], notices = [], changes = [];
  const noop = () => {}, disposable = { dispose: noop };
  const logger = { trace: noop, warn: noop, info: noop, error: noop };
  const globalState = {
    get(key, fallback) { return storage.has(key) ? storage.get(key) : fallback; },
    async update(key, value) {
      if (value === undefined) storage.delete(key);
      else storage.set(key, value);
    },
  };
  const commandHost = {
    async executeCommand(id, api) {
      assert.equal(api.rootUri.fsPath, root);
      assert(['git.sync', 'git.push'].includes(id));
      posts.push(id);
      await pending.get(id)(api);
    },
  };
  const types = script.runInNewContext({
    isWindows: process.platform === 'win32', isMacintosh: process.platform === 'darwin',
    fs: { readFile: fs.promises.readFile }, path, command: (id, options) => (_, key) => { registry.set(id, { key, options }); },
    ApiRepository: class { constructor(repo) { this.state = repo; this.rootUri = { fsPath: repo.root }; } },
    EventEmitter: class { fire() {} }, ProgressLocation: { Notification: 15 },
    process: { env: {} }, console: logger, setTimeout, commands: commandHost,
    Uri: { file: fsPath => ({ fsPath }) }, CancellationError: class extends Error {},
    l10n: { t: (text, ...args) => {
      if (typeof text === 'object') ({ message: text, args = [] } = text);
      return text.replace(/\{(\d+)\}/g, (_, i) => args[i]);
    } },
    workspace: {
      getConfiguration(section, uri) {
        assert.equal(section, 'git');
        if (uri) assert.equal(uri.fsPath, root);
        return {
          get: (name, fallback) => settings[name] ?? props['git.' + name]?.default ?? fallback,
          update(name, value, global) { updates.push([name, value, global]); settings[name] = value; },
        };
      },
      onDidChangeConfiguration(fn) { changes.push(fn); return disposable; },
    },
    window: {
      withProgress(opts, fn) {
        progress.push({ title: opts.title, location: opts.location, cancellable: opts.cancellable });
        return fn({}, { isCancellationRequested: !!pick.cancel });
      },
      showWarningMessage(text, ...options) {
        notices.push([text, ...options.map(o => o.title ?? o)]);
        return options.find(o => (o.title ?? o) === pick.warning);
      },
      showInformationMessage(text) { notices.push([text]); },
      showErrorMessage(text, ...args) { notices.push([text, ...args]); },
    },
    cp: { spawn(_, args, options) {
      assert.equal(options.cwd, root);
      if (options.cancellationToken?.isCancellationRequested) throw new Error('Cancelled');
      calls.push(args.join(' '));
      const child = work.run(Array.from(args), options.input);
      if (options.input) child.stdin = { on: noop, end: text => assert.equal(text, options.input) };
      return child;
    } },
    exec: child => child,
  }, { contextCodeGeneration: { strings: false, wasm: false } });
  const { Git, Backend, Repository, RepositoryState, Center, OperationManager, Action, Bar,
    CommitCommandsCenter, GitPostCommitCommandsProvider } = types;
  const git = Object.assign(new Git(), { path: 'fixture', env: {}, commandsToLog: [], userAgent: 'test',
    log: noop, compareGitVersionTo: () => 1 });
  const backend = Object.assign(new Backend(), { git, _git: git, root, repositoryRoot: root, logger,
    dotGit: { path: path.join(root, '.git') } });
  const operations = new OperationManager(logger), listeners = [];
  const repo = Object.assign(new Repository(), {
    state: RepositoryState.Idle, repository: backend, root, sourceControl: {}, disposables: [],
    remotes: await backend.getRemotes(), pushErrorHandlerRegistry: { getPushErrorHandlers: () => [] },
    onDidRunOperation: fn => listeners.push(fn),
    operations, _operations: operations, _onRunOperation: { fire(kind) {
      if (['Sync', 'PostCommitCommand', 'Commit'].includes(kind)) {
        const { action, status } = buttons();
        progress.push({ kind, show: operations.shouldShowProgress(), blocking: operations.shouldDisableCommands(),
          title: action?.command.title, status: status?.command });
      }
    } },
    _onDidRunOperation: { fire(e) {
      results.push(e);
      for (const listener of listeners) listener(e);
    } },
    branchProtection: new Map(), optimisticUpdateEnabled: () => false,
    indexGroup: { resourceStates: [] }, workingTreeGroup: { resourceStates: [] },
    appendAICoAuthorTrailer: text => text, commitOperationCleanup: noop,
    async updateModelState() { this.HEAD = await backend.getBranch('main'); },
  });
  repo.listen();
  await repo.updateModelState();
  const model = {
    repositories: [repo],
    getRepository: item => item === repo || item?.state === repo || item?.fsPath === root ? repo : undefined,
  };
  const center = Object.assign(new Center(), {
    logger, model, globalState, telemetryReporter: { sendTelemetryEvent: noop },
    commitWithAnyInput: (target, opts) => target.commit('local from input', opts),
  });
  const run = {};
  for (const id of [...ids, 'git.push', 'git.commit', 'git.commitStaged', 'git.commitAmend']) {
    const { key, options } = registry.get(id);
    assert(options.repository);
    const dispatch = center.createCommand(id, key, center[key], options);
    pending.set(id, dispatch);
    run[key] = (...args) => dispatch(repo, ...args);
  }
  const provider = new GitPostCommitCommandsProvider(model);
  await new Promise(ready => {
    repo.commitCommandCenter = new CommitCommandsCenter(globalState, repo, {
      getPostCommitCommandsProviders: () => [provider],
      onDidChangePostCommitCommandsProviders() { ready(); return disposable; },
    });
  });
  function buttons(state = {}) {
    const button = Object.assign(new Action(), { repository: repo, postCommitCommandCenter: repo.commitCommandCenter,
      logger, state: { HEAD: repo.HEAD, ...state } });
    const bar = Object.assign(new Bar(), { repository: repo, state: { HEAD: repo.HEAD, hasRemotes: true } });
    button.onDidChangeOperations();
    bar.updateEnablement();
    bar.onDidChangeOperations();
    return { action: button.button, status: bar.command };
  }
  function remember(enabled) {
    settings.rememberPostCommitCommand = enabled;
    for (const fn of changes) fn({ affectsConfiguration: name => name === 'git.rememberPostCommitCommand' });
  }
  const network = () => calls.filter(c => /^(pull|push|fetch)( |$)/.test(c));
  return { ...work, ...run, repo, center, settings, buttons, remember, storage, pick, network,
    calls, posts, notices, updates, progress, results, refresh: () => repo.updateModelState() };
}

const pull = 'pull --tags origin deploy', push = 'push origin main:deploy';

function counts(h, ahead, behind) {
  assert.deepEqual([h.repo.HEAD.ahead, h.repo.HEAD.behind], [ahead, behind]);
  assert.equal(h.remote('refs/heads/main'), h.base);
  assert(h.repo.operations.isIdle());
  assert(!h.repo.operations.shouldShowProgress());
}

async function ahead(work) {
  const h = await host(work('ahead'), { followTagsWhenSync: true, showPushSuccessNotification: true });
  const { action, status } = h.buttons();
  assert.equal(status.command, 'git.sync');
  assert.equal(status.tooltip, 'Synchronize Changes');
  assert.equal(action.command.command, 'git.commit');
  assert(!action.enabled);
  const first = h.edit('local', 'local tip');
  h.local('tag', '-a', 'release', '-m', 'annotated');
  h.local('tag', 'light');
  await h.refresh();
  counts(h, 1, 0);
  assert.equal(h.buttons().action.command.title, '$(sync) Sync Changes 1$(arrow-up)');
  assert.equal(h.buttons().status.title, '$(sync) 0↓ 1↑');
  assert.equal(h.repo.syncTooltip, 'Push 1 commits to origin/deploy');
  assert.equal(h.buttons({ repositoryHasChangesToCommit: true }).action.command.command, 'git.commit');
  await h.sync(); // modal dismissed
  assert.deepEqual(h.network(), []);
  assert.equal(h.remote(), h.base);
  const [[question, options, yes, remember]] = h.notices;
  assert.equal(question, 'This action will pull and push commits from and to "origin/deploy".');
  assert(options.modal);
  assert.deepEqual([yes, remember], ['OK', "OK, Don't Show Again"]);
  h.pick.warning = remember;
  await h.sync();
  assert.deepEqual(h.updates, [['confirmSync', false, true]]);
  assert.deepEqual(h.network(), [pull, 'push --follow-tags origin main:deploy']);
  assert.equal(h.remote(), first);
  assert.equal(h.remote('refs/tags/release'), h.oid('refs/tags/release'));
  assert.equal(h.remote('refs/tags/light'), '');
  assert.equal(h.notices.length, 2); // _push inside Sync has no separate Push success notification
  assert.deepEqual(h.progress, [{ kind: 'Sync', show: true, blocking: true,
    title: '$(sync~spin) Sync Changes 1$(arrow-up)', status: '' }]);
  counts(h, 0, 0);
  h.edit('local', 'next');
  h.settings.rebaseWhenSync = true;
  h.settings.pullTags = false;
  h.settings.followTagsWhenSync = false;
  await h.refresh();
  await h.sync();
  assert.deepEqual(h.network().slice(2), ['pull -r origin deploy', push]);
  assert.equal(h.remote(), h.oid());
  assert.equal(h.notices.length, 2);
  h.settings.enableStatusBarSync = false;
  assert.equal(h.buttons().status, undefined);
  h.repo.HEAD.ahead = undefined; // legacy/unknown model count
  await h.sync();
  assert.deepEqual(h.network().slice(4), ['pull -r origin deploy', push]);
}

async function incoming(work) {
  const h = await host(work('behind'), { confirmSync: false, fetchOnPull: true, supportCancellation: true });
  const latest = h.upstream('data', 'new remote');
  await h.refresh();
  counts(h, 0, 1);
  assert.equal(h.repo.syncTooltip, 'Pull 1 commits from origin/deploy');
  await h.sync();
  assert.deepEqual(h.network(), ['fetch --all', pull]);
  assert.equal(h.oid(), latest);
  const notification = h.progress.find(p => p.location === 15);
  assert(notification.cancellable && notification.title.includes('Syncing.'));
  counts(h, 0, 0);

  const w = work('readonly');
  w.local('config', 'remote.origin.pushurl', 'no_push');
  const remote = w.upstream('their', 'remote only');
  w.edit('ours', 'local only');
  const ro = await host(w);
  assert(ro.repo.remotes[0].isReadOnly);
  assert.equal(ro.buttons().status.title, '$(sync) 1↓');
  await ro.sync();
  assert.deepEqual(ro.network(), [pull]);
  assert.equal(ro.notices.length, 0);
  assert.equal(ro.oid('HEAD^2'), remote);
  assert.equal(ro.remote(), remote);

  const d = await host(work('diverged'), { autoStash: true });
  const other = d.upstream('their', 'remote');
  const old = d.edit('ours', 'local');
  fs.writeFileSync(path.join(d.root, 'data'), 'uncommitted\n');
  await d.refresh();
  counts(d, 1, 1);
  assert.equal(d.buttons().action.command.title, '$(sync) Sync Changes 1$(arrow-down) 1$(arrow-up)');
  assert.equal(d.repo.syncTooltip, 'Pull 1 and push 1 commits between origin/deploy');
  d.pick.warning = 'OK';
  await d.syncRebase();
  assert.deepEqual(d.network(), ['pull --tags --autostash -r origin deploy', push]);
  assert.notEqual(d.oid(), old);
  assert.equal(d.oid('HEAD^'), other);
  assert.equal(d.remote(), d.oid());
  assert.equal(fs.readFileSync(path.join(d.root, 'data'), 'utf8'), 'uncommitted\n');
  counts(d, 0, 0);
}

async function interruptions(work) {
  const c = await host(work('conflict'), { confirmSync: false });
  const their = c.upstream('data', 'other');
  const ours = c.edit('data', 'local');
  await c.refresh();
  await c.sync();
  assert.deepEqual(c.network(), [pull]);
  assert.equal(c.oid('MERGE_HEAD'), their);
  assert.equal(c.oid(), ours);
  assert.equal(c.remote(), their);
  assert.equal(c.local('ls-files', '-u').split('\n').length, 3);
  assert.equal(c.results.at(-1).error.gitErrorCode, 'Conflict');
  assert(c.notices.at(-1).includes('Show Changes'));

  const r = await host(work('hook'), { confirmSync: false, postCommitCommand: 'sync' });
  const tip = r.upstream('their', 'incoming');
  fs.writeFileSync(path.join(r.origin, 'hooks', 'pre-receive'),
    '#!/bin/sh\necho "fixture declined" >&2\nexit 1\n', { mode: 0o755 });
  r.stage('retain');
  await r.commit();
  assert.deepEqual(r.posts, ['git.sync']);
  assert.deepEqual(r.network(), [pull, push]);
  assert.equal(r.remote(), tip);
  assert.equal(r.oid('HEAD^2'), tip);
  assert.equal(r.local('show', 'HEAD^1:staged'), 'retain');
  assert.deepEqual(r.results.filter(e => e.error).map(e => e.error.gitErrorCode), ['PushRejected']);
  assert.match(r.notices.at(-1)[0], /Try running "Pull" first/);
  counts(r, 2, 0);

  const p = await host(work('cancel'));
  p.stage('kept');
  await p.commit('git.sync');
  assert.deepEqual(p.posts, ['git.sync']);
  assert.equal(p.local('show', 'HEAD:staged'), 'kept');
  assert.equal(p.remote(), p.base);
  assert.deepEqual(p.network(), []);
  counts(p, 1, 0);
  p.settings.supportCancellation = true;
  p.pick.warning = 'OK';
  p.pick.cancel = true; // host cancels before spawning pull
  await p.sync();
  assert.equal(p.results.at(-1).error.message, 'Cancelled');
  assert.deepEqual(p.network(), []);
  assert.equal(p.remote(), p.base);
  p.pick.warning = undefined;
  p.local('branch', '--unset-upstream');
  await p.refresh();
  await p.sync();
  await new Promise(resolve => setImmediate(resolve)); // _sync starts _push without awaiting it
  assert.deepEqual(p.network(), ['push']);
  assert.match(p.notices.at(-1)[0], /publish this branch/);
  assert.equal(p.buttons().status.command, 'git.publish');
}

async function postCommit(work) {
  const w = work('post');
  const settings = { confirmSync: false, rememberPostCommitCommand: true, postCommitCommand: 'push' };
  const h = await host(w, settings);
  const key = 'postCommitCommand:' + w.root;
  const primary = ui => ui.buttons({ repositoryHasChangesToCommit: true }).action.command.arguments[1];
  const secondary = h.buttons().action.secondaryCommands.flat();
  assert.deepEqual(Array.from(secondary, c => [c.command, c.arguments[1]]), [
    ['git.commit', null], ['git.commitAmend', null], ['git.commit', 'git.push'], ['git.commit', 'git.sync'],
  ]);
  assert.equal(primary(h), 'git.push');
  for (const state of [{ isRebaseInProgress: true }, { isMergeInProgress: true }, { HEAD: { commit: w.base } }]) {
    const { action } = h.buttons({ ...state, repositoryHasChangesToCommit: true });
    assert.equal(action.command.arguments[1], null);
    assert.equal(action.secondaryCommands.length, 0);
  }
  h.stage('plain button');
  await h.commit(null);
  assert.equal(h.storage.get(key), null);
  assert.equal(primary(h), null);
  h.stage('ordinary command');
  await h.commit();
  assert.deepEqual(h.posts, []);
  assert.deepEqual(h.network(), []);
  h.stage('combined button');
  await h.commit('git.sync');
  assert.deepEqual(h.posts, ['git.sync']);
  assert.deepEqual(h.network(), [pull, push]);
  assert.equal(h.remote(), h.oid());
  assert.equal(h.storage.get(key), 'git.sync');
  assert.equal(h.progress.findLast(p => p.kind === 'PostCommitCommand').title, '$(sync~spin) Commit & Sync');
  const other = await host(work('other'), { ...settings }, h.storage);
  assert.equal(primary(other), 'git.push');

  const again = await host(w, settings, h.storage);
  assert.equal(primary(again), 'git.sync');
  again.stage('remembered command');
  await again.commitStaged();
  assert.deepEqual(again.posts, ['git.sync']);
  assert.deepEqual(again.network(), [pull, push]);
  again.remember(false);
  assert(!again.storage.has(key));
  assert.equal(primary(again), 'git.push');
  again.stage('fallback');
  await again.commit();
  assert.deepEqual(again.posts, ['git.sync', 'git.push']);
  assert.deepEqual(again.network(), [pull, push, push]);
  assert.equal(again.remote(), again.oid());
  again.stage('one-off');
  await again.commit('git.sync');
  assert.deepEqual(again.posts, ['git.sync', 'git.push', 'git.sync']);
  assert(!again.storage.has(key));
  assert.equal(primary(again), 'git.push');
  // The pinned extension sets the selection before the actual commit. If
  // Git rejects that commit no post-command runs, but the selection remains.
  again.remember(true);
  const before = again.oid();
  await again.commit('git.sync'); // empty index
  assert.equal(again.oid(), before);
  assert.equal(again.results.at(-1).operation.kind, 'Commit');
  assert(again.results.at(-1).error);
  assert.deepEqual(again.posts, ['git.sync', 'git.push', 'git.sync']);
  assert.equal(primary(again), 'git.sync');
  again.settings.confirmSync = true;
  again.stage('amended');
  await again.commitAmend(null); // handler ignores its extra null argument
  assert.notEqual(again.oid(), before);
  assert.equal(again.remote(), before);
  assert.deepEqual(again.posts, ['git.sync', 'git.push', 'git.sync', 'git.sync']);
  assert.match(again.notices.at(-1)[0], /will pull and push commits/);
}

// Pin two differences from the issue's stricter stop-on-cancel requirement.
// Both run only against scratch remotes owned by this process.
async function skippedPull(work) {
  const h = await host(work('skipped'), { confirmSync: false });
  const other = h.upstream('file', 'same patch');
  h.edit('file', 'same patch');
  h.local('commit', '-q', '--amend', '-m', 'different commit');
  await h.refresh();
  h.pick.warning = "Don't Pull";
  await h.sync();
  assert(h.notices[0].includes("Don't Pull"));
  assert.deepEqual(h.network(), [push]);
  assert.equal(h.results.at(-1).error.gitErrorCode, 'PushRejected');
  assert.equal(h.remote(), other);
  const t = await host(work('conflicting-tag'), { confirmSync: false });
  const local = t.edit('data', 'new');
  t.local('tag', 'clash', local);
  t.tagBase('clash');
  await t.refresh();
  await t.sync(); // dismiss the tag-replacement dialog
  assert(t.notices[0].includes('Replace Local Tag(s)'));
  assert.deepEqual(t.network(), [pull, push]);
  assert.equal(t.remote(), local);
  assert.equal(t.remote('refs/tags/clash'), t.base);
  assert.equal(t.oid('refs/tags/clash'), local);
}

async function main() {
  manifest();
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'alula-sync-'));
  try {
    const work = setup(tmp);
    await ahead(work);
    await incoming(work);
    await interruptions(work);
    await postCommit(work);
    await skippedPull(work);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 3 });
  }
}
main().then(() => {
  console.log('PASS pinned sync, rebase, ordering, progress, follow-tags, conflicts, cancellation, rejection and post-commit memory');
}, error => {
  console.error(error);
  process.exitCode = 1;
});
