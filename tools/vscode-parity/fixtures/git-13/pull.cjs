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
const ids = ['git.pull', 'git.pullRebase', 'git.pullFrom', 'git.pullRef'];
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
    extract(source('util'), 'assign', 'dispose', 'done'),
    extract(source('decorators'), 'decorate', '_throttle', 'throttle'),
    extract(source('api/git.constants'), 'GitErrorCodes', 'RefType', 'Status'),
    extract(source('operation'), 'OperationKind', 'Operation'),
    extract(cli, 'REFS_FORMAT', 'parseRefs', 'GitError', 'getGitErrorCode', 'sanitizePath'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'getRefs', 'getBranch', 'fetch', 'fetchTags',
      'pull', 'createStash', 'popStash', 'popOrApplyStash', 'checkout'), '}',
    extract(repo, 'RepositoryState', 'timeout'),
    'class Repository {', methods(repo, 'Repository', 'getBranch', 'getRefs', 'fetchAll', '_fetch', 'run', 'retryRun',
      'pullWithRebase', 'pull', 'pullFrom', '_pullAndHandleTagConflict', 'checkIfMaybeRebased', 'maybeAutoStash',
      'handleTagConflict', 'fastForwardBranch', 'checkout'), '}',
    extract(center, 'RefItem', 'BranchItem', 'CheckoutItem', 'CheckoutRemoteHeadItem'),
    'class Center {', methods(center, 'CommandCenter', 'pull', 'pullFrom', 'pullRef', 'pullRebase',
      'pickRef', 'createCommand', 'showErrorNotification', 'checkout', '_checkout', 'checkout2'), '}',
    '({ Git, Backend, Repository, RepositoryState, Center, CheckoutItem, CheckoutRemoteHeadItem, Status })',
  ].join('\n');
  return new vm.Script(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText);
}
const script = compile();

function manifest() {
  for (const id of ids) {
    const graph = id === 'git.pullRef';
    assert.equal(commands.find(c => c.command === id).enablement, graph
      ? '!operationInProgress && scmCurrentHistoryItemRefInFilter && scmCurrentHistoryItemRefHasRemote'
      : '!operationInProgress');
    assert.equal(menus.commandPalette.find(c => c.command === id).when, graph
      ? 'false' : 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0');
  }
  for (const name of ['scm/title', 'scm/repository']) {
    assert(menus[name].some(m => m.command === 'git.pull' && m.when === 'scmProvider == git'));
    assert(menus[name].some(m => m.submenu === 'git.pullpush' && m.when === 'scmProvider == git'));
  }
  assert.deepEqual(menus['git.pullpush'].filter(m => m.group.startsWith('2_pull')).map(m => m.command), ids.slice(0, 3));
  assert(menus['scm/history/title'].some(m => m.command === 'git.pullRef' && m.group === 'navigation@901'));
  for (const key of ['pullBeforeCheckout', 'fetchOnPull', 'autoStash', 'pullTags', 'replaceTagsWhenPull', 'pruneOnFetch']) {
    const item = props['git.' + key];
    assert.deepEqual([item.scope, item.default], ['resource', key === 'pullTags']);
  }
  assert.equal(props['git.ignoreRebaseWarning'].default, false);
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
  const seed = path.join(tmp, 'seed'), template = path.join(tmp, 'template');
  const origin = path.join(tmp, '远端 😀.git');
  const file = 'file.txt';
  git(tmp, 'init', '-q', '-b', 'main', seed);
  const commit = (root, name, text) => {
    fs.writeFileSync(path.join(root, name), text + '\n');
    git(root, 'add', '--', name);
    git(root, 'commit', '-qm', text);
    return git(root, 'rev-parse', 'HEAD');
  };
  const base = commit(seed, file, 'base');
  git(seed, 'branch', 'topic/one');
  git(tmp, 'clone', '-q', '--bare', '--no-hardlinks', seed, origin);
  git(tmp, 'clone', '-q', '--no-hardlinks', origin, template);
  git(template, 'config', 'pull.rebase', 'false');
  const tip = commit(seed, file, 'remote edit');
  git(seed, 'push', '-q', origin, 'HEAD:main', 'HEAD:topic/one');
  const other = commit(seed, 'other.txt', 'other');
  git(seed, 'push', '-q', origin, 'HEAD:unused');
  function work(name) {
    const root = path.join(tmp, name);
    fs.cpSync(template, root, { recursive: true });
    const local = (...args) => git(root, ...args);
    return { root, local, file: path.join(root, file), origin, run: args => run(root, args),
      commit: (name, text) => commit(root, name, text), oid: (name = 'HEAD') => local('rev-parse', name) };
  }
  return { work, base, tip, other, tag: (name, id) => git(origin, 'tag', name, id) };
}

async function host(work, settings = {}) {
  const { root, origin, run } = work;
  const calls = [], prompts = [], updates = [], results = [], registry = new Map();
  const pick = {};
  const noop = () => {};
  const logger = { trace: noop, warn: noop, info: noop, error: noop };
  const types = script.runInNewContext({
    isWindows: process.platform === 'win32', isMacintosh: process.platform === 'darwin',
    command: (id, options) => (_, key) => { registry.set(id, { key, options }); },
    process: { env: {} }, console: logger, setTimeout, commands: { executeCommand: noop },
    Uri: { file: fsPath => ({ fsPath }) }, CancellationError: class extends Error {},
    getCommitShortHash: (_, id) => id.slice(0, 7),
    l10n: { t: (text, ...args) => text.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
    workspace: { getConfiguration(section, uri) {
      assert.equal(section, 'git');
      if (uri) assert.equal(uri.fsPath, root);
      return {
        get: (name, fallback) => settings[name] ?? props['git.' + name]?.default ?? fallback,
        update(name, value, global) { updates.push([name, value, global]); settings[name] = value; },
      };
    } },
    window: {
      showQuickPick(items, { placeHolder }) {
        prompts.push([placeHolder, ...Array.from(items, i => i.label)]);
        return items.find(i => i.label === pick.remote);
      },
      createQuickPick() {
        return {
          show() { assert(this.busy && !this.sortByLabel); },
          dispose: noop,
          onDidHide(fn) {
            prompts.push([this.placeholder, ...Array.from(this.items, i => i.refName)]);
            if (!pick.branch) fn();
            return { dispose: noop };
          },
          onDidAccept(fn) {
            this.activeItems = this.items.filter(i => i.refName === pick.branch);
            if (pick.branch) fn();
            return { dispose: noop };
          },
        };
      },
      showWarningMessage(text, ...options) {
        prompts.push([text, ...options.map(item => item.title ?? item)]);
        return options.find(o => o.title === pick.warning);
      },
      showErrorMessage(text, options, ...actions) {
        prompts.push([text, options.modal, ...actions]);
        return actions.find(o => o === pick.error);
      },
    },
    cp: { spawn(_, args, options) {
      assert.equal(options.cwd, root);
      calls.push(args.join(' '));
      return run(Array.from(args));
    } },
    exec: child => child,
  }, { contextCodeGeneration: { strings: false, wasm: false } });
  const { Git, Backend, Repository, RepositoryState, Center, Status } = types;
  const git = Object.assign(new Git(), { path: 'fixture', env: {}, commandsToLog: [], userAgent: 'test', log: noop,
    compareGitVersionTo: v => pick.legacy && v === '2.27.0' ? -1 : 1 });
  const backend = Object.assign(new Backend(), { git, _git: git, root, repositoryRoot: root, logger });
  const repo = Object.assign(new Repository(), {
    state: RepositoryState.Idle, repository: backend, root, HEAD: await backend.getBranch('main'),
    remotes: [{ name: 'origin', fetchUrl: origin }], indexGroup: { resourceStates: [] }, workingTreeGroup: { resourceStates: [] },
    historyProvider: { currentHistoryItemRemoteRef: { id: 'refs/remotes/origin/main' } },
    _operations: { start: noop, end: noop }, _onRunOperation: { fire: noop },
    _onDidRunOperation: { fire: e => results.push(e) }, optimisticUpdateEnabled: () => false, updateModelState: noop,
  });
  const center = Object.assign(new Center(), {
    logger, model: { getRepository: item => item === repo ? item : undefined }, telemetryReporter: { sendTelemetryEvent: noop },
  });
  const execute = {};
  for (const id of ids) {
    const { key, options } = registry.get(id);
    assert(options.repository);
    const dispatch = center.createCommand(id, key, center[key], options);
    execute[key] = ref => dispatch(repo, ref);
  }
  const writes = () => calls.filter(c => /^(pull|fetch|stash|checkout) /.test(c) || c === 'pull');
  const error = () => results.filter(e => e.operation.kind === 'Pull').at(-1)?.error;
  return { ...work, ...execute, repo, center, calls, prompts, updates, pick, writes, error, types, Status };
}

async function selection({ work, base, tip, other }) {
  const w = work('picker');
  w.local('branch', '--unset-upstream');
  const h = await host(w);
  const [origin] = h.repo.remotes;
  h.repo.remotes = [];
  await h.pull();
  await h.pullRebase();
  await h.pullFrom();
  h.repo.historyProvider.currentHistoryItemRemoteRef = undefined;
  await h.pullRef();
  assert.equal(h.prompts.length, 3);
  assert(h.prompts.every(p => p[0] === 'Your repository has no remotes configured to pull from.'));
  assert.deepEqual(h.writes(), []);
  h.repo.remotes = [origin];
  await h.pull();
  assert.deepEqual(h.writes(), ['pull --tags']);
  assert.match(h.error().stderr, /no tracking information/i);
  assert.equal(h.oid(), base);
  h.calls.length = 0;
  await h.pullFrom(); // single remote: cancel branch
  assert.equal(h.prompts.at(-1)[0], 'Pick a branch to pull from');
  assert(h.prompts.at(-1).includes('origin/topic/one'));
  h.repo.remotes = [{ name: 'without-url' }, origin, { name: 'second', fetchUrl: h.origin }];
  await h.pullFrom(); // cancel remote
  assert.deepEqual(h.prompts.at(-1), ['Pick a remote to pull the branch from', 'origin', 'second']);
  assert.deepEqual(h.writes(), []);
  Object.assign(h.pick, { remote: 'origin', branch: 'origin/topic/one' });
  await h.pullFrom();
  assert.deepEqual(h.writes(), ['pull --tags origin topic/one']);
  assert.equal(h.oid(), tip);
  assert.equal(h.local('for-each-ref', '--format=%(upstream)', 'refs/heads/main'), '');

  const g = await host(work('graph'), { fetchOnPull: true, pruneOnFetch: true, pullTags: false });
  await g.pullRef();
  assert.deepEqual(g.writes(), ['fetch --all --prune', 'pull origin main']);
  assert.equal(g.oid('origin/unused'), other);
  assert.equal(g.oid(), tip);
  assert(g.calls.indexOf('fetch --all --prune') < g.calls.indexOf('log --oneline --cherry main...main@{upstream} --'));
  await g.pullRef('refs/remotes/origin/topic/one');
  assert.equal(g.writes().at(-1), 'pull origin topic/one');
}

async function divergence({ work, tip }) {
  for (const rebase of [false, true]) {
    const h = await host(work(rebase ? 'rebase' : 'merge'));
    const ours = h.commit('local.txt', 'local');
    await (rebase ? h.pullRebase() : h.pull());
    assert.deepEqual(h.writes(), [rebase ? 'pull --tags -r origin main' : 'pull --tags origin main']);
    assert.equal(h.local('show', '-s', '--format=%P'), rebase ? tip : ours + ' ' + tip);
    assert.equal(h.local('show', 'HEAD:local.txt'), 'local');
    const c = await host(work(rebase ? 'rebase-conflict' : 'merge-conflict'));
    const head = c.commit('file.txt', 'conflicting change');
    await (rebase ? c.pullRebase() : c.pull());
    assert.equal(c.error().gitErrorCode, 'Conflict');
    assert(c.prompts.at(-1).includes('Show Changes'));
    assert(c.local('ls-files', '-u').includes('file.txt'));
    assert.equal(c.oid(rebase ? 'REBASE_HEAD' : 'MERGE_HEAD'), rebase ? head : tip);
    c.local(rebase ? 'rebase' : 'merge', '--abort');
    assert.equal(c.oid(), head);
  }

  const w = work('rebased');
  w.commit('file.txt', 'remote edit');
  w.local('commit', '--amend', '-qm', 'same patch, different commit');
  const h = await host(w, { fetchOnPull: true });
  h.pick.warning = "Don't Pull";
  const head = h.oid();
  await h.pull();
  assert.deepEqual(h.prompts.at(-1).slice(1), ['Always Pull', 'Pull', "Don't Pull"]);
  assert.deepEqual(h.writes(), ['fetch --all']);
  assert.equal(h.oid(), head);
  assert.equal(h.oid('origin/main'), tip);
  h.pick.warning = 'Always Pull';
  await h.pull();
  assert.deepEqual(h.updates, [['ignoreRebaseWarning', true, true]]);
  assert.equal(h.oid('HEAD^2'), tip);
}

async function dirty({ work, base, tip }) {
  const h = await host(work('dirty'));
  const text = '\ufeff本地 😀\r\n';
  fs.writeFileSync(h.file, text);
  await h.pull();
  assert.equal(h.error().gitErrorCode, 'DirtyWorkTree');
  assert.equal(h.oid(), base);
  assert.equal(fs.readFileSync(h.file, 'utf8'), text);
  assert.equal(h.oid('origin/main'), tip);

  const a = await host(work('autostash'), { autoStash: true });
  fs.writeFileSync(a.file, text);
  await a.pull();
  assert.deepEqual(a.writes(), ['pull --tags --autostash origin main']);
  // Git exits zero after a successful fast-forward with failed stash restore.
  assert.equal(a.error(), null);
  assert.equal(a.oid(), tip);
  assert(a.local('ls-files', '-u').includes('file.txt'));
  assert.equal(a.local('show', 'refs/stash:file.txt'), text.trimEnd());
  assert(!fs.existsSync(path.join(a.root, '.git/MERGE_HEAD')));

  // Exercise the pre-2.27 branch by substituting version comparison, while
  // running the resulting stash, failed pull and pop against local Git.
  const b = await host(work('offline'), { autoStash: true });
  b.pick.legacy = true;
  b.local('remote', 'set-url', 'origin', path.join(b.root, 'missing.git'));
  fs.writeFileSync(b.file, 'index\n');
  b.local('add', 'file.txt');
  fs.writeFileSync(b.file, text);
  fs.writeFileSync(path.join(b.root, 'extra'), 'untracked');
  b.repo.indexGroup.resourceStates = [{ type: b.Status.INDEX_MODIFIED }];
  await b.pull();
  assert.equal(b.error().gitErrorCode, 'RemoteConnectionError');
  assert.deepEqual(b.writes(), ['stash push -u', 'pull --tags origin main', 'stash pop --index']);
  assert.equal(b.oid(), base);
  assert.equal(b.local('show', ':file.txt'), 'index');
  assert.equal(fs.readFileSync(b.file, 'utf8'), text);
  assert.equal(fs.readFileSync(path.join(b.root, 'extra'), 'utf8'), 'untracked');
  assert.equal(b.local('stash', 'list'), '');
}

async function checkout({ work, base, tip }) {
  const h = await host(work('before-checkout'), { pullBeforeCheckout: true });
  h.local('branch', '--track', 'local', 'origin/topic/one');
  await h.center.checkout(h.repo, 'local'); // explicit treeish bypasses the setting
  assert.deepEqual(h.writes(), ['checkout -q local']);
  assert.equal(h.oid(), base);
  h.local('checkout', '-q', 'main');
  const branch = { name: 'local', commit: base };
  const item = new h.types.CheckoutItem(branch, 7);
  await item.run(h.repo, { detached: true });
  assert.equal(h.writes().at(-1), 'checkout -q --detach ' + base);
  h.repo.findTrackingBranches = async () => [branch];
  await new h.types.CheckoutRemoteHeadItem({ name: 'origin/topic/one' }, 7).run(h.repo);
  assert.equal(h.oid(), base);
  h.local('checkout', '-q', 'main');
  const id = 'refs/heads/local';
  await h.center.checkout2(h.repo, { references: [{ id, name: 'local' }] }, id);
  assert.deepEqual(h.writes().slice(-2), ['fetch origin topic/one:local', 'checkout -q local']);
  assert.equal(h.oid(), tip);
  const ahead = h.commit('local.txt', 'ahead');
  h.local('checkout', '-q', 'main');
  await item.run(h.repo);
  assert.deepEqual(h.writes().slice(-2), ['fetch origin topic/one:local', 'checkout -q local']);
  assert.equal(h.oid(), ahead); // non-fast-forward rejected, checkout still runs
}

async function tags({ work, tag, tip, base, other }) {
  tag('v1', tip);
  tag('v2', tip);
  tag('unrelated', other);
  const h = await host(work('tags'));
  for (const name of ['v1', 'v2']) h.local('tag', name, base);
  await h.pull();
  const retry = 'pull --tags origin main';
  assert.deepEqual(h.writes(), [retry]);
  assert.deepEqual(h.prompts.at(-1).slice(1), [true, 'Replace Local Tag(s)', 'Always Replace Local Tag(s)']);
  assert.equal(h.oid('v1'), base);
  assert.equal(h.oid('origin/main'), tip);
  assert.equal(h.oid(), base);
  assert.equal(h.error(), null); // declining replacement consumes the error
  h.pick.error = 'Always Replace Local Tag(s)';
  await h.pull();
  const force = 'fetch origin refs/tags/v1:refs/tags/v1 refs/tags/v2:refs/tags/v2 --force';
  assert.deepEqual(h.writes(), [retry, retry, force, retry]);
  assert.deepEqual(h.updates, [['replaceTagsWhenPull', true, true]]);
  assert.deepEqual(['v1', 'v2', 'HEAD', 'unrelated'].map(name => h.oid(name)), [tip, tip, tip, other]);
  const before = h.prompts.length;
  h.local('tag', '-f', 'v1', base);
  await h.pull();
  assert.equal(h.prompts.length, before);
  assert.equal(h.oid('v1'), tip);
  const s = await host(work('no-tags'), { pullTags: false });
  await s.pull();
  assert.deepEqual(s.writes(), ['pull origin main']);
  assert.equal(s.oid(), tip);
  assert.equal(s.local('for-each-ref', 'refs/tags/unrelated'), '');
  // No --no-tags is injected either: the remote's tagOpt remains effective.
  s.local('config', 'remote.origin.tagOpt', '--tags');
  await s.pull();
  assert.equal(s.oid('unrelated'), other);
}

async function main() {
  manifest();
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'alula-pull-'));
  try {
    const fixture = setup(tmp);
    await selection(fixture);
    await divergence(fixture);
    await dirty(fixture);
    await checkout(fixture);
    await tags(fixture);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 3 });
  }
}
main().then(() => {
  console.log('PASS pinned pull, pickers, graph, merge/rebase, conflicts, autostash, offline, checkout, tag replacement');
}, error => {
  console.error(error);
  process.exitCode = 1;
});
