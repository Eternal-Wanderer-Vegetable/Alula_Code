// Fault injection uses only this run's temporary repositories and git
// children. No sockets, external credentials, process searches or shared locks.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { spawnSync, spawn } = require('node:child_process');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
assert.equal(fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const ext = path.join(ref, 'extensions/git');
const { configuration, commands } = JSON.parse(fs.readFileSync(path.join(ext, 'package.json'), 'utf8')).contributes;
const props = configuration.properties;
const ids = ['git.fetch', 'git.push', 'git.stageAll'];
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
    extract(source('util'), 'assign', 'dispose', 'toDisposable', 'filterEvent', 'onceEvent', 'done',
      'splitInChunks', 'relativePathWithNoFallback', 'isDescendant', 'normalizePath'),
    extract(source('decorators'), 'decorate', '_throttle', 'throttle'),
    extract(source('api/git.constants'), 'GitErrorCodes', 'RefType', 'Status', 'ForcePushMode'),
    extract(source('operation'), 'OperationKind', 'Operation', 'OperationManager'),
    extract(cli, 'GitConfigParser', 'parseGitRemotes', 'GitError', 'getGitErrorCode', 'sanitizePath',
      'MAX_CLI_LENGTH', 'sanitizeRelativePath', 'cpErrorHandler', 'exec', 'GitStatusParser',
      'REFS_FORMAT', 'REFS_WITH_DETAILS_FORMAT', 'parseRefs'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'stream', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'stream', 'getBranch', 'getRemotes', 'getRemotesFS',
      'getRemotesGit', 'getHEADRef', 'getHEAD', 'getHEADFS', 'revParse', 'getStatus', 'getRefs',
      'fetch', 'push', 'add', 'sanitizeRelativePath'), '}',
    extract(repo, 'RepositoryState', 'ResourceGroupType', 'timeout'),
    'class Repository { listen() {', statements[listener].getText(), statements[listener + 1].getText(), '}',
    methods(repo, 'Repository', 'run', 'retryRun', 'status', 'getRefs', 'HEAD', 'remotes', 'refs',
      'getStatus', 'updateModelState', '_updateModelState', '_updateResourceGroupsState',
      'optimisticUpdateEnabled', 'fetchDefault', 'fetch', '_fetch', 'push', '_push', 'add', 'dispose'), '}',
    extract(center, 'PushType'),
    'class Center {', methods(center, 'CommandCenter', 'fetch', 'push', '_push', 'stageAll',
      'createCommand', 'showErrorNotification'), '}',
    '({ Git, Backend, Repository, RepositoryState, Center, OperationManager })',
  ].join('\n');
  return new vm.Script(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText);
}

const script = compile();
const delay = ms => new Promise(resolve => setTimeout(resolve, ms));
async function waitFor(condition, title) {
  for (let i = 0; i < 400; i++) {
    if (condition()) return;
    await delay(20);
  }
  throw new Error('Timeout: ' + title);
}

class CancellationTokenSource {
  constructor() {
    this.listeners = new Set();
    this.token = {
      isCancellationRequested: false,
      onCancellationRequested: fn => {
        this.listeners.add(fn);
        return { dispose: () => this.listeners.delete(fn) };
      },
    };
  }
  cancel() {
    this.token.isCancellationRequested = true;
    for (const fn of this.listeners) fn();
  }
}

// The hook/filter has a bounded lifetime even if the harness exits early.
// Its ready file is a rendezvous, never a source of a PID to terminate.
function gate() {
  const fs = require('node:fs');
  const path = require('node:path');
  const marker = name => path.join(__dirname, name);
  const deadline = Date.now() + 12000;
  fs.writeFileSync(marker('ready'), 'ready', { flag: 'wx' });
  process.on('exit', () => fs.writeFileSync(marker('finished'), 'finished'));
  const timer = setInterval(() => {
    if (Date.now() >= deadline || fs.existsSync(marker('release'))) {
      clearInterval(timer);
      process.exitCode = 1;
    }
  }, 15);
}

function setup(tmp, scenario) {
  const root = path.join(tmp, 'work'), bare = path.join(tmp, 'origin.git');
  const helper = path.join(tmp, 'gate.cjs');
  fs.writeFileSync(helper, '(' + gate.toString() + ')();');
  const env = {
    PATH: process.env.PATH, HOME: tmp, USERPROFILE: tmp, XDG_CONFIG_HOME: tmp, TMP: tmp, TEMP: tmp,
    GIT_CONFIG_GLOBAL: path.join(tmp, 'empty'), GIT_CONFIG_NOSYSTEM: '1', GIT_TERMINAL_PROMPT: '0',
    GIT_ALLOW_PROTOCOL: 'file', GIT_DEFAULT_HASH: 'sha1', LC_ALL: 'C', GIT_MERGE_AUTOEDIT: 'no',
    GIT_AUTHOR_NAME: 'Fixture', GIT_COMMITTER_NAME: 'Fixture',
    GIT_AUTHOR_EMAIL: 'fixture@example.invalid', GIT_COMMITTER_EMAIL: 'fixture@example.invalid',
  };
  for (const key of ['SYSTEMROOT', 'COMSPEC', 'WINDIR']) if (process.env[key]) env[key] = process.env[key];
  const execPath = spawnSync('git', ['--exec-path'], { env, cwd: tmp, encoding: 'utf8', windowsHide: true });
  assert.equal(execPath.status, 0);
  // Avoid killing only the Windows cmd/git.exe forwarding stub.
  const binary = process.platform === 'win32' ?
    path.resolve(execPath.stdout.trim(), '../../bin/git.exe') : 'git';
  function run(cwd, args) {
    const p = spawnSync(binary, args, { cwd, env, windowsHide: true, timeout: 30000, input: '', encoding: 'utf8' });
    assert(Number.isInteger(p.status));
    return { exitCode: p.status, stdout: p.stdout, stderr: p.stderr };
  }
  function git(cwd, ...args) {
    const result = run(cwd, args);
    assert.equal(result.exitCode, 0, args[0] + ': ' + result.stderr);
    return result.stdout.trimEnd();
  }
  const local = (...args) => git(root, ...args);
  const remote = (...args) => git(bare, ...args);
  const file = path.join(root, 'work.txt');
  const text = '\uFEFF未提交 😀\r\n';
  git(tmp, 'init', '-qb', 'main', root);
  local('config', 'core.autocrlf', 'false');
  fs.writeFileSync(file, 'base\n');
  local('add', '--all');
  local('commit', '-qm', 'base');
  const base = local('rev-parse', 'HEAD');
  git(tmp, 'clone', '-q', '--bare', '--no-hardlinks', root, bare);
  local('remote', 'add', 'origin', bare.split(path.sep).join('/'));
  local('fetch', '-q', 'origin');
  local('branch', '--set-upstream-to=origin/main', 'main');
  const fetching = scenario === 'fetch' || scenario === 'cancel';
  if (fetching || scenario === 'before' || scenario === 'after') {
    const target = fetching ? remote : local;
    const tip = target('commit-tree', 'HEAD^{tree}', '-p', base, '-m', 'next');
    target('update-ref', 'refs/heads/main', tip, base);
  }
  fs.writeFileSync(file, 'index\n');
  local('add', '--', 'work.txt');
  fs.writeFileSync(file, text);
  const index = path.join(root, '.git', 'index');
  const initial = fs.readFileSync(index);
  const command = fetching ? 'fetch' : scenario === 'index' ? 'add' : 'push';
  const hookCommand = '"$FIXTURE_NODE" "$FIXTURE_JS"';
  let hook;
  if (command === 'push') {
    hook = scenario === 'before' ? path.join(root, '.git/hooks/pre-push') : path.join(bare, 'hooks/post-receive');
    fs.writeFileSync(hook, '#!/bin/sh\nexec ' + hookCommand + '\n', { mode: 0o755 });
  } else if (command === 'add') {
    fs.writeFileSync(path.join(root, '.git/info/attributes'), 'work.txt filter=halt\n');
  }
  const owned = new Set(), writes = [];
  const fault = { armed: true };
  function launch(_, args, options) {
    assert.equal(options.cwd, root);
    const argv = Array.from(args);
    assert(['for-each-ref', 'status', 'rev-parse', 'remote', 'fetch', 'push', 'add'].includes(argv[0]));
    const childEnv = { ...options.env };
    assert.equal(childEnv.GIT_ALLOW_PROTOCOL, 'file');
    const guarded = ['fetch', 'push', 'add'].includes(argv[0]);
    if (guarded) {
      const reconciliation = !fault.armed && scenario === 'after';
      assert.equal(argv[0], reconciliation ? 'fetch' : command);
      assert(['fetch', 'fetch origin', 'push origin main:main', 'add -A -- work.txt'].includes(argv.join(' ')));
      writes.push(argv.join(' '));
    }
    const inject = guarded && fault.armed;
    if (inject) {
      assert(!fault.client);
      childEnv.FIXTURE_NODE = process.execPath.split(path.sep).join('/');
      childEnv.FIXTURE_JS = helper.split(path.sep).join('/');
      if (command !== 'push') {
        childEnv.GIT_CONFIG_COUNT = '1';
        childEnv.GIT_CONFIG_KEY_0 = fetching ? 'remote.origin.uploadpack' : 'filter.halt.clean';
        childEnv.GIT_CONFIG_VALUE_0 = hookCommand;
      }
    }
    const child = spawn(binary, argv, { ...options, env: childEnv, windowsHide: true, timeout: 20000 });
    owned.add(child);
    child.once('close', () => owned.delete(child));
    if (inject) fault.client = child;
    return child;
  }
  const release = () => fs.writeFileSync(path.join(tmp, 'release'), '');
  async function finish() {
    release();
    await waitFor(() => !owned.size, 'test Git processes to close');
    if (fs.existsSync(path.join(tmp, 'ready'))) {
      await waitFor(() => fs.existsSync(path.join(tmp, 'finished')), 'fixture hook exit');
    }
  }
  return { tmp, root, file, text, initial, base, index, local, remote, bare, env, launch, writes, fault,
    release, finish, hook, command, scenario };
}

async function open(w) {
  const { root } = w;
  const registry = new Map(), updates = [], results = [], messages = [], progress = [];
  const noop = () => {};
  const logger = { trace: noop, warn: noop, info: noop, error: noop };
  const { Git, Backend, Repository, RepositoryState, Center, OperationManager } = script.runInNewContext({
    isWindows: process.platform === 'win32', isMacintosh: process.platform === 'darwin',
    path, normalize: path.normalize, sep: path.sep, Buffer, cp: { spawn: w.launch }, fs: fs.promises,
    command: (id, options) => (_, key) => { registry.set(id, { key, options }); },
    ApiRepository: class { constructor(repo) { this.state = repo; } },
    Resource: class { constructor(_, group, uri, type) { this.resourceUri = uri; this.type = type; } },
    process: { env: {} }, console: logger, setTimeout, commands: { executeCommand: noop },
    Uri: { file: fsPath => ({ fsPath }) }, CancellationTokenSource,
    CancellationError: class extends Error { constructor() { super('Cancelled'); } },
    l10n: { t: (text, ...args) => text.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
    workspace: { getConfiguration(section) {
      assert.equal(section, 'git');
      return { get: (name, fallback) => name === 'showPushSuccessNotification' ||
        (props['git.' + name]?.default ?? fallback) };
    } },
    window: {
      showInformationMessage(text) { messages.push(text); },
      showWarningMessage(text) { messages.push(text); },
      showErrorMessage(text) { messages.push(text); },
    },
  }, { contextCodeGeneration: { strings: false, wasm: false } });
  const git = Object.assign(new Git(), { path: 'fixture', env: w.env, commandsToLog: [], userAgent: 'test',
    log: noop, compareGitVersionTo: () => 1 });
  const backend = Object.assign(new Backend(), { git, _git: git, root, repositoryRoot: root, logger,
    dotGit: { path: path.join(root, '.git') }, getSubmodules: () => [], getWorktrees: () => [] });
  const operations = new OperationManager(logger), listeners = [];
  const repo = Object.assign(new Repository(), {
    state: RepositoryState.Idle, repository: backend, root, disposables: [],
    indexGroup: {}, workingTreeGroup: {}, mergeGroup: {}, untrackedGroup: {},
    getRebaseCommit: noop, isMergeInProgress: noop, isCherryPickInProgress: noop, getInputTemplate: noop,
    initIsUsingVirtualFileSystem: noop, _sourceControl: { inputBox: {} }, setCountBadge: noop, closeDiffEditors: noop,
    pushErrorHandlerRegistry: { getPushErrorHandlers: () => [] },
    onDidRunOperation: fn => listeners.push(fn), telemetryReporter: { sendTelemetryEvent: noop },
    _operations: operations,
    _onRunOperation: { fire(kind) {
      if (['Fetch', 'Push', 'Add'].includes(kind)) progress.push({
        kind, blocking: operations.shouldDisableCommands(), show: operations.shouldShowProgress(),
      });
    } },
    _onDidChangeStatus: { fire: () => updates.push([repo.HEAD.commit, repo.HEAD.upstream.commit]) },
    _onDidRunOperation: { fire(e) {
      results.push(e);
      for (const listener of listeners) listener(e);
    } },
  });
  repo.listen();
  const center = Object.assign(new Center(), {
    logger, model: { getRepository: item => item === repo ? item : undefined },
    telemetryReporter: { sendTelemetryEvent: noop },
  });
  const run = {};
  for (const id of ids) {
    assert(commands.some(c => c.command === id));
    const { key, options } = registry.get(id);
    assert(options.repository);
    const dispatch = center.createCommand(id, key, center[key], options);
    run[key] = () => dispatch(repo);
  }
  await repo.status();
  return { ...run, operations, repo, progress, messages, results, updates };
}

function locks(w) {
  const result = [];
  function visit(dir) {
    for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
      const file = path.join(dir, entry.name);
      if (entry.isDirectory()) visit(file);
      else if (entry.name.endsWith('.lock')) result.push(file);
    }
  }
  visit(path.join(w.root, '.git'));
  visit(w.bare);
  return result;
}

function inspect(h, w, local, tracking) {
  assert(h.operations.isIdle());
  assert(!h.operations.shouldDisableCommands());
  assert(!h.operations.shouldShowProgress());
  assert.equal(h.repo.HEAD.commit, local);
  assert.equal(h.repo.HEAD.upstream.commit, tracking);
  assert.equal(h.repo.refs.find(r => r.name === 'origin/main').commit, tracking);
  assert.deepEqual(h.updates.at(-1), [local, tracking]);
  assert.equal(w.local('rev-parse', 'HEAD'), local);
  assert.equal(w.local('rev-parse', 'origin/main'), tracking);
}

async function interrupt(w) {
  const { tmp, command, scenario, base, fault, writes, index } = w;
  const h = await open(w);
  const tip = w.local('rev-parse', 'HEAD');
  const remoteTip = w.remote('rev-parse', 'HEAD');
  inspect(h, w, tip, base);
  assert.equal(h.repo.indexGroup.resourceStates.length, 1);
  assert.equal(h.repo.workingTreeGroup.resourceStates.length, 1);
  assert.deepEqual(locks(w), []);
  const token = new CancellationTokenSource();
  const start = () => scenario === 'cancel' ? h.repo.fetch({ remote: 'origin', cancellationToken: token.token }) :
    command === 'fetch' ? h.fetch() : command === 'push' ? h.push() : h.stageAll();
  const pending = start().then(() => null, e => e);
  const ready = () => fs.existsSync(path.join(tmp, 'ready'));
  const exited = () => fault.client && (fault.client.signalCode !== null || fault.client.exitCode !== null);
  await waitFor(() => ready() || exited(), 'Git ' + scenario + ' rendezvous');
  assert(ready() && !exited(), 'Expected a live Git client at ' + scenario);
  assert.equal(writes.length, 1);
  const [{ kind, blocking, show }] = h.progress;
  assert.equal(kind.toLowerCase(), command);
  assert.equal(blocking, command === 'push');
  assert.equal(show, command !== 'add');
  assert(h.operations.isRunning(kind));
  const expected = scenario === 'after' ? tip : remoteTip;
  assert.equal(w.remote('rev-parse', 'main'), expected);
  assert.equal(w.local('rev-parse', 'origin/main'), base);
  if (scenario === 'index') assert(fs.existsSync(index + '.lock'));

  if (scenario === 'fetch') {
    w.release(); // terminate the isolated upload-pack transport without replying
  } else {
    if (scenario === 'cancel') token.cancel(); // pinned exec calls child.kill()
    else assert(fault.client.kill('SIGKILL')); // only our own ChildProcess handle
    await waitFor(exited, 'Git client termination');
    w.release();
  }
  const error = await pending;
  await w.finish();
  assert.equal(writes.length, 1);
  assert.equal(h.results.at(-1).operation.kind, kind);
  const result = h.results.at(-1).error;
  const { exitCode, signalCode } = fault.client;
  if (scenario === 'fetch') {
    assert(exitCode > 0);
    assert.equal(result.gitErrorCode, 'RemoteConnectionError');
    assert.match(h.messages[0], /Could not read from remote repository/i);
  } else if (scenario === 'cancel') {
    assert.equal(error.message, 'Cancelled');
    assert.equal(result, error);
    assert.equal(signalCode, 'SIGTERM');
  } else {
    // Pinned exec listens for only the first exit argument. null is falsy in
    // Git._exec: even a killed pre-push can trigger the push-success listener.
    assert.equal(exitCode, null);
    assert.equal(signalCode, 'SIGKILL');
    assert.equal(result, null);
    assert.deepEqual(h.messages, command === 'push' ? ['Successfully pushed.'] : []);
  }
  if (scenario !== 'cancel') assert.equal(error, null);
  inspect(h, w, tip, base);
  assert.deepEqual(fs.readFileSync(index), w.initial);
  const remaining = scenario === 'index' ? [index + '.lock'] : [];
  assert.deepEqual(locks(w), remaining);
  assert.equal(w.remote('rev-parse', 'main'), expected);
  assert.equal(h.repo.workingTreeGroup.resourceStates.length, 1);
  h.repo.dispose();
  fault.armed = false;
  if (w.hook) fs.unlinkSync(w.hook);

  // Recreate the extension's repository model, not a desktop window. No
  // transport is retried during startup; status sees only the tracking ref.
  const fresh = await open(w);
  inspect(fresh, w, tip, base);
  assert.equal(writes.length, 1);
  assert.deepEqual(locks(w), remaining);
  assert.equal(fs.readFileSync(w.file, 'utf8'), w.text);
  const saved = w.text + '继续编辑 😀\r\n';
  fs.appendFileSync(w.file, saved.slice(w.text.length));
  await fresh.repo.status();
  assert.equal(fresh.repo.workingTreeGroup.resourceStates.length, 1);
  assert.deepEqual(fs.readFileSync(index), w.initial);
  assert.equal(writes.length, 1);

  // The fixture operator explicitly verifies the advertised remote tip
  // before deciding whether any transfer is needed.
  const advertised = w.local('ls-remote', '--refs', 'origin', 'refs/heads/main');
  assert.equal(advertised, expected + '\trefs/heads/main');
  if (scenario === 'index') {
    // Quarantine only the lock of the killed worker in this temporary repo
    // after its close event. This is not automatic lock handling by VS Code.
    assert.equal(index, path.join(tmp, 'work/.git/index'));
    assert(fs.lstatSync(index + '.lock').isFile());
    fs.renameSync(index + '.lock', path.join(tmp, 'interrupted-index'));
    await fresh.stageAll();
    assert.equal(fresh.repo.workingTreeGroup.resourceStates.length, 0);
    assert.equal(w.local('rev-parse', ':work.txt'), w.local('hash-object', 'work.txt'));
  } else if (scenario === 'before') {
    assert.notEqual(expected, tip);
    await fresh.push(); // one explicit retry only when the remote is still old
  } else {
    await fresh.fetch(); // reconcile a completed push; never replay it
  }
  await w.finish();
  assert.equal(writes.length, 2);
  assert.equal(fresh.results.at(-1).error, null);
  if (scenario === 'after') assert.deepEqual(writes, ['push origin main:main', 'fetch']);
  const final = scenario === 'before' ? tip : expected;
  inspect(fresh, w, tip, final);
  assert.equal(w.remote('rev-parse', 'main'), final);
  assert.equal(fs.readFileSync(w.file, 'utf8'), saved);
  if (scenario !== 'index') assert.deepEqual(fs.readFileSync(index), w.initial);
  assert.deepEqual(locks(w), []);
  fresh.repo.dispose();
  console.log(JSON.stringify({
    scenario, exitCode, signalCode, blocking, show, failure: result?.gitErrorCode ?? result?.message ?? null,
    pushSuccess: h.messages.includes('Successfully pushed.'), locks: remaining.length,
    remoteChanged: expected !== remoteTip, writes,
  }));
}

async function main() {
  assert.equal(props['git.optimisticUpdate'].default, true);
  assert.equal(props['git.showPushSuccessNotification'].default, false);
  const parent = fs.realpathSync(os.tmpdir());
  for (const scenario of ['fetch', 'cancel', 'before', 'after', 'index']) {
    const tmp = fs.mkdtempSync(path.join(parent, 'alula-interrupt-'));
    let fixture;
    try {
      fixture = setup(tmp, scenario);
      await interrupt(fixture);
    } finally {
      await fixture?.finish();
      assert.equal(path.dirname(fs.realpathSync(tmp)), parent);
      fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 3 });
    }
  }
}
main().then(() => {
  console.log('PASS pinned Git transport loss, cancellation, forced exits, re-open, explicit retry and reconciliation');
}, error => {
  console.error(error);
  process.exitCode = 1;
});
