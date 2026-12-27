// Pinned extension, real Git and two local bare remotes. The host substitutes
// UI choices, branch matcher setup, version detection and event connections.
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
const ids = ['git.pushForce', 'git.pushToForce', 'git.pushWithTagsForce'];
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
    methods(repo, 'Repository', 'run', 'retryRun', 'push', 'pushFollowTags', 'isBranchProtected', 'pushTo', '_push'), '}',
    extract(center, 'PushType', 'AddRemoteItem'),
    'class Center {', methods(center, 'CommandCenter', '_push', 'pushForce', 'pushFollowTagsForce', 'pushToForce',
      'createCommand', 'showErrorNotification'), '}',
    '({ Git, Backend, Repository, RepositoryState, Center })',
  ].join('\n');
  return new vm.Script(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText);
}

function manifest() {
  for (const id of ids) {
    assert.equal(commands.find(c => c.command === id).enablement, '!operationInProgress');
    assert.equal(menus.commandPalette.find(c => c.command === id).when,
      'config.git.enabled && !git.missing && config.git.allowForcePush && gitOpenRepositoryCount != 0');
    const places = Object.keys(menus).filter(name => menus[name].some(m => m.command === id));
    assert.deepEqual(places.sort(), id === 'git.pushWithTagsForce' ? ['commandPalette'] : ['commandPalette', 'git.pullpush']);
  }
  for (const name of ['scm/title', 'scm/repository']) {
    assert(menus[name].some(m => m.submenu === 'git.pullpush'));
  }
  for (const [command, group] of [['git.pushForce', '3_push@2'], ['git.pushToForce', '3_push@4']]) {
    assert(menus['git.pullpush'].some(m => m.command === command && m.group === group && m.when === 'config.git.allowForcePush'));
  }
  for (const name of ['allowForcePush', 'useForcePushWithLease', 'useForcePushIfIncludes', 'confirmForcePush']) {
    const setting = props['git.' + name];
    assert.equal(setting.type, 'boolean');
    assert.equal(setting.default, name !== 'allowForcePush');
    assert.equal(setting.scope, undefined);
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
    return { dir, read, branch: ref => read('refs/heads/' + ref), tag: ref => read('refs/tags/' + ref) };
  }
  const left = bare('origin'), right = bare('backup');
  const second = path.join(tmp, 'other');
  git(tmp, 'clone', '-q', '--no-hardlinks', left.dir, second);
  function compete() {
    git(second, 'commit', '--allow-empty', '-qm', 'competing');
    git(second, 'push', '-q', 'origin', 'main');
    return git(second, 'rev-parse', 'HEAD');
  }
  local('fetch', '-q', '--all');
  local('branch', '--set-upstream-to=origin/main', 'main');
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
  return { root, local, left, right, base, compete, advance, snapshot, run: args => run(root, args) };
}

async function host({ root, run }) {
  const registry = new Map(), updates = [], settings = {};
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
      return {
        get: name => settings[name] ?? props['git.' + name]?.default,
        update(name, value, global) {
          updates.push([name, value, global]);
          settings[name] = value;
        },
      };
    } },
    window: {
      showQuickPick(items, { placeHolder }) {
        events.push('picker');
        choices.push({ placeHolder, items: Array.from(items, i => [i.label, i.description]) });
        return items.find(i => i.label === pick.remote);
      },
      showInformationMessage(text) { success.push(text); },
      showWarningMessage(text, ...args) {
        events.push('warning');
        warnings.push([text, ...args]);
        pick.whilePrompt?.();
        return pick.warning;
      },
      showErrorMessage(text, ...args) { errors.push([text, ...args]); },
    },
    cp: { spawn(_, args, options) {
      assert.equal(options.cwd, root);
      if (args[0] === 'push') {
        assert(args.slice(1).every(a => [
          '--force-with-lease', '--force-if-includes', '--force', '--follow-tags',
          'origin', 'backup', 'main', 'main:main', 'main:release',
        ].includes(a)));
        calls.push(args.join(' '));
      }
      return run(Array.from(args));
    } },
    exec: child => child,
  }, { contextCodeGeneration: { strings: false, wasm: false } });
  const git = Object.assign(new Git(), { path: 'fixture', env: {}, commandsToLog: [], userAgent: 'test',
    log: noop, compareGitVersionTo: version => pick.oldGit && version === '2.30' ? -1 : 1 });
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
    branchProtection: new Map([['', [{ include: branch => branch === 'main' }]]]),
    optimisticUpdateEnabled: () => false,
    async updateModelState() { this.HEAD = await backend.getBranch('main'); },
  });
  repo.listen();
  const center = Object.assign(new Center(), {
    logger, model: { getRepository: item => item === repo ? item : undefined },
    telemetryReporter: { sendTelemetryEvent: noop }, addRemote: () => { events.push('add'); },
    publish: () => events.push('publish'),
  });
  const execute = {};
  for (const id of ids) {
    const { key, options } = registry.get(id);
    assert(options.repository);
    const dispatch = center.createCommand(id, key, center[key], options);
    execute[key] = (...args) => dispatch(repo, ...args);
  }
  return { ...execute, repo, calls, results, success, warnings, errors, choices, events, pick, updates, settings };
}

async function exercise(tmp) {
  const fixture = setup(tmp);
  const { local, left, right, base, compete, advance, snapshot } = fixture;
  const start = snapshot(), tip = advance('local');
  const h = await host(fixture);
  const { repo, calls, pick, warnings, choices, errors, settings, results } = h;
  await repo.updateModelState();
  assert(repo.isBranchProtected());
  const remotes = repo.remotes;
  assert.deepEqual(Array.from(remotes, r => r.name), ['origin', 'backup']);
  repo.remotes = [];
  pick.warning = 'Add Remote';
  await h.pushForce();
  assert.deepEqual(h.events, ['warning', 'add']);
  repo.remotes = remotes;
  pick.warning = undefined;
  await h.pushForce();
  await h.pushToForce();
  await h.pushFollowTagsForce();
  assert.equal(errors.length, 3);
  assert(errors.every(([message]) => message.includes('git.allowForcePush')));
  assert.equal(calls.length, 0);
  assert.equal(choices.length, 0);

  settings.allowForcePush = true;
  await h.pushToForce();
  const [message, options, yes, always] = warnings.at(-1);
  assert.match(message, /overwrite changes made by others/);
  assert.equal(options.modal, true);
  assert.deepEqual([yes, always], ['OK', "OK, Don't Ask Again"]);
  assert.equal(choices.length, 0);
  pick.warning = yes;
  await h.pushToForce();
  assert.deepEqual(h.events.slice(-2), ['warning', 'picker']);
  assert.deepEqual(choices.at(-1).items.map(([name]) => name), ['origin', 'backup', '$(plus) Add a new remote...']);
  assert.equal(calls.length, 0);
  assert.equal(left.branch('main'), base);
  assert.equal(right.branch('main'), base);

  // A different clone updates the same branch while the dialog is open.
  // A protected current branch does not trigger any additional prompt here.
  let competing;
  pick.whilePrompt = () => { competing = compete(); };
  const before = warnings.length;
  await h.pushForce();
  delete pick.whilePrompt;
  assert.equal(warnings.length, before + 1);
  assert.equal(local('rev-parse', 'origin/main'), base);
  assert.notEqual(competing, base);
  const lease = 'push --force-with-lease', both = lease + ' --force-if-includes';
  function rejected(attempt, command, code, diagnostic) {
    assert.equal(calls.length, attempt);
    assert.equal(calls.at(-1), command);
    assert.equal(results.at(-1).error.gitErrorCode, code);
    assert.match(results.at(-1).error.stderr, diagnostic);
    const [text] = errors.at(-1);
    assert.match(text, /Try running "Pull" first/);
    assert.equal(text.includes("Can't force push"), code !== 'PushRejected');
    assert.equal(left.branch('main'), competing);
    assert.equal(local('rev-parse', 'HEAD'), tip);
  }
  // With both settings enabled Git's stale info falls through to PushRejected.
  rejected(1, both + ' origin main:main', 'PushRejected', /stale info/);
  settings.useForcePushIfIncludes = false;
  await h.pushForce();
  rejected(2, lease + ' origin main:main', 'ForcePushWithLeaseRejected', /stale info/);

  // Refreshing the tracking ref does not include the competing commit locally.
  local('fetch', '-q', 'origin');
  assert.equal(local('rev-parse', 'origin/main'), competing);
  settings.useForcePushIfIncludes = true;
  await h.pushForce();
  rejected(3, both + ' origin main:main', 'ForcePushWithLeaseIfIncludesRejected', /remote ref updated since checkout/);

  // A new, explicitly confirmed lease-only action now overwrites this fixture.
  settings.useForcePushIfIncludes = false;
  pick.warning = always;
  await h.pushForce();
  assert.deepEqual(h.updates, [['confirmForcePush', false, true]]);
  assert.equal(calls.length, 4);
  assert.equal(calls.at(-1), lease + ' origin main:main');
  assert.equal(left.branch('main'), tip);
  const remembered = warnings.length;
  pick.warning = undefined;
  settings.useForcePushIfIncludes = true;
  pick.oldGit = true;
  await h.pushToForce('backup', 'main:release');
  assert.equal(calls.at(-1), lease + ' backup main:release');
  assert.equal(right.branch('release'), tip);
  pick.oldGit = false;

  const next = advance('tagged');
  local('tag', '-a', 'annotated', '-m', 'release');
  local('tag', 'light');
  await repo.updateModelState();
  await h.pushFollowTagsForce();
  assert.equal(calls.at(-1), both + ' --follow-tags');
  assert.equal(left.branch('main'), next);
  assert.equal(left.tag('annotated'), local('rev-parse', 'refs/tags/annotated'));
  assert.equal(left.tag('light'), '');
  assert.equal(right.tag('annotated'), '');

  settings.useForcePushWithLease = false;
  pick.remote = 'backup';
  await h.pushToForce();
  assert.equal(calls.at(-1), 'push --force backup main');
  assert.equal(right.branch('main'), next);
  assert.equal(repo.HEAD.upstream.remote, 'origin');
  settings.useForcePushIfIncludes = false;
  fs.writeFileSync(path.join(right.dir, 'hooks', 'pre-receive'),
    '#!/bin/sh\necho "protected branch" >&2\nexit 1\n', { mode: 0o755 });
  advance('blocked');
  await repo.updateModelState();
  await h.pushToForce('backup', 'main');
  assert.equal(calls.length, 8);
  assert.equal(calls.at(-1), 'push --force backup main');
  assert.equal(results.at(-1).error.gitErrorCode, 'PushRejected');
  assert.match(results.at(-1).error.stderr, /protected branch/);
  assert.equal(right.branch('main'), next);
  assert.equal(left.branch('main'), next);
  assert.equal(warnings.length, remembered);
  assert.equal(errors.length, 7);
  assert(results.every(e => e.operation.kind === 'Push' && e.operation.remote && !e.operation.retry));
  assert.equal(snapshot(), start);
  console.log(JSON.stringify({ calls, failures: results.filter(e => e.error).map(e => e.error.gitErrorCode) }));
}

async function main() {
  manifest();
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'alula-force-'));
  try {
    await exercise(tmp);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 3 });
  }
}
main().then(() => {
  console.log('PASS pinned force push gates, confirmation, two-clone leases, includes, tags, protection and recovery');
}, error => {
  console.error(error);
  process.exitCode = 1;
});
