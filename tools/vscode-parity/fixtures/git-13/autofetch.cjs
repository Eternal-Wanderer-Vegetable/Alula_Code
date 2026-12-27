// Pinned AutoFetcher, trust gate, idle checks, retry loop and fetch path.
// The extension host, clock, final Git exec and model refresh are in memory.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const assert = require('node:assert/strict');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
assert.equal(fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const ext = path.join(ref, 'extensions/git');
const props = JSON.parse(fs.readFileSync(path.join(ext, 'package.json'), 'utf8')).contributes.configuration.properties;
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
function methods(unit, ...names) {
  const { members } = declaration(unit, 'Repository');
  return names.map(name => members.find(n => n.name?.text === name && n.body).getText()).join('\n');
}
function compile() {
  const cli = source('git'), repo = source('repository');
  const ctor = declaration(repo, 'Repository').members.find(ts.isConstructorDeclaration);
  const trust = ctor.body.statements.find(n => ts.isIfStatement(n) && n.expression.getText() === 'workspace.isTrusted');
  const code = [
    extract(source('util'), 'done', 'filterEvent', 'onceEvent', 'eventToPromise'),
    extract(source('decorators'), 'decorate', '_throttle', 'throttle'),
    extract(source('operation'), 'OperationKind', 'Operation', 'OperationManager'),
    extract(source('api/git.constants'), 'GitErrorCodes'),
    extract(source('autofetch'), 'AutoFetcher'),
    extract(source('askpass-main'), 'main'),
    extract(cli, 'GitError', 'getGitErrorCode'),
    'class Backend {', methods(cli, 'fetch'), '}',
    extract(repo, 'RepositoryState', 'timeout'),
    'class Repository { attach(globalState) {', trust.getText(), '}',
    methods(repo, 'root', 'operations', 'run', 'retryRun', 'whenIdleAndFocused', 'fetchDefault', 'fetchAll', '_fetch'), '}',
    '({ AutoFetcher, Backend, Repository, RepositoryState, Operation, OperationManager, GitError, getGitErrorCode, main })',
  ].join('\n');
  return new vm.Script(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText);
}
const script = compile();
const flush = () => new Promise(resolve => setImmediate(resolve));
class EventEmitter {
  listeners = new Set();
  event = (listener, self, disposables) => {
    const fn = listener.bind(self);
    this.listeners.add(fn);
    const sub = { dispose: () => this.listeners.delete(fn) };
    disposables?.push(sub);
    return sub;
  };
  fire(value) {
    for (const fn of [...this.listeners]) fn(value);
  }
}
function host({ trusted = true, metered = false, answer = 'No' } = {}) {
  const grant = new EventEmitter(), config = new EventEmitter(), network = new EventEmitter(), focus = new EventEmitter();
  const local = new Map(), global = {}, state = new Map(), prompts = [], writes = [];
  const timers = new Set(), env = { appName: 'Code', isMeteredConnection: metered, onDidChangeMeteredConnection: network.event };
  const window = {
    state: { focused: true }, onDidChangeWindowState: focus.event,
    showInformationMessage(message, options, ...items) {
      prompts.push({ message, id: options.notificationId, titles: items.map(i => i.title), close: items.find(i => i.isCloseAffordance)?.title });
      return items.find(i => i.title === answer);
    },
  };
  const changed = key => config.fire({ affectsConfiguration: name => name === 'git.' + key });
  const workspace = {
    isTrusted: trusted, onDidGrantWorkspaceTrust: grant.event, onDidChangeConfiguration: config.event,
    getConfiguration(section, uri) {
      assert.equal(section, 'git');
      const settings = local.get(uri.fsPath);
      return {
        get: (key, fallback) => settings[key] ?? global[key] ?? props['git.' + key]?.default ?? fallback,
        update(key, value, target) {
          writes.push([key, value, target]);
          global[key] = value;
          changed(key);
        },
      };
    },
  };
  let now = 0;
  const process = { env: {} }, skipped = [];
  const { AutoFetcher, Backend, Repository, RepositoryState, Operation, OperationManager, GitError, getGitErrorCode, main } =
    script.runInNewContext({
      workspace, window, env, EventEmitter, Uri: { file: fsPath => ({ fsPath }) },
      ConfigurationTarget: { Global: 'Global' }, process, fatal: reason => skipped.push(reason),
      l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
      setTimeout: (fn, ms) => timers.add({ due: now + ms, fn }),
    }, { contextCodeGeneration: { strings: false, wasm: false } });
  function open(root, settings = {}) {
    local.set(root, settings);
    const calls = [], outcomes = [], operations = new OperationManager({ trace() {} });
    const completed = new EventEmitter(), backend = new Backend(), repo = new Repository();
    let refreshes = 0;
    Object.assign(backend, {
      root, git: { userAgent: 'fixture' },
      async exec(args, options) {
        calls.push([now, args.join(' '), options.env.VSCODE_GIT_FETCH_SILENT, options.cancellationToken]);
        const stderr = await outcomes.shift();
        if (stderr) throw new GitError({ stderr, gitErrorCode: getGitErrorCode(stderr) });
      },
    });
    Object.assign(repo, {
      repository: backend, state: RepositoryState.Idle, disposables: [],
      _operations: operations, _onRunOperation: new EventEmitter(),
      onDidRunOperation: completed.event, _onDidRunOperation: completed,
      optimisticUpdateEnabled: () => false, updateModelState() { refreshes++; },
    });
    repo.attach({ get: key => state.get(key), update: (key, value) => state.set(key, value) });
    return {
      calls, outcomes, repo,
      get enabled() { return repo.disposables.find(d => d instanceof AutoFetcher)?.enabled; },
      get refreshes() { return refreshes; },
      configure(key, value) { settings[key] = value; changed(key); },
      finish(kind, error) { completed.fire({ operation: Operation[kind], error }); },
      close() { repo.disposables.forEach(d => d.dispose()); },
    };
  }
  return {
    open, prompts, writes, timers, Operation, skipped,
    informed: () => state.get('autofetch.didInformUser'),
    grant() { workspace.isTrusted = true; grant.fire(); },
    meter(value) { env.isMeteredConnection = value; network.fire(value); },
    focus(value) { window.state.focused = value; focus.fire(window.state); },
    async tick(ms) {
      now += ms; // A sleeping host resumes once, even for several missed periods.
      for (const t of [...timers]) if (t.due <= now) { timers.delete(t); t.fn(); }
      await flush();
    },
    askpass(type, silent) {
      process.env = { VSCODE_GIT_ASKPASS_PIPE: 'unused', VSCODE_GIT_ASKPASS_TYPE: type,
        VSCODE_GIT_COMMAND: 'fetch', VSCODE_GIT_FETCH_SILENT: silent };
      main([]);
    },
  };
}

async function prompting() {
  for (const answer of ['Yes', 'No', 'dismiss', 'Ask Me Later']) {
    const h = host({ answer }), a = h.open('a'), b = h.open('b');
    a.finish('Status');
    a.finish('Push', new Error('offline'));
    assert.equal(h.prompts.length, 0);
    a.finish('Pull');
    await flush();
    assert.deepEqual(h.prompts, [{
      message: 'Would you like Code to [periodically run "git fetch"](https://go.microsoft.com/fwlink/?linkid=865294)?',
      id: 'git.autoFetch', titles: ['Yes', 'No', 'Ask Me Later'], close: 'No',
    }]);
    assert.equal(h.informed(), answer === 'Ask Me Later' ? undefined : true);
    assert.deepEqual(h.writes, answer === 'Yes' ? [['autofetch', true, 'Global']] : []);
    assert.equal(a.calls.length + b.calls.length, answer === 'Yes' ? 2 : 0);
    a.finish('Push');
    assert.equal(h.prompts.length, 1); // once per repository, even after Ask Me Later
    b.finish('Push');
    await flush();
    assert.equal(h.prompts.length, answer === 'Ask Me Later' ? 2 : 1);
    a.close();
    b.close();
  }
  const h = host();
  const a = h.open('a', { autofetch: true }), b = h.open('b'), c = h.open('c');
  await flush();
  assert.equal(h.informed(), undefined); // enabled + unset does not persist true
  b.finish('Push');
  c.finish('Push'); // concurrent successes before global state is written
  await flush();
  assert.equal(h.prompts.length, 2); // host notification deduplication not modeled
  a.close();
  b.close();
  c.close();
}

async function schedule() {
  const h = host({ trusted: false, metered: true });
  const a = h.open('a', { autofetch: true });
  const b = h.open('b', { autofetch: 'all', autofetchPeriod: 3, pruneOnFetch: true });
  const c = h.open('closed', { autofetch: true });
  c.close();
  assert.equal(a.enabled, undefined);
  h.grant();
  await flush();
  assert.equal(a.enabled, false);
  assert.equal(b.enabled, false);
  assert.equal(c.enabled, undefined);
  h.focus(false);
  h.meter(false);
  await flush();
  assert.equal(a.calls.length + b.calls.length, 0);
  // A manual fetch started during loss of focus must block only its own repository.
  let release;
  a.outcomes.push(new Promise(resolve => { release = resolve; }));
  const manual = a.repo.fetchDefault();
  const log = h.Operation.Log(false);
  b.repo.operations.start(log);
  h.focus(true);
  await flush();
  assert.deepEqual(a.calls, [[0, 'fetch', undefined, undefined]]);
  assert.deepEqual(b.calls, [[0, 'fetch --all --prune', 'true', undefined]]);
  b.repo.operations.end(log);
  for (const type of ['https', 'ssh']) h.askpass(type, b.calls[0][2]);
  assert.deepEqual(h.skipped, ['Skip silent fetch commands', 'Skip silent fetch commands']);
  await h.tick(2999);
  assert.equal(b.calls.length, 1);
  b.configure('autofetchPeriod', 5);
  b.configure('autofetch', true);
  await h.tick(1);
  assert.deepEqual(b.calls[1], [3000, 'fetch --prune', 'true', undefined]);
  release();
  await manual;
  await flush();
  assert.deepEqual(a.calls[1], [3000, 'fetch', 'true', undefined]);
  await h.tick(4999);
  assert.equal(b.calls.length, 2);
  await h.tick(1);
  assert.equal(b.calls.length, 3);
  b.configure('autofetch', false);
  await flush();
  await h.tick(174999);
  assert.equal(a.calls.length, 2);
  await h.tick(1);
  assert.equal(a.calls.length, 3);
  h.focus(false);
  await h.tick(900000);
  assert.equal(a.calls.length, 3);
  h.focus(true);
  await flush();
  assert.equal(a.calls.length, 4);
  assert.equal(b.calls.length, 3);
  assert.equal(h.timers.size, 1);
  h.meter(true);
  await h.tick(180000);
  assert.equal(a.calls.length, 4);
  h.meter(false);
  await flush();
  assert.equal(a.calls.length, 5);
  assert.equal(a.refreshes, 5);
  a.close();
  b.close();
  assert.equal(h.timers.size, 1); // dispose does not clear the outstanding timeout
  await h.tick(180000);
  assert.equal(h.timers.size, 0);
  assert.equal(a.calls.length + b.calls.length + c.calls.length, 8);
}

async function failures() {
  const h = host();
  const a = h.open('errors', { autofetch: true, autofetchPeriod: 2 });
  const lock = 'Another git process seems to be running in this repository';
  a.outcomes.push(lock, lock, 'unable to access', 'Authentication failed');
  await flush();
  await h.tick(50);
  await h.tick(200);
  assert.deepEqual(a.calls.map(c => c[0]), [0, 50, 250]);
  assert.equal(a.refreshes, 1);
  await h.tick(1999);
  assert.equal(a.calls.length, 3);
  await h.tick(1);
  assert.equal(a.calls.length, 4);
  assert.equal(a.refreshes, 2);
  assert.equal(a.enabled, false);
  assert.equal(h.timers.size + h.prompts.length + h.writes.length, 0);
  a.configure('autofetchPeriod', 1);
  await h.tick(100000);
  assert.equal(a.calls.length, 4);
  h.meter(true);
  h.meter(false);
  await flush();
  assert.equal(a.calls.length, 5);
  assert.equal(a.enabled, true);
  a.close();
}

async function lifecycle() {
  const h = host();
  const a = h.open('inflight', { autofetch: true });
  let release;
  a.outcomes.push(new Promise(resolve => { release = resolve; }));
  await flush();
  assert.equal(a.repo.operations.isIdle(), false);
  a.close();
  assert.equal(a.repo.operations.isIdle(), false);
  release();
  await flush();
  assert.equal(a.refreshes, 1);
  assert.equal(h.timers.size + h.prompts.length, 0);
  h.focus(false);
  const b = h.open('waiting', { autofetch: true });
  b.close();
  const c = h.open('switch', { autofetch: true });
  c.configure('autofetch', false);
  c.configure('autofetch', 'all');
  h.focus(true);
  await flush();
  assert.equal(b.calls.length, 0);
  // Both old and new loops see enabled after focus returns. Even with the
  // pinned @throttle decorator the second call is queued, not eliminated.
  assert.deepEqual(c.calls.map(c => c[1]), ['fetch --all', 'fetch --all']);
  assert.equal(h.timers.size, 2);
  c.close();
  await h.tick(180000);
  assert.equal(c.calls.length, 2);
}

async function exercise() {
  const mode = props['git.autofetch'], period = props['git.autofetchPeriod'];
  assert.deepEqual([mode.scope, mode.default, mode.enum, mode.agentsWindow.default], ['resource', false, [true, false, 'all'], true]);
  assert.deepEqual([period.scope, period.type, period.default, period.minimum], ['resource', 'number', 180, undefined]);
  await prompting();
  await schedule();
  await failures();
  await lifecycle();
}
exercise().then(() => {
  console.log('PASS pinned autofetch prompt, trust, metering, idle, focus, periods, multi-root, retries, auth, dispose and restart races');
}, error => {
  console.error(error);
  process.exitCode = 1;
});
