// Pinned Git commands and history provider, real local Git and two disposable
// bare remotes. Only the file transport is enabled. UI and scheduling are mocks.
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { spawnSync } = require('node:child_process');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
let phase = 'reference';
function check(condition) {
  if (!condition) throw new Error('Fixture assertion failed');
}
function source(file) {
  const text = fs.readFileSync(path.join(ref, 'extensions/git/src', file + '.ts'), 'utf8');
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
function load(bindings) {
  const cli = source('git'), repo = source('repository'), center = source('commands');
  const code = [
    extract(source('util'), 'assign', 'truncate', 'deltaHistoryItemRefs'),
    extract(source('api/git.constants'), 'GitErrorCodes', 'RefType'),
    extract(source('operation'), 'OperationKind', 'Operation'),
    extract(cli, 'GitConfigParser', 'parseGitRemotes', 'REFS_FORMAT', 'parseRefs', 'GitError', 'getGitErrorCode', 'sanitizePath'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'fetch', 'getBranch', 'getRefs', 'getRemotes',
      'getRemotesFS', 'getRemotesGit', 'getHEADRef', 'getHEAD', 'getHEADFS', 'revParse'), '}',
    extract(repo, 'RepositoryState'),
    'class Repository {', methods(repo, 'Repository', 'remotes', 'HEAD', 'refs', 'getBranch', 'getRefs',
      'fetch', 'fetchDefault', 'fetchAll', 'fetchPrune', '_fetch', 'run', 'retryRun', '_updateModelState'), '}',
    'class History {', methods(source('historyProvider'), 'GitHistoryProvider', 'currentHistoryItemRemoteRef',
      'onDidRunWriteOperation', 'toSourceControlHistoryItemRef'), '}',
    extract(center, 'RemoteItem', 'FetchAllRemotesItem'),
    'class Center {', methods(center, 'CommandCenter', 'fetch', 'fetchPrune', 'fetchAll', 'fetchRef',
      'createCommand', 'showErrorNotification'), '}',
    '({ Git, Backend, Repository, RepositoryState, Center, History })',
  ].join('\n');
  const js = ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText;
  return new vm.Script(js).runInNewContext(bindings, { contextCodeGeneration: { strings: false, wasm: false } });
}

function setup(tmp) {
  const env = {
    PATH: process.env.PATH, HOME: tmp, USERPROFILE: tmp, XDG_CONFIG_HOME: tmp, TMP: tmp, TEMP: tmp,
    GIT_CONFIG_GLOBAL: path.join(tmp, 'empty'), GIT_CONFIG_NOSYSTEM: '1', GIT_TERMINAL_PROMPT: '0',
    GIT_ALLOW_PROTOCOL: 'file', GIT_DEFAULT_HASH: 'sha1', LC_ALL: 'C',
    GIT_AUTHOR_NAME: 'Fixture', GIT_COMMITTER_NAME: 'Fixture',
    GIT_AUTHOR_EMAIL: 'demo@example.invalid', GIT_COMMITTER_EMAIL: 'demo@example.invalid',
  };
  for (const key of ['SYSTEMROOT', 'COMSPEC', 'WINDIR']) if (process.env[key]) env[key] = process.env[key];
  function run(cwd, args) {
    const p = spawnSync('git', args, { cwd, env, windowsHide: true, timeout: 20000, input: '', encoding: 'utf8' });
    check(Number.isInteger(p.status));
    return { exitCode: p.status, stdout: p.stdout, stderr: p.stderr };
  }
  function git(cwd, ...args) {
    const result = run(cwd, args);
    check(!result.exitCode);
    return result.stdout.trim();
  }
  const root = path.join(tmp, 'work');
  const local = (...args) => git(root, ...args);
  git(tmp, 'init', '-q', '-b', 'main', root);
  const file = path.join(root, '中文 😀.txt');
  fs.writeFileSync(file, 'base\n');
  local('add', '--all');
  const tree = local('write-tree');
  const base = local('commit-tree', tree, '-m', 'base');
  local('update-ref', 'refs/heads/main', base);
  function bare(name) {
    const dir = path.join(tmp, name).split(path.sep).join('/');
    git(tmp, 'clone', '--quiet', '--bare', '--no-hardlinks', root, dir);
    const write = (ref, oid) => git(dir, 'update-ref', ref, oid);
    const branch = (name, id) => write('refs/heads/' + name, id);
    const tag = (name, id) => write('refs/tags/' + name, id);
    const drop = name => git(dir, 'update-ref', '-d', 'refs/heads/' + name);
    const advance = (label, parent = base) => git(dir, 'commit-tree', tree, '-p', parent, '-m', label);
    return { dir, branch, tag, drop, advance };
  }
  const left = bare('远端 😀.git'), right = bare('backup.git');
  fs.writeFileSync(file, 'staged\n');
  local('add', '--all');
  fs.writeFileSync(file, '\ufeffedited 😀\r\n');
  const extra = path.join(root, 'extra');
  fs.writeFileSync(extra, 'untracked');
  const snapshot = () => JSON.stringify([
    local('symbolic-ref', 'HEAD'), local('rev-parse', 'HEAD'), local('ls-files', '--stage', '-z'),
    fs.readFileSync(file), fs.readFileSync(extra),
  ]);
  return { root, local, left, right, base, snapshot, run: args => run(root, args) };
}

async function exercise(tmp) {
  check(ref && fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim() === '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
  const { commands, menus, configuration } = JSON.parse(fs.readFileSync(path.join(ref, 'extensions/git/package.json'), 'utf8')).contributes;
  const ids = ['git.fetch', 'git.fetchPrune', 'git.fetchAll', 'git.fetchRef'];
  for (const id of ids) {
    check(commands.some(c => c.command === id && c.enablement === '!operationInProgress'));
    const visible = id === 'git.fetchRef' ? 'false' : 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0';
    check(menus.commandPalette.some(c => c.command === id && c.when === visible));
  }
  check(Object.values(menus).flat().filter(item => item.command === 'git.fetchRef').length === 1);
  for (const menu of ['scm/title', 'scm/repository']) {
    check(menus[menu].some(item => item.command === 'git.fetch' && item.when === 'scmProvider == git'));
    check(menus[menu].some(item => item.submenu === 'git.pullpush' && item.when === 'scmProvider == git'));
  }
  check(menus['scm/history/title'].some(item => item.command === 'git.fetchAll' && item.group === 'navigation@900'));
  check(menus['git.pullpush'].filter(item => item.group.startsWith('4_fetch')).map(c => c.command).join() === ids.slice(0, 3).join());
  const props = configuration.properties;
  check(props['git.pruneOnFetch'].scope === 'resource' && props['git.pruneOnFetch'].default === false);
  phase = 'local repositories';
  const { root, local, left, right, base, snapshot, run } = setup(tmp);
  const start = snapshot();
  const calls = [], warnings = [], errors = [], changes = [], updates = [], results = [], settingsRead = [];
  const registered = new Map();
  let choice, pickerCount = 0, prune = false;
  const noop = () => {};
  const logger = { trace: noop, warn: noop, info: noop, error: noop };
  const { Git, Backend, Repository, RepositoryState, Center, History } = load({
    fs: { readFile: fs.promises.readFile }, path, process: { env: {} }, console: logger,
    isWindows: process.platform === 'win32', isMacintosh: process.platform === 'darwin',
    command: (id, options) => (_, key) => { registered.set(id, { key, options }); },
    commands: { executeCommand: noop }, Icons: {}, throttle() {}, QuickPickItemKind: { Separator: -1 },
    CancellationError: class extends Error {}, Uri: { file: fsPath => ({ fsPath }) },
    l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
    workspace: { getConfiguration: (section, uri) => ({ get(key) {
      settingsRead.push(key);
      if (key === 'pruneOnFetch') {
        check(section === 'git' && uri.fsPath === root);
        return prune;
      }
      return props['git.' + key]?.default;
    } }) },
    cp: { spawn(bin, args, options) {
      check(bin === 'mock/git' && options.cwd === root);
      if (args[0] === 'fetch') {
        check(!options.cancellationToken && !options.env.VSCODE_GIT_FETCH_SILENT);
        calls.push(args.join(' '));
      }
      return run(Array.from(args));
    } },
    exec: child => child,
    window: {
      showWarningMessage(message) { warnings.push(message); },
      showErrorMessage(message, options, ...buttons) { errors.push({ message, options, buttons }); },
      createQuickPick() {
        return {
          show() {
            pickerCount++;
            check(!this.canSelectMany && this.placeholder === 'Select a remote to fetch');
            const [a, b, separator, all] = this.items;
            check(a.label === '$(cloud) backup' && a.description === right.dir);
            check(b.label === '$(cloud) origin' && b.description === left.dir);
            check(separator.kind === -1 && all.label === '$(cloud-download) Fetch all remotes');
            this.activeItems = [this.items[choice]];
          },
          onDidAccept(fn) { if (choice !== undefined) fn(); },
          onDidHide(fn) { if (choice === undefined) fn(); },
          hide: noop,
        };
      },
    },
  });
  const git = Object.assign(new Git(), {
    path: 'mock/git', userAgent: 'fixture', env: {}, commandsToLog: [], log: noop, compareGitVersionTo: () => 1,
  });
  const backend = Object.assign(new Backend(), {
    git, _git: git, logger, repositoryRoot: root, dotGit: { path: path.join(root, '.git') },
    getWorktrees: () => [], getSubmodules: () => [],
  });
  const repo = Object.assign(new Repository(), {
    root, repository: backend, state: RepositoryState.Idle, _sourceControl: {},
    _operations: { start: noop, end: noop }, _onRunOperation: { fire: noop }, _onDidChangeStatus: { fire: noop },
    _onDidRunOperation: { fire(result) {
      if (!result.operation.readOnly) {
        results.push(result);
        updates.push(history.onDidRunWriteOperation(result));
      }
    } },
    optimisticUpdateEnabled: () => false, updateModelState() { return this._updateModelState(); },
    getRebaseCommit: noop, isMergeInProgress: noop, isCherryPickInProgress: noop, getInputTemplate: noop,
    initIsUsingVirtualFileSystem: noop, _updateResourceGroupsState: noop, getStatus: noop,
  });
  const history = repo.historyProvider = Object.assign(new History(), {
    repository: repo, logger, commitShortHashLength: 7, _historyItemRefs: [], resolveHEADMergeBase: noop,
    _onDidChangeCurrentHistoryItemRefs: { fire: noop }, _onDidChangeHistoryItemRefs: { fire: delta => changes.push(delta) },
  });
  const center = Object.assign(new Center(), {
    logger, model: { getRepository: item => item === repo ? item : undefined }, telemetryReporter: { sendTelemetryEvent: noop },
  });
  const [fetch, clean, all, fetchRef] = ids.map(id => {
    const { key, options } = registered.get(id);
    const execute = center.createCommand(id, key, center[key], options);
    return async (expected, ref) => {
      const count = calls.length, before = changes.length;
      await execute(repo, ref);
      await Promise.all(updates.splice(0));
      check(calls.length === count + (expected ? 1 : 0));
      if (expected) {
        check(calls.at(-1) === expected && changes.length === before + 1 && !changes.at(-1).silent);
        check(results.at(-1).operation.kind === 'Fetch' && results.at(-1).operation.showProgress);
      } else check(changes.length === before);
    };
  });
  const graph = id => history._historyItemRefs.find(item => item.id === id)?.revision;
  const delta = (kind, id) => changes.at(-1)[kind].some(item => item.id === id);
  function error(output = true) {
    check(errors.length === 1);
    const notice = errors.pop();
    check(notice.message.startsWith('Git: ') && notice.options.modal);
    check(notice.buttons.join() === (output ? 'Open Git Log,Show Command Output' : 'Open Git Log'));
  }

  phase = 'no remote';
  await repo.updateModelState();
  await fetch();
  await all();
  await clean();
  await fetchRef();
  check(warnings.length === 3 && warnings.every(s => s === 'This repository has no remotes configured to fetch from.'));
  check(!pickerCount && !errors.length);

  phase = 'one remote and default tag following';
  const origin = 'refs/remotes/origin/', backup = 'refs/remotes/backup/';
  const leftOne = left.advance('left one'), rightOne = right.advance('right one');
  left.branch('main', leftOne);
  left.branch('topic/one', leftOne);
  left.branch('old', base);
  left.tag('v1', leftOne);
  right.branch('main', rightOne);
  right.branch('old', base);
  right.tag('skip', rightOne);
  local('remote', 'add', 'origin', left.dir);
  await repo.updateModelState();
  await fetch('fetch');
  check(!pickerCount && graph(origin + 'main') === leftOne && graph('refs/tags/v1') === leftOne);
  check(delta('added', origin + 'topic/one') && !graph(backup + 'main'));

  phase = 'all and configured tagOpt';
  local('remote', 'add', 'backup', right.dir);
  local('config', 'remote.backup.tagOpt', '--no-tags');
  await repo.updateModelState();
  await all('fetch --all');
  check(!pickerCount && graph(backup + 'main') === rightOne && !graph('refs/tags/skip'));
  local('branch', '--set-upstream-to=backup/main', 'main');
  await repo.updateModelState();
  check(repo.HEAD.upstream.remote === 'backup');

  phase = 'cancel and choose remote';
  const leftTwo = left.advance('left two', leftOne), rightTwo = right.advance('right two', rightOne);
  left.branch('main', leftTwo);
  left.branch('topic/one', leftTwo);
  left.branch('new', leftTwo);
  right.branch('main', rightTwo);
  right.branch('new', rightTwo);
  left.drop('old');
  right.drop('old');
  const beforeCancel = local('show-ref');
  await fetch();
  check(pickerCount === 1 && local('show-ref') === beforeCancel);
  choice = 0;
  await fetch('fetch backup');
  check(pickerCount === 2 && delta('modified', backup + 'main') && delta('added', backup + 'new'));
  check(graph(origin + 'main') === leftOne && !graph(origin + 'new') && graph(backup + 'old') === base);
  check(history.currentHistoryItemRemoteRef.id === backup + 'main' && history.currentHistoryItemRemoteRef.revision === rightTwo);

  phase = 'explicit and current history refs';
  await fetchRef('fetch origin topic/one', origin + 'topic/one');
  check(graph(origin + 'topic/one') === leftTwo && graph(origin + 'main') === leftOne && !graph(origin + 'new'));
  const rightThree = right.advance('right three', rightTwo);
  right.branch('main', rightThree);
  await fetchRef('fetch backup main');
  check(graph(backup + 'main') === rightThree);
  await fetchRef(undefined, origin + 'missing');
  error(false);
  await fetchRef('fetch origin old', origin + 'old');
  error();
  check(graph(origin + 'old') === base);
  await fetchRef('fetch', 'refs/heads/main'); // local branches have no branch.remote

  phase = 'default prune and picker all';
  await clean('fetch --prune');
  check(pickerCount === 2 && delta('removed', backup + 'old') && !graph(backup + 'old'));
  check(graph(origin + 'old') === base);
  choice = 3;
  await fetch('fetch --all');
  check(pickerCount === 3 && graph(origin + 'main') === leftTwo && graph(origin + 'old') === base);

  phase = 'resource prune setting';
  prune = true;
  choice = 1;
  await fetch('fetch origin --prune');
  check(delta('removed', origin + 'old') && !graph(origin + 'old'));
  right.drop('new');
  await fetchRef('fetch origin topic/one --prune', origin + 'topic/one');
  check(graph(backup + 'new') === rightTwo);
  await all('fetch --all --prune');
  check(delta('removed', backup + 'new') && !graph(backup + 'new'));
  prune = false;

  phase = 'conflicting tags and partial progress';
  left.tag('v1', leftTwo);
  await fetch('fetch origin');
  check(!errors.length && graph('refs/tags/v1') === leftOne);
  local('config', 'remote.origin.tagOpt', '--tags');
  left.branch('despite-tag', leftTwo);
  await fetch('fetch origin');
  error();
  check(results.at(-1).error.stderr.includes('would clobber existing tag'));
  check(graph('refs/tags/v1') === leftOne && delta('added', origin + 'despite-tag'));
  check(!settingsRead.some(key => ['fetchOnPull', 'replaceTagsWhenPull', 'followTagsWhenSync'].includes(key)));

  phase = 'unreachable remote during all';
  local('config', 'remote.origin.tagOpt', '--no-tags');
  local('config', 'remote.backup.url', path.join(tmp, 'missing.git').split(path.sep).join('/'));
  left.drop('new');
  left.branch('despite-failure', leftTwo);
  await all('fetch --all');
  error();
  check(results.at(-1).error && delta('added', origin + 'despite-failure'));
  check(graph(backup + 'main') === rightThree && graph(origin + 'new') === leftTwo);
  check(local('rev-parse', origin + 'despite-failure') === leftTwo && local('rev-parse', 'refs/tags/v1') === leftOne);
  check(snapshot() === start);
}
async function main() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'alula-fetch-'));
  try {
    await exercise(tmp);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 3 });
  }
}
main().then(() => {
  console.log('PASS pinned fetch, remote picker, ref, prune, tag conflict, partial failure and history deltas');
}, () => {
  console.error('Fetch fixture failed during ' + phase);
  process.exitCode = 1;
});
