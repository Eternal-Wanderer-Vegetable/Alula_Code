// Pinned Git and Git Base commands with a mock picker host and real local Git.
// Remote URLs containing synthetic userinfo are intercepted before any spawn.
const fs = require('node:fs');
const path = require('node:path');
const os = require('node:os');
const vm = require('node:vm');
const { spawnSync } = require('node:child_process');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
let phase = 'reference';
function check(condition) {
  if (!condition) throw new Error('Fixture assertion failed');
}
function source(file) {
  const text = fs.readFileSync(path.join(ref, 'extensions', file + '.ts'), 'utf8');
  return ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isInterfaceDeclaration(n) && !ts.isTypeAliasDeclaration(n) &&
    (!ts.isFunctionDeclaration(n) || n.body) &&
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
  const cli = source('git/src/git'), repo = source('git/src/repository'), center = source('git/src/commands');
  const code = [
    extract(source('git/src/util'), 'assign'),
    extract(source('git/src/api/git.constants'), 'GitErrorCodes'),
    extract(source('git/src/operation'), 'OperationKind', 'Operation'),
    extract(cli, 'GitConfigParser', 'parseGitRemotes', 'GitError', 'getGitErrorCode', 'sanitizePath'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'addRemote', 'removeRemote', 'fetch',
      'getRemotes', 'getRemotesFS', 'getRemotesGit'), '}',
    extract(repo, 'RepositoryState'),
    'class Repository {', methods(repo, 'Repository', 'remotes', 'HEAD', 'refs', 'addRemote', 'removeRemote',
      'fetch', '_fetch', 'run', 'retryRun', '_updateModelState'), '}',
    'const picker = (() => {',
    extract(source('git-base/src/remoteSource'), 'getQuickPickResult', 'RemoteSourceProviderQuickPick',
      'pickProviderSource', 'pickRemoteSource'), 'return pickRemoteSource; })();',
    'const GitBaseApi = { getAPI: () => ({ pickRemoteSource: opts => picker(model, opts) }) };',
    extract(source('git/src/remoteSource'), 'pickRemoteSource'),
    extract(center, 'RemoteItem', 'sanitizeRemoteName'),
    'class Center {', methods(center, 'CommandCenter', 'addRemote', 'removeRemote', 'createCommand', 'showErrorNotification'), '}',
    '({ Git, Backend, Repository, RepositoryState, Center, sanitizeRemoteName })',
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
    GIT_ALLOW_PROTOCOL: 'file', LC_ALL: 'C', GIT_AUTHOR_NAME: 'Fixture', GIT_COMMITTER_NAME: 'Fixture',
    GIT_AUTHOR_EMAIL: 'demo@example.invalid', GIT_COMMITTER_EMAIL: 'demo@example.invalid',
  };
  for (const key of ['SYSTEMROOT', 'COMSPEC', 'WINDIR']) if (process.env[key]) env[key] = process.env[key];
  const run = (cwd, args) => {
    const result = spawnSync('git', args, { cwd, env, windowsHide: true, timeout: 15000, input: '', encoding: 'utf8' });
    check(Number.isInteger(result.status));
    return { exitCode: result.status, stdout: result.stdout, stderr: result.stderr };
  };
  const git = (cwd, ...args) => {
    const result = run(cwd, args);
    check(!result.exitCode);
    return result.stdout.trim();
  };
  const root = path.join(tmp, 'work');
  git(tmp, 'init', '-q', '-b', 'main', root);
  const bare = name => {
    const dir = path.join(tmp, name);
    git(tmp, 'init', '-q', '--bare', '-b', 'main', dir);
    const tree = git(dir, 'mktree');
    git(dir, 'update-ref', 'refs/heads/main', git(dir, 'commit-tree', tree, '-m', name));
    return dir.split(path.sep).join('/');
  };
  return { root, first: bare('一 😀.git'), second: bare('two.git'),
    cli: (...args) => git(root, ...args), run: args => run(root, args) };
}

async function exercise(tmp) {
  check(ref && fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim() === '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
  const manifest = JSON.parse(fs.readFileSync(path.join(ref, 'extensions/git/package.json'), 'utf8')).contributes;
  const ids = ['git.addRemote', 'git.removeRemote'];
  check(!manifest.commands.some(c => /renameRemote|listRemotes/i.test(c.command)));
  check(manifest.menus['git.remotes'].map(item => item.command).join() === ids.join());
  for (const menu of ['scm/title', 'scm/repository']) {
    check(manifest.menus[menu].some(item => item.submenu === 'git.remotes' && item.when === 'scmProvider == git'));
  }
  for (const id of ids) {
    check(manifest.commands.some(c => c.command === id && c.enablement === '!operationInProgress'));
    check(manifest.menus.commandPalette.some(c => c.command === id &&
      c.when === 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0'));
  }
  phase = 'local repositories';
  const { root, first, second, cli, run } = setup(tmp);
  const commonPath = path.join(root, '.git');
  const config = path.join(commonPath, 'config');
  const snapshot = () => fs.readFileSync(config, 'utf8');
  const synthetic = 'https://sample:placeholder@example.invalid/demo';
  const calls = [], refresh = [], errors = [], actions = new Map(), events = [];
  let input, invalid, displayed, source, logged = false, blockedRead = false;
  const provider = { name: 'Fixture', getRemoteSources: () => [{ name: 'Mirror', url: [first, second] }] };
  const empty = () => {};
  const logger = { trace: empty, warn: empty, info: empty, error: empty };
  const { Git, Backend, Repository, RepositoryState, Center, sanitizeRemoteName } = load({
    path, process: { env: {} }, console: logger, QuickPickItemKind: { Separator: -1 },
    command: (id, options) => (_, key) => { actions.set(id, { key, options }); },
    throttle() {}, debounce: () => empty, CancellationError: class extends Error {},
    model: { getRemoteProviders: () => input.provider ? [provider] : [] },
    Uri: { file: fsPath => ({ fsPath }) }, l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
    workspace: { getConfiguration: () => ({ get: key => manifest.configuration.properties['git.' + key]?.default }) },
    fs: { readFile(file) {
      check(file === config);
      if (blockedRead) throw new Error('Fixture read failure');
      return snapshot();
    } },
    cp: { spawn(bin, args, options) {
      check(bin === 'mock/git' && options.cwd === root);
      calls.push(args.join('|'));
      if (args.includes(synthetic) || args.includes('')) {
        return { exitCode: 1, stdout: '', stderr: 'error: synthetic rejection' };
      }
      return run(Array.from(args));
    } },
    exec: child => child,
    window: {
      createQuickPick() {
        return {
          onDidAccept(fn) { this.accept = fn; return { dispose: empty }; },
          onDidHide(fn) { this.cancel = fn; return { dispose: empty }; },
          onDidChangeValue(fn) { this.change = fn; },
          show() {
            if (!this.accept) return;
            if (this.change) {
              source = this.placeholder;
              if (input.url === undefined && !input.provider) return this.cancel();
              this.change(input.url);
              const item = input.provider ? this.items.find(item => item.provider) : this.items[0];
              if (input.provider) check(item.label === 'Add remote from Fixture');
              else check(item.label === 'Add remote from URL' && item.description === input.url && item.alwaysShow);
              this.selectedItems = [item];
            } else {
              this.selectedItems = [this.items[0]];
            }
            this.accept();
          },
          hide() {}, dispose() {},
        };
      },
      showInputBox(options) {
        check(options.placeHolder === 'Remote name' && options.prompt === 'Please provide a remote name');
        check(options.ignoreFocusOut && options.value === undefined);
        if (input.name === undefined) return;
        invalid = options.validateInput(input.name);
        return invalid ? undefined : input.name;
      },
      showQuickPick(items, options) {
        if (options.placeHolder === 'Choose a URL to clone from.') return items[input.index];
        check(options.placeHolder === 'Pick a remote to remove');
        displayed = items.map(item => [item.label, item.description]);
        return items.find(item => item.remoteName === input.remove);
      },
      showErrorMessage(message, options, ...choices) { errors.push({ message, options, choices }); },
    },
  });
  const git = Object.assign(new Git(), {
    path: 'mock/git', userAgent: 'fixture', env: {}, commandsToLog: [],
    log(line) { if (line.includes(synthetic)) logged = true; },
  });
  const backend = Object.assign(new Backend(), {
    git, logger, repositoryRoot: root, dotGit: { commonPath },
    getHEADRef: () => ({ name: 'main', upstream: cli('for-each-ref', '--format=%(upstream:short)', 'refs/heads/main') }),
    getWorktrees: () => [], getSubmodules: () => [],
  });
  const repo = Object.assign(new Repository(), {
    root, repository: backend, state: RepositoryState.Idle, repositoryCache: { update: empty },
    _operations: { start: empty, end: empty }, _onRunOperation: { fire: kind => events.push(kind) },
    _onDidRunOperation: { fire: empty }, _sourceControl: {}, optimisticUpdateEnabled: () => false,
    updateModelState() { return this._updateModelState(); }, _onDidChangeStatus: { fire: () => refresh.push(repo.remotes.length) },
    getRebaseCommit: empty, isMergeInProgress: empty, isCherryPickInProgress: empty,
    getInputTemplate: empty, initIsUsingVirtualFileSystem: empty, _updateResourceGroupsState: empty,
    getStatus: empty, getRefs: () => cli('for-each-ref', '--format=%(refname)', 'refs/remotes').split('\n').filter(Boolean),
  });
  const center = Object.assign(new Center(), {
    logger, model: { getRepository: item => item === repo ? item : undefined },
    telemetryReporter: { sendTelemetryEvent: empty },
  });
  const [add, remove] = ids.map(id => {
    const { key, options } = actions.get(id);
    const invoke = center.createCommand(id, key, center[key], options);
    return values => { input = values; invalid = undefined; return invoke(repo); };
  });
  function expectError() {
    check(errors.length === 1);
    const notice = errors.pop();
    check(notice.options.modal && notice.message.startsWith('Git: '));
    check(notice.choices.join() === 'Open Git Log,Show Command Output');
  }
  phase = 'empty and cancellation';
  await repo.updateModelState();
  await remove({});
  check(errors.pop().message === 'Your repository has no remotes.');
  const before = snapshot();
  await add({});
  check(source === 'Provide repository URL');
  await add({ url: first });
  await add({ url: first, name: '  ' });
  check(invalid === 'Remote name format invalid');
  await add({ provider: true });
  check(source === 'Provide repository URL or pick a repository source.');
  check(!calls.length && !errors.length && snapshot() === before);
  check(sanitizeRemoteName(' a b..c.lock ') === 'a-b-c-');
  check(sanitizeRemoteName('-x?') === '-x?');

  phase = 'add and fetch';
  check(await add({ url: '  ' + first + '  ', name: 'origin' }) === 'origin');
  check(calls.join() === 'remote|add|origin|' + first + ',fetch|origin');
  check(events.join() === 'Remote,Fetch' && refresh.join() === '0,1,1');
  check(repo.remotes[0].fetchUrl === first && repo.refs.includes('refs/remotes/origin/main'));
  await remove({});
  check(displayed.length === 1 && displayed[0].join() === '$(cloud) origin,' + first && calls.length === 2);
  check(await add({ provider: true, index: 1, name: ' mirror one ' }) === 'mirror-one');
  check(calls.slice(2).join() === 'remote|add|mirror-one|' + second + ',fetch|mirror-one');
  check(repo.refs.includes('refs/remotes/mirror-one/main'));
  cli('update-ref', 'refs/heads/main', 'refs/remotes/origin/main');
  cli('branch', '--set-upstream-to=origin/main', 'main');
  cli('config', 'remote.origin.pushurl', second);
  cli('config', 'remote.mirror-one.pushurl', 'no_push');
  await repo.updateModelState();
  check(repo.HEAD.upstream === 'origin/main');
  check(repo.remotes[0].pushUrl === second && repo.remotes[1].isReadOnly);
  const mirrorConfig = () => cli('config', '--get-regexp', '^remote\\.mirror-one\\.');
  const configBefore = snapshot(), savedMirror = mirrorConfig();
  await remove({});
  check(displayed.length === 2 && displayed[0].join() === '$(cloud) origin,' + first);
  check(displayed[1].join() === '$(cloud) mirror-one,' + second);

  phase = 'invalid names and collisions';
  await add({ url: second, name: 'origin' });
  check(invalid === 'Remote "origin" already exists.' && calls.length === 4);
  await add({ url: first, name: 'mirror one' });
  check(invalid === null && calls.at(-1) === 'remote|add|mirror-one|' + first);
  expectError();
  await add({ url: second, name: 'bad?' });
  check(invalid === null);
  expectError();
  check(snapshot() === configBefore && repo.HEAD.upstream === 'origin/main');

  phase = 'locked configuration';
  const lock = config + '.lock';
  fs.writeFileSync(lock, 'held', { flag: 'wx' });
  try {
    const count = refresh.length;
    await add({ url: first, name: 'locked' });
    expectError();
    check(snapshot() === configBefore && refresh.length === count + 1);
    await remove({ remove: 'origin' });
    expectError();
    check(snapshot() === configBefore && refresh.length === count + 2);
    check(fs.readFileSync(lock, 'utf8') === 'held' && repo.remotes.length === 2);
  } finally {
    fs.unlinkSync(lock);
  }

  phase = 'removal and upstream';
  await repo.fetch({ remote: 'origin' });
  check(repo.HEAD.upstream === 'origin/main' && repo.refs.includes('refs/remotes/origin/main'));
  const count = calls.length;
  await remove({ remove: 'origin' });
  check(calls.length === count + 1 && calls.at(-1) === 'remote|remove|origin');
  check(!errors.length && !repo.HEAD.upstream && !repo.refs.some(ref => ref.startsWith('refs/remotes/origin/')));
  check(repo.refs.includes('refs/remotes/mirror-one/main') && mirrorConfig() === savedMirror);
  check(repo.remotes.length === 1 && repo.remotes[0].name === 'mirror-one');
  blockedRead = true;
  const fallback = await backend.getRemotes();
  blockedRead = false;
  check(calls.at(-1) === 'remote|--verbose' && fallback.length === 1 && fallback[0].isReadOnly);

  phase = 'fetch failure after successful add';
  const absent = path.join(tmp, 'absent.git').split(path.sep).join('/');
  await add({ url: absent, name: 'absent' });
  expectError();
  check(calls.at(-1) === 'fetch|absent' && repo.remotes.find(r => r.name === 'absent').fetchUrl === absent);
  check(!repo.refs.some(ref => ref.startsWith('refs/remotes/absent/')));
  await remove({ remove: 'absent' });
  check(!errors.length && mirrorConfig() === savedMirror);

  phase = 'URL input boundaries';
  const clean = snapshot();
  await add({ url: '   ', name: 'blank' });
  expectError();
  check(calls.at(-1) === 'remote|add|blank|' && snapshot() === clean);
  await add({ url: synthetic, name: 'mock' });
  expectError();
  check(logged && snapshot() === clean); // upstream log receives the unredacted argument
}
async function main() {
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'alula-remote-'));
  try {
    await exercise(tmp);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 3 });
  }
}
main().then(() => {
  console.log('PASS pinned remote pickers, add and fetch, locked config, removal, upstream and logging boundary');
}, () => {
  console.error('Remote fixture failed during ' + phase);
  process.exitCode = 1;
});
