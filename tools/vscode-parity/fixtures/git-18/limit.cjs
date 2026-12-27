// Run the pinned Git status parser, model, warning and batch handlers. Use
// controlled stdout chunks for timing boundaries and real Git for write scope.
const { EventEmitter, once } = require('node:events');
const assert = require('node:assert/strict');
const { execFileSync, spawn, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
const clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^GIT_/i.test(k)));
const env = { ...clean, GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: '/dev/null', GIT_TERMINAL_PROMPT: '0',
  GIT_ALLOW_PROTOCOL: 'file', LC_ALL: 'C', GIT_AUTHOR_NAME: 'Fixture', GIT_AUTHOR_EMAIL: 'sample@example.invalid',
  GIT_COMMITTER_NAME: 'Fixture', GIT_COMMITTER_EMAIL: 'sample@example.invalid' };
function git(cwd, ...args) {
  return execFileSync('git', args, { cwd, env, encoding: 'utf8', windowsHide: true, stdio: 'pipe' });
}
assert(checkout);
assert.equal(git(checkout, 'rev-parse', 'HEAD').trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const extension = path.join(checkout, 'extensions/git');
const json = file => JSON.parse(fs.readFileSync(path.join(extension, file), 'utf8'));
const { commands, menus, configuration } = json('package.json').contributes;
const props = configuration.properties;
const limit = props['git.statusLimit'], mute = props['git.ignoreLimitWarning'];
assert.deepEqual([limit.type, limit.scope, limit.default], ['number', 'resource', 10000]);
assert.deepEqual([mute.type, mute.scope, mute.default], ['boolean', undefined, false]);
assert(!commands.some(c => /limit|loadAllChanges/i.test(c.command)));
for (const key of ['refresh', 'stageAll', 'stageAllTracked', 'stageAllUntracked', 'unstageAll', 'cleanAll', 'commitAll']) {
  assert(menus.commandPalette.some(c => c.command === 'git.' + key));
}

function source(name) {
  const text = fs.readFileSync(path.join(extension, 'src', name + '.ts'), 'utf8');
  return ts.createSourceFile(name + '.ts', text, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isTypeAliasDeclaration(n) && !ts.isInterfaceDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
const extract = (unit, name) => declaration(unit, name).getText().replace(/^export /, '');
function methods(unit, type, ...names) {
  const { members } = declaration(unit, type);
  return names.map(name => members.find(m => m.body && (name === 'constructor'
    ? ts.isConstructorDeclaration(m) : m.name?.text === name)).getText()).join('\n');
}
const cli = source('git'), repo = source('repository'), util = source('util');
const hugeFolders = declaration(repo, 'Repository').members.find(m => m.name?.text === 'KnownHugeFolderNames');
const code = [
  ...['normalizePath', 'isDescendant', 'relativePathWithNoFallback', 'splitInChunks', 'dispose', 'onceEvent']
    .map(k => extract(util, k)),
  ...['MAX_CLI_LENGTH', 'GitStatusParser', 'sanitizeRelativePath'].map(k => extract(cli, k)),
  extract(repo, 'ResourceGroupType'), extract(source('api/git.constants'), 'Status'),
  extract(source('notification'), 'getSafeNotificationMessage'),
  'class Resource {', methods(repo, 'Resource', 'constructor', 'resourceUri', 'type'), '}',
  'class Backend {', methods(cli, 'Repository', 'getStatus', 'sanitizeRelativePath', 'add', 'revert'), '}',
  'class Repository {', hugeFolders.getText(), methods(repo, 'Repository', 'getStatus', 'validateInput', 'onFileChange',
    'findKnownHugeFolderPathsToIgnore', 'updateModelState', '_updateModelState', '_updateResourceGroupsState',
    'setCountBadge', 'refresh', 'add', 'revert'), '}',
  'class Center {', methods(source('commands'), 'CommandCenter', 'refresh', 'stageAll', 'stageAllTracked',
    'stageAllUntracked', 'unstageAll', 'cleanAll', 'commitAll'), '}',
].join('\n');
const js = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

class CancellationError extends Error {}
class CancellationTokenSource {
  listeners = new Set();
  token = { isCancellationRequested: false, onCancellationRequested: fn => {
    this.listeners.add(fn);
    return { dispose: () => this.listeners.delete(fn) };
  } };
  cancel() {
    this.token.isCancellationRequested = true;
    this.listeners.forEach(fn => fn());
  }
}
const notices = [], changes = [], ignored = [], bindings = new Map();
const settings = { countBadge: 'all', untrackedChanges: 'mixed' };
let choice;
const mocks = {
  fs, path, sep: path.sep, normalize: path.normalize, isWindows: process.platform === 'win32',
  isMacintosh: process.platform === 'darwin', memoize() {}, throttle() {},
  CancellationTokenSource, CancellationError, cpErrorHandler: reject => reject,
  SourceControlInputBoxValidationType: { Warning: 'Warning' }, Uri: { file: fsPath => ({ fsPath }) },
  Operation: { Refresh: 'Refresh', Add: () => 'Add', RevertFiles: () => 'Revert' },
  command: id => (_, key) => { bindings.set(id, key); }, commands: { executeCommand() {} },
  l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
  window: { async showWarningMessage(message, ...buttons) {
    notices.push([message, buttons.map(b => b.title)]);
    return buttons.find(b => b.title === choice);
  } },
  workspace: { getConfiguration(section, uri) {
    assert.equal(section, 'git');
    return {
      get(key, fallback) {
        if (key === 'statusLimit') assert.equal(uri.fsPath, root);
        if (key === 'ignoreLimitWarning') assert.equal(uri, undefined);
        return settings[key] ?? props['git.' + key]?.default ?? fallback;
      },
      update(...args) { changes.push(args); },
    };
  } },
};
const { Backend, Repository, Center } = new Function(...Object.keys(mocks),
  js + '\nreturn { Backend, Repository, Center };')(...Object.values(mocks));
const center = new Center();
const invoke = (key, repository) => center[bindings.get('git.' + key)](repository);
const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'status687-')));
const write = (name, value) => fs.writeFileSync(path.join(root, name), value + '\n');
const calls = [], closed = [];
function repository() {
  const backend = Object.assign(new Backend(), {
    root, repositoryRoot: root, logger: { trace() {} },
    getHEADRef() {}, getRemotes() {}, getSubmodules() {}, getWorktrees() {},
    stream(args, options) {
      calls.push(args);
      const child = spawn('git', args, { cwd: root, env: { ...env, ...options.env }, windowsHide: true });
      closed.push(once(child, 'close'));
      return child;
    },
    exec(args) {
      calls.push(args);
      return { stdout: git(root, ...args) };
    },
  });
  const group = () => ({ resourceStates: [] });
  const instance = Object.assign(new Repository(), {
    root, repository: backend, isRepositoryHuge: false, didWarnAboutLimit: false,
    workingTreeGroup: group(), untrackedGroup: group(), indexGroup: group(), mergeGroup: group(),
    getRefs() {}, getRebaseCommit() {}, isMergeInProgress() {}, isCherryPickInProgress() {},
    getInputTemplate() {}, initIsUsingVirtualFileSystem() {}, logger: backend.logger,
    telemetryReporter: { sendTelemetryEvent() {} }, _sourceControl: { inputBox: {} },
    operations: { isIdle: () => true }, auto: 0, eventuallyUpdateWhenIdleAndWait() { this.auto++; },
    updates: 0, _onDidChangeStatus: { fire() { instance.updates++; } },
    checkIgnore(paths) {
      return new Set(paths.filter(dir => spawnSync('git', ['check-ignore', '-q', '--', dir], { cwd: root, env }).status === 0));
    },
    ignore(uris) { ignored.push(uris.map(uri => uri.fsPath)); },
    optimisticUpdateEnabled: () => false, closeDiffEditors() {},
    run(operation, task) { return operation === 'Refresh' ? this.updateModelState() : task(); },
  });
  return instance;
}
function streamDouble() {
  const child = new EventEmitter();
  child.stdout = Object.assign(new EventEmitter(), { setEncoding(value) { assert.equal(value, 'utf8'); } });
  child.kill = () => child.killed = true;
  return child;
}
async function boundaries() {
  const backend = new Backend();
  let child;
  backend.stream = () => child = streamDouble();
  const pending = backend.getStatus({ limit: 2 });
  child.stdout.emit('data', '?? nested/\0R  renamed\0old\0 M 中');
  child.stdout.emit('data', '文 😀.txt\0');
  assert(!child.killed);
  child.stdout.emit('data', '?? a\0?? b\0?? c\0'); // more than N + 1 parsed in this chunk
  const page = await pending;
  assert.deepEqual([page.didHitLimit, page.statusLength, child.killed], [true, 5, true]);
  assert.deepEqual(page.status.map(s => [s.path, s.rename]), [['old', 'renamed'], ['中文 😀.txt', undefined]]);
  assert.equal(child.stdout.listenerCount('data'), 0);
  const token = new CancellationTokenSource();
  const active = backend.getStatus({ cancellationToken: token.token });
  const running = child;
  token.cancel();
  await assert.rejects(active, CancellationError);
  assert(running.killed);
  assert.equal(token.listeners.size, 0);
  await assert.rejects(backend.getStatus({ cancellationToken: token.token }), CancellationError);
  assert.equal(child, running); // pre-cancelled requests do not spawn

  const host = repository(), streams = [];
  host.repository.stream = () => { const job = streamDouble(); streams.push(job); return job; };
  const old = host.updateModelState();
  await new Promise(setImmediate);
  const fresh = host.updateModelState();
  await new Promise(setImmediate);
  assert(streams[0].killed);
  streams[1].stdout.emit('data', '?? fresh\0');
  streams[1].emit('close', 0);
  await Promise.all([old, fresh]);
  assert.equal(host.updates, 1);
  assert.equal(host.workingTreeGroup.resourceStates[0].resourceUri.fsPath, path.join(root, 'fresh'));
}
async function exercise() {
  git(root, 'init', '-q', '-b', 'main');
  await boundaries();
  write('a', 'base');
  git(root, 'add', '--', 'a');
  git(root, 'commit', '-qm', 'base');
  write('a', 'staged');
  git(root, 'add', '--', 'a');
  write('a', 'working');
  for (const file of ['b', 'c', '中文 😀.txt']) write(file, file);
  const host = repository();
  for (const value of [5, 4, 3, 0]) {
    const page = await host.repository.getStatus({ limit: value });
    assert.deepEqual([page.status.length, page.didHitLimit], value === 3 ? [3, true] : [4, false]);
    assert(page.statusLength >= page.status.length);
  }
  settings.statusLimit = 4;
  await invoke('refresh', host);
  assert.equal(host.validateInput('', 0), undefined);
  assert.equal(notices.length, 0);
  assert.equal(host._sourceControl.count, 5); // one MM path contributes to both groups
  settings.statusLimit = 3;
  choice = 'OK';
  await invoke('refresh', host);
  assert.deepEqual(host.isRepositoryHuge, { limit: 3 });
  assert.equal(host._sourceControl.count, 4);
  assert.deepEqual(host.validateInput('commit draft', 0), {
    type: 'Warning', message: 'Too many changes were detected. Only the first 3 changes will be shown below.',
  });
  const warning = notices.pop();
  assert(warning[0].includes(root));
  assert.deepEqual(warning[1], ['OK', "Don't Show Again"]);
  host.onFileChange();
  assert.equal(host.auto, 0);
  settings.statusLimit = 0;
  await invoke('refresh', host);
  assert.equal(host.isRepositoryHuge, false);
  assert.equal(host.validateInput('', 0), undefined);
  assert.equal(host._sourceControl.count, 5);
  host.onFileChange();
  assert.equal(host.auto, 1);
  settings.statusLimit = 3;
  await invoke('refresh', host);
  assert.equal(notices.length, 0); // warning stays dismissed for this repository
  choice = "Don't Show Again";
  await invoke('refresh', repository());
  notices.pop();
  assert.deepEqual(changes.pop(), ['ignoreLimitWarning', true, false]);
  settings.ignoreLimitWarning = true;
  const muted = repository();
  await invoke('refresh', muted);
  assert.equal(notices.length, 0);
  assert.equal(muted.validateInput('', 0).type, 'Warning');
  assert.equal(muted.isRepositoryHuge.limit, 3);
  settings.ignoreLimitWarning = false;
  const folder = path.join(root, 'node_modules');
  fs.mkdirSync(folder);
  const known = repository();
  choice = 'Yes';
  await invoke('refresh', known);
  const prompt = notices.pop();
  assert.match(prompt[0], /add "node_modules" to \.gitignore/);
  assert.deepEqual(prompt[1], ['Yes', 'No', "Don't Show Again"]);
  assert.deepEqual(ignored.pop(), [folder]);
  assert.equal(known.didWarnAboutLimit, false);
  choice = 'No';
  await invoke('refresh', known);
  assert(known.didWarnAboutLimit);
  notices.pop();
  fs.appendFileSync(path.join(root, '.git/info/exclude'), '\nnode_modules/\n');
  choice = undefined;
  const dismissed = repository();
  await invoke('refresh', dismissed);
  assert.deepEqual(notices.pop()[1], ['OK', "Don't Show Again"]);
  assert(dismissed.didWarnAboutLimit);

  const shown = host.workingTreeGroup.resourceStates;
  const paths = shown.map(item => path.basename(item.resourceUri.fsPath));
  assert.deepEqual(paths, ['a', 'b', 'c']);
  // Capture discard/commit at their confirmation boundary. Execute stage and
  // unstage in the disposable repo to distinguish visible from repository-wide.
  let discard, commit;
  center._cleanAll = resources => { discard = resources; };
  center.commitWithAnyInput = (_, opts) => { commit = opts; };
  await invoke('cleanAll', host);
  assert.deepEqual(discard, shown);
  await invoke('commitAll', host);
  assert.deepEqual(commit, { all: true });
  await invoke('stageAll', host);
  assert.deepEqual(calls.at(-1), ['add', '-A', '--', ...paths]);
  const staged = () => git(root, 'diff', '--cached', '--name-only', '-z').split('\0').filter(Boolean);
  assert.deepEqual(staged(), paths);
  git(root, 'add', '--', '中文 😀.txt');
  await invoke('refresh', host);
  assert.equal(host.indexGroup.resourceStates.length, 3);
  assert.equal(staged().length, 4);
  await invoke('unstageAll', host);
  assert.deepEqual(calls.at(-1), ['reset', '-q', 'HEAD', '--', '.']);
  assert.deepEqual(staged(), []);
  settings.statusLimit = 1;
  settings.untrackedChanges = 'hidden';
  await invoke('refresh', host);
  assert.deepEqual(calls.at(-1), ['status', '-z', '-uno']);
  assert.equal(host.isRepositoryHuge, false);
  settings.untrackedChanges = 'mixed';
  await invoke('refresh', host);
  assert.equal(host.isRepositoryHuge.limit, 1);
  await invoke('stageAllUntracked', host); // pinned empty list falls back to '.'
  assert.deepEqual(calls.at(-1), ['add', '-A', '--', '.']);
  assert.equal(staged().length, 4);
  console.log('PASS pinned status limits < = > 0, chunk boundary, cancellation, warning choices, refresh and batch scope');
}
exercise().catch(error => { console.error(error); process.exitCode = 1; }).finally(async () => {
  await Promise.allSettled(closed);
  fs.rmSync(root, { recursive: true, force: true, maxRetries: 3 });
});
