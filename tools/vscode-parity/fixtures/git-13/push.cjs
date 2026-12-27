// Pinned Git extension commands, Repository and Git methods. Only the UI,
// model snapshots and process adapter are substitutes. Git runs locally.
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
const ids = ['git.push', 'git.pushTo', 'git.pushRef', 'git.pushTags', 'git.pushWithTags'];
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
    extract(source('util'), 'assign', 'filterEvent', 'done'),
    extract(source('decorators'), 'decorate', '_throttle', 'throttle'),
    extract(source('api/git.constants'), 'GitErrorCodes', 'RefType', 'ForcePushMode'),
    extract(source('operation'), 'OperationKind', 'Operation'),
    extract(cli, 'GitConfigParser', 'parseGitRemotes', 'GitError', 'getGitErrorCode', 'sanitizePath'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'getBranch', 'push', 'getRemotes', 'getRemotesFS', 'getRemotesGit'), '}',
    extract(repo, 'RepositoryState', 'timeout'),
    'class Repository { listen() {', statements[listener].getText(), statements[listener + 1].getText(), '}',
    methods(repo, 'Repository', 'run', 'retryRun', 'push', 'pushFollowTags', 'pushTags', 'pushTo', '_push'), '}',
    extract(center, 'PushType', 'AddRemoteItem'),
    'class Center {', methods(center, 'CommandCenter', '_push', 'push', 'pushFollowTags', 'pushTags', 'pushTo',
      'pushRef', 'createCommand', 'showErrorNotification'), '}',
    '({ Git, Backend, Repository, RepositoryState, Center })',
  ].join('\n');
  return new vm.Script(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText);
}

function manifest() {
  for (const id of ids) {
    const graph = id === 'git.pushRef';
    assert.equal(commands.find(c => c.command === id).enablement, graph
      ? '!operationInProgress && scmCurrentHistoryItemRefInFilter && scmCurrentHistoryItemRefHasRemote'
      : '!operationInProgress');
    assert.equal(menus.commandPalette.find(c => c.command === id).when, graph
      ? 'false' : 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0');
  }
  for (const name of ['scm/title', 'scm/repository']) {
    assert(menus[name].some(m => m.command === 'git.push' && m.when === 'scmProvider == git'));
    for (const submenu of ['git.pullpush', 'git.tags']) assert(menus[name].some(m => m.submenu === submenu));
  }
  assert(menus['scm/history/title'].some(m => m.command === 'git.pushRef' && m.group === 'navigation@902' &&
    m.when === 'scmProvider == git && scmCurrentHistoryItemRefHasRemote'));
  assert(menus['git.pullpush'].some(m => m.command === 'git.push' && m.group === '3_push@1'));
  assert(menus['git.pullpush'].some(m => m.command === 'git.pushTo' && m.group === '3_push@3'));
  assert(menus['git.tags'].some(m => m.command === 'git.pushTags' && m.group === '2_tags@1'));
  assert.equal(Object.values(menus).flat().filter(m => m.command === 'git.pushWithTags').length, 1);
  assert.equal(props['git.showPushSuccessNotification'].default, false);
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
    local('remote', 'add', name, dir);
    const read = ref => git(dir, 'for-each-ref', '--format=%(objectname)', ref);
    return { dir, read, branch: ref => read('refs/heads/' + ref), tag: ref => read('refs/tags/' + ref),
      competing: () => git(dir, 'commit-tree', base + '^{tree}', '-p', base, '-m', 'competing'),
      update: (ref, value) => git(dir, 'update-ref', 'refs/heads/' + ref, value) };
  }
  const left = bare('origin'), right = bare('backup');
  left.update('deploy/stable', base);
  local('fetch', '-q', '--all');
  local('branch', '--set-upstream-to=origin/deploy/stable', 'main');
  const commit = (text, parent = 'HEAD') => local('commit-tree', base + '^{tree}', '-p', parent, '-m', text);
  const advance = text => {
    const tip = commit(text);
    local('update-ref', 'refs/heads/main', tip);
    return tip;
  };
  fs.writeFileSync(file, 'index\n');
  local('add', '--all');
  fs.writeFileSync(file, '\ufeff本地 😀\r\n');
  const extra = path.join(root, 'untracked');
  fs.writeFileSync(extra, 'extra');
  const snapshot = () => JSON.stringify([local('ls-files', '--stage', '-z'), fs.readFileSync(file), fs.readFileSync(extra)]);
  return { root, local, left, right, base, commit, advance, snapshot, run: args => run(root, args) };
}

async function host({ root, run }) {
  const registry = new Map(), state = new Map(), settings = {};
  const calls = [], results = [], success = [], warnings = [], errors = [], choices = [], events = [];
  const pick = {}, noop = () => {};
  const logger = { trace: noop, warn: noop, info: noop, error: noop };
  const { Git, Backend, Repository, RepositoryState, Center } = compile().runInNewContext({
    isWindows: process.platform === 'win32', isMacintosh: process.platform === 'darwin',
    fs: { readFile: fs.promises.readFile }, path, command: (id, options) => (_, key) => { registry.set(id, { key, options }); },
    ApiRepository: class { constructor(repo) { this.state = repo; } },
    process: { env: {} }, console: logger, setTimeout, commands: { executeCommand: noop },
    Uri: { file: fsPath => ({ fsPath }) }, CancellationError: class extends Error {},
    l10n: { t: (text, ...args) => text.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
    workspace: { getConfiguration(section) {
      assert.equal(section, 'git');
      return { get: name => settings[name] ?? props['git.' + name]?.default };
    } },
    window: {
      showQuickPick(items, { placeHolder }) {
        choices.push({ placeHolder, items: Array.from(items, i => [i.label, i.description]) });
        return items.find(i => i.label === pick.remote);
      },
      showInformationMessage(text) { success.push(text); },
      showWarningMessage(text, ...args) { warnings.push([text, ...args]); return pick.warning; },
      showErrorMessage(text, ...args) { errors.push([text, ...args]); },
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
  const git = Object.assign(new Git(), { path: 'fixture', env: {}, commandsToLog: [], userAgent: 'test',
    log: noop, compareGitVersionTo: () => 1 });
  const backend = Object.assign(new Backend(), { git, _git: git, root, repositoryRoot: root, logger,
    dotGit: { path: path.join(root, '.git') } });
  const listeners = [];
  const repo = Object.assign(new Repository(), {
    state: RepositoryState.Idle, repository: backend, root,
    remotes: await backend.getRemotes(), disposables: [], pushErrorHandlerRegistry: { getPushErrorHandlers: () => [] },
    onDidRunOperation: fn => listeners.push(fn),
    _operations: { start: noop, end: noop }, _onRunOperation: { fire: noop },
    _onDidRunOperation: { fire(e) {
      results.push(e);
      for (const listener of listeners) listener(e);
    } },
    optimisticUpdateEnabled: () => false,
    async updateModelState() { this.HEAD = await backend.getBranch('main'); },
  });
  repo.listen();
  const center = Object.assign(new Center(), {
    logger, model: { getRepository: item => item === repo ? item : undefined },
    telemetryReporter: { sendTelemetryEvent: noop }, addRemote: () => { events.push('add'); },
    publish: () => events.push('publish'),
    globalState: { get: (key, fallback) => state.get(key) ?? fallback, update: (key, value) => state.set(key, value) },
  });
  const execute = {};
  for (const id of ids) {
    const { key, options } = registry.get(id);
    assert(options.repository);
    const dispatch = center.createCommand(id, key, center[key], options);
    execute[key] = (...args) => dispatch(repo, ...args);
  }
  return { ...execute, repo, calls, results, success, warnings, errors, choices, events, pick, state, settings };
}

async function exercise(tmp) {
  const fixture = setup(tmp);
  const { local, left, right, base, advance, commit, snapshot } = fixture;
  const start = snapshot();
  const h = await host(fixture);
  const { repo, calls, pick, warnings, choices, success, results } = h;
  const remotes = repo.remotes;
  assert.deepEqual(Array.from(remotes, r => r.name), ['origin', 'backup']);
  repo.remotes = [];
  pick.warning = 'Add Remote';
  await h.push();
  assert.deepEqual(h.events, ['add']);
  assert.deepEqual(warnings.at(-1), ['Your repository has no remotes configured to push to.', 'Add Remote']);
  repo.remotes = remotes;
  pick.warning = undefined;
  await h.push();
  assert.match(warnings.at(-1)[0], /check out a branch/);
  assert.equal(calls.length, 0);

  const first = advance('first');
  await repo.updateModelState();
  assert.equal(repo.HEAD.ahead, 1);
  await h.push();
  assert.deepEqual(calls, ['push origin main:deploy/stable']);
  assert.equal(left.branch('deploy/stable'), first);
  assert.equal(left.branch('main'), base);
  assert.equal(repo.HEAD.ahead, 0);
  assert.equal(success.length, 0);
  h.settings.showPushSuccessNotification = true;
  const second = advance('second');
  await repo.updateModelState();
  await h.pushRef('refs/remotes/backup/main'); // argument ignored by this graph command
  assert.equal(calls.at(-1), 'push origin main:deploy/stable');
  assert.equal(left.branch('deploy/stable'), second);
  assert.equal(right.branch('main'), base);
  assert.deepEqual(success, ['Successfully pushed.']);

  repo.remotes = [...remotes, { name: 'missing' }];
  await h.pushTo();
  assert.equal(calls.length, 2);
  assert.equal(choices.at(-1).placeHolder, 'Pick a remote to publish the branch "main" to:');
  assert.deepEqual(choices.at(-1).items, [
    ['origin', left.dir], ['backup', right.dir], ['$(plus) Add a new remote...', ''],
  ]);
  repo.remotes = remotes;
  pick.remote = 'backup';
  await h.pushTo();
  assert.equal(calls.at(-1), 'push backup main');
  assert.equal(right.branch('main'), second);
  assert.equal(repo.HEAD.upstream.remote, 'origin');
  await h.pushTo('backup', 'main:topic/one', true);
  assert.equal(calls.at(-1), 'push -u backup main:topic/one');
  assert.equal(right.branch('topic/one'), second);
  assert.equal(repo.HEAD.upstream.name, 'topic/one');

  // Reachable annotated, reachable lightweight and unreachable annotated.
  local('branch', '--set-upstream-to=origin/main', 'main');
  local('config', 'branch.main.pushRemote', 'backup');
  const third = advance('third');
  local('tag', '-a', 'release', '-m', 'release');
  local('tag', 'light');
  local('tag', '-a', 'outside', '-m', 'outside', commit('not an ancestor', base));
  await repo.updateModelState();
  await h.pushFollowTags();
  assert.equal(calls.at(-1), 'push --follow-tags');
  assert.equal(right.branch('main'), third);
  assert.equal(right.tag('release'), local('rev-parse', 'refs/tags/release'));
  assert.equal(right.tag('light'), '');
  assert.equal(right.tag('outside'), '');
  assert.equal(left.tag('release'), '');

  // At this revision PushTags falls through to the PushTo picker after
  // pushing tags. Cancelling cannot undo the first command.
  const fourth = advance('fourth');
  await repo.updateModelState();
  const count = choices.length, old = success.length;
  pick.remote = undefined;
  await h.pushTags();
  assert.equal(choices.length, count + 1);
  assert.equal(success.length, old + 1);
  assert.equal(calls.at(-1), 'push --tags');
  assert.equal(right.tag('light'), third);
  assert.equal(right.tag('outside'), local('rev-parse', 'refs/tags/outside'));
  assert.equal(right.branch('main'), third);
  pick.remote = 'backup';
  await h.pushTags();
  assert.deepEqual(calls.slice(-2), ['push --tags', 'push backup main']);
  assert.equal(right.branch('main'), fourth);
  assert.equal(success.length, old + 3);
  assert.equal(left.branch('main'), base);

  // Real no-upstream error. Only the publish hand-off is stubbed.
  local('config', '--unset', 'branch.main.pushRemote');
  local('branch', '--unset-upstream');
  await repo.updateModelState();
  const n = success.length;
  await h.push();
  assert.equal(calls.at(-1), 'push');
  assert.equal(results.at(-1).error.gitErrorCode, 'NoUpstreamBranch');
  const [message, opts, yes, always] = warnings.at(-1);
  assert(message.includes('has no remote branch') && opts.modal);
  assert.deepEqual([yes, always], ['OK', "OK, Don't Ask Again"]);
  assert.deepEqual(h.events, ['add']);
  pick.warning = always;
  await h.push();
  assert.equal(h.state.get('confirmBranchPublish'), false);
  assert.deepEqual(h.events, ['add', 'publish']);
  assert.equal(left.branch('main'), base);

  local('branch', '--set-upstream-to=origin/main', 'main');
  const competing = left.competing();
  left.update('main', competing);
  await repo.updateModelState();
  const ahead = repo.HEAD.ahead;
  assert(ahead > 0);
  await h.push();
  assert.equal(results.at(-1).error.gitErrorCode, 'PushRejected');
  assert.equal(left.branch('main'), competing);
  assert.equal(repo.HEAD.ahead, ahead);

  fs.writeFileSync(path.join(right.dir, 'hooks', 'pre-receive'), '#!/bin/sh\necho "fixture declines" >&2\nexit 1\n', { mode: 0o755 });
  advance('blocked');
  await h.pushTo('backup', 'main');
  const failure = results.at(-1).error;
  assert.equal(failure.gitErrorCode, 'PushRejected');
  assert.match(failure.stderr, /fixture declines/);
  assert.equal(right.branch('main'), fourth);
  assert.equal(h.errors.length, 2);
  assert(h.errors.every(([text]) => text.includes("Can't push refs to remote")));
  assert.equal(success.length, n);
  assert.deepEqual(calls.slice(-2), ['push origin main:main', 'push backup main']);
  assert(results.every(e => e.operation.kind === 'Push' && e.operation.remote && !e.operation.retry));
  assert.equal(snapshot(), start);
}

async function main() {
  manifest();
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'alula-push-'));
  try {
    await exercise(tmp);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 3 });
  }
}
main().then(() => {
  console.log('PASS pinned push, graph, remote selection, refspec, tags, success, no upstream, divergence and hook rejection');
}, error => {
  console.error(error);
  process.exitCode = 1;
});
