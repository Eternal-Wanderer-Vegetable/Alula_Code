// Pinned extension, real Git and two local bare remotes. The host substitutes
// UI choices, history metadata, matcher setup and event connections.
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
const ids = ['git.deleteRemoteBranch', 'git.deleteRemoteTag', 'git.graph.deleteBranch'];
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
    extract(source('util'), 'assign', 'dispose', 'done', 'minute', 'hour', 'day', 'week', 'month', 'year', 'fromNow'),
    extract(source('decorators'), 'decorate', '_throttle', 'throttle'),
    extract(source('api/git.constants'), 'GitErrorCodes', 'RefType'),
    extract(source('operation'), 'OperationKind', 'Operation'),
    extract(cli, 'GitConfigParser', 'parseGitRemotes', 'GitError', 'getGitErrorCode', 'sanitizePath',
      'REFS_FORMAT', 'REFS_WITH_DETAILS_FORMAT', 'parseRefs'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'getBranch', 'getRefs', 'getRemoteRefs',
      'deleteRemoteRef', 'getRemotes', 'getRemotesFS', 'getRemotesGit'), '}',
    extract(repo, 'RepositoryState', 'timeout'),
    'class Repository {', methods(repo, 'Repository', 'run', 'retryRun', 'isBranchProtected',
      'getRefs', 'getRemoteRefs', 'deleteRemoteRef'), '}',
    extract(center, 'RefItemSeparator', 'RefItem', 'BranchItem', 'BranchDeleteItem', 'RemoteItem',
      'RemoteTagDeleteItem', 'RefProcessor', 'RefItemsProcessor'),
    'class Center {', methods(center, 'CommandCenter', 'deleteRemoteBranch', 'deleteBranch2', '_deleteBranch',
      'pickRef', 'deleteRemoteTag', 'createCommand', 'showErrorNotification'), '}',
    '({ Git, Backend, Repository, RepositoryState, Center })',
  ].join('\n');
  return new vm.Script(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText);
}

function manifest() {
  const [branch, tag, graph] = ids;
  for (const id of ids) {
    assert.equal(commands.find(c => c.command === id).enablement, '!operationInProgress');
    assert.equal(menus.commandPalette.find(c => c.command === id).when, id === graph ? 'false' :
      'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0');
  }
  for (const [command, menu, group] of [[branch, 'git.branch', '3_modify@3'], [tag, 'git.tags', '1_tags@3']]) {
    assert(menus[menu].some(m => m.command === command && m.group === group));
    for (const name of ['scm/title', 'scm/repository']) {
      assert(menus[name].some(m => m.submenu === menu && m.when === 'scmProvider == git'));
    }
  }
  const graphItem = menus['scm/historyItemRef/context'].find(m => m.command === graph);
  assert.equal(graphItem.group, '2_branch@2');
  assert.equal(graphItem.when, 'scmProvider == git && scmHistoryItemRef =~ /^refs\\/heads\\/|^refs\\/remotes\\//');
  assert.equal(props['git.showReferenceDetails'].default, true);
  assert.equal(props['git.branchSortOrder'].default, 'committerdate');
  assert.equal(props['git.commitShortHashLength'].default, 7);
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
  for (const name of ['topic/one', 'same', 'blocked', 'graph', 'race', 'gone']) local('branch', name);
  local('tag', '-a', 'same', '-m', 'same as branch');
  local('tag', '-a', 'release/v1', '-m', 'annotated');
  local('tag', 'light');
  function bare(name) {
    const dir = path.join(tmp, name + '.git').split(path.sep).join('/');
    git(tmp, 'clone', '-q', '--bare', '--no-hardlinks', root, dir);
    local('remote', 'add', name, dir);
    const read = ref => git(dir, 'for-each-ref', '--format=%(objectname)', ref);
    return { dir, write: (ref, oid) => git(dir, 'update-ref', ref, oid), branch: ref => read('refs/heads/' + ref), tag: ref => read('refs/tags/' + ref) };
  }
  const left = bare('origin'), right = bare('backup');
  local('fetch', '-q', '--all');
  local('branch', '--set-upstream-to=origin/main', 'main');
  for (const remote of ['origin', 'backup']) local('remote', 'set-head', remote, 'main');
  const newer = git(left.dir, 'commit-tree', base + '^{tree}', '-p', base, '-m', 'new tip');
  const tracking = name => local('for-each-ref', '--format=%(objectname)', 'refs/remotes/' + name);
  const snapshot = () => local('for-each-ref', '--format=%(refname) %(objectname)', 'refs/heads', 'refs/tags');
  function dispatch(args) {
    assert(['push', 'ls-remote', 'for-each-ref', 'remote', 'rev-parse', 'config'].includes(args[0]), args[0]);
    if (args[0] === 'push' || args[0] === 'ls-remote') {
      const remote = args[0] === 'push' ? args[1] : args.at(-1);
      assert(['origin', 'backup'].includes(remote));
      const expected = remote === 'origin' ? left.dir : right.dir;
      assert.equal(local('remote', 'get-url', '--push', '--all', remote), expected);
      assert.equal(local('remote', 'get-url', '--all', remote), expected);
      if (args[0] === 'push') {
        assert.equal(args.length, 4);
        assert.equal(args[2], '--delete');
        assert(['topic/one', 'same', 'blocked', 'graph', 'race', 'gone', 'release/v1', 'light'].includes(args[3]));
      }
    }
    return run(root, args);
  }
  return { root, local, left, right, base, newer, snapshot, tracking, run: dispatch };
}

async function host({ root, run }) {
  const registry = new Map(), settings = {};
  const calls = [], results = [], info = [], warnings = [], errors = [], choices = [];
  const pick = {}, noop = () => {};
  const logger = { trace: noop, warn: noop, info: noop, error: noop };
  function select(items, placeHolder, field) {
    choices.push({ placeHolder, items: Array.from(items, i => [i.label, i.description]) });
    const item = items.find(i => pick[field] && i[field] === pick[field]);
    if (item) pick.beforeAccept?.();
    return item;
  }
  const { Git, Backend, Repository, RepositoryState, Center } = compile().runInNewContext({
    isWindows: process.platform === 'win32', isMacintosh: process.platform === 'darwin',
    fs: { readFile: fs.promises.readFile }, path, command: (id, options) => (_, key) => { registry.set(id, { key, options }); },
    QuickPickItemKind: { Separator: -1 },
    process: { env: {} }, console: logger, setTimeout, commands: { executeCommand: noop },
    Uri: { file: fsPath => ({ fsPath }) }, CancellationError: class extends Error {},
    l10n: { t: (text, ...args) => text.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
    workspace: { getConfiguration(section) {
      assert.equal(section, 'git');
      return { get: name => settings[name] ?? props['git.' + name]?.default };
    } },
    window: {
      createQuickPick() {
        return {
          show() { assert(this.busy && this.sortByLabel === false); },
          onDidHide(hide) { this.hide = hide; return { dispose: noop }; },
          onDidAccept(accept) {
            assert.equal(this.busy, false);
            const item = select(this.items, this.placeholder, 'refName');
            this.activeItems = item ? [item] : [];
            if (item) accept(); else this.hide();
            return { dispose: noop };
          },
          dispose: noop,
        };
      },
      async showQuickPick(items, { placeHolder }) {
        return select(await items, placeHolder, placeHolder.startsWith('Select a remote to delete') ? 'remoteName' : 'refName');
      },
      showInformationMessage(text) { info.push(text); },
      showWarningMessage(text) { warnings.push(text); },
      showErrorMessage(text, ...args) { errors.push([text, ...args]); },
    },
    cp: { spawn(_, args, options) {
      assert.equal(options.cwd, root);
      calls.push(args.join(' '));
      return run(Array.from(args));
    } },
    exec: child => child,
  }, { contextCodeGeneration: { strings: false, wasm: false } });
  const git = Object.assign(new Git(), { path: 'fixture', env: {}, commandsToLog: [], userAgent: 'test',
    log: noop, compareGitVersionTo: () => 1 });
  const backend = Object.assign(new Backend(), { git, _git: git, root, repositoryRoot: root, logger,
    dotGit: { path: path.join(root, '.git') } });
  const repo = Object.assign(new Repository(), {
    state: RepositoryState.Idle, repository: backend, root,
    remotes: await backend.getRemotes(),
    historyProvider: { currentHistoryItemRef: { id: 'refs/heads/main' },
      currentHistoryItemRemoteRef: { id: 'refs/remotes/origin/main' } },
    _operations: { start: noop, end: noop }, _onRunOperation: { fire: noop },
    _onDidRunOperation: { fire: e => results.push(e) },
    branchProtection: new Map([['', [{ include: name => name === 'blocked' }]]]),
    optimisticUpdateEnabled: () => false,
    async updateModelState() { this.HEAD = await backend.getBranch('main'); },
  });
  await repo.updateModelState();
  const center = Object.assign(new Center(), {
    logger, model: { getRepository: item => item === repo ? item : undefined },
    telemetryReporter: { sendTelemetryEvent: noop },
  });
  const execute = {};
  for (const id of ids) {
    const { key, options } = registry.get(id);
    assert(options.repository);
    const dispatch = center.createCommand(id, key, center[key], options);
    execute[key] = (...args) => dispatch(repo, ...args);
  }
  return { ...execute, repo, calls, results, info, warnings, errors, choices, pick, settings };
}

async function exercise(tmp) {
  const fixture = setup(tmp);
  const { local, left, right, base, newer, tracking, snapshot } = fixture;
  const original = snapshot();
  const h = await host(fixture);
  const { repo, calls, results, errors, choices, pick } = h;
  const pushes = () => calls.filter(c => c.startsWith('push '));
  const remotes = repo.remotes;
  const annotated = local('rev-parse', 'refs/tags/release/v1');
  const same = local('rev-parse', 'refs/tags/same');
  assert.notEqual(annotated, base);
  repo.remotes = [{ name: 'readonly', fetchUrl: left.dir }];
  await h.deleteRemoteTag();
  assert.equal(errors.pop()[0], 'Your repository has no remotes configured to push to.');
  repo.remotes = remotes;
  await h.deleteRemoteTag(); // cancel remote
  assert.equal(choices.at(-1).placeHolder, 'Select a remote to delete a tag from');
  assert.deepEqual(choices.at(-1).items, [['$(cloud) origin', left.dir], ['$(cloud) backup', right.dir]]);
  assert(!calls.some(c => c.startsWith('ls-remote')));
  pick.remoteName = 'backup';
  await h.deleteRemoteTag(); // cancel after listing remote tags
  assert.equal(calls.at(-1), 'ls-remote --tags backup');
  assert.equal(choices.at(-1).placeHolder, 'Select a remote tag to delete');
  assert.deepEqual(choices.at(-1).items, [
    ['$(tag) light', 'Remote tag at ' + base.slice(0, 7)],
    ['$(tag) release/v1', 'Remote tag at ' + annotated.slice(0, 7)],
    ['$(tag) same', 'Remote tag at ' + same.slice(0, 7)],
  ]);

  await h.deleteRemoteBranch(); // cancel tracking ref picker
  assert.match(calls.at(-1), /^for-each-ref --sort -committerdate .* refs\/remotes$/);
  assert.equal(choices.at(-1).placeHolder, 'Select a remote branch to delete');
  const labels = choices.at(-1).items.map(([label]) => label);
  assert.equal(labels[0], 'remote branches');
  for (const name of ['origin/HEAD', 'origin/main']) assert(!labels.includes('$(cloud) ' + name));
  for (const name of ['backup/HEAD', 'backup/main', 'backup/topic/one', 'origin/topic/one', 'origin/blocked']) {
    assert(labels.includes('$(cloud) ' + name), name);
  }
  function graph(name) {
    const id = 'refs/remotes/' + name;
    return h.deleteBranch2({ references: [{ id, name }] }, id);
  }
  await graph('origin/main');
  assert.deepEqual(h.info, ['The remote branch of the active branch cannot be deleted.']);
  assert.equal(pushes().length, 0);

  function failure(expected) {
    const [message, options, log, output] = errors.at(-1);
    assert(options.modal);
    assert.match(message, /^Git: /);
    assert.deepEqual([log, output], ['Open Git Log', 'Show Command Output']);
    assert.match(results.at(-1).error.stderr, expected);
  }
  // Both commands send a short ref. Git will reject it when the remote
  // has a branch and a tag of that name.
  pick.refName = 'backup/same';
  await h.deleteRemoteBranch();
  failure(/matches more than one/);
  pick.refName = 'same';
  await h.deleteRemoteTag();
  failure(/matches more than one/);
  assert.deepEqual(pushes(), ['push backup --delete same', 'push backup --delete same']);
  for (const remote of [left, right]) {
    assert.equal(remote.branch('same'), base);
    assert.equal(remote.tag('same'), same);
  }

  pick.refName = 'backup/topic/one';
  await h.deleteRemoteBranch();
  assert.equal(pushes().at(-1), 'push backup --delete topic/one');
  assert.equal(right.branch('topic/one'), '');
  assert.equal(tracking('backup/topic/one'), '');
  assert.equal(left.branch('topic/one'), base);
  assert.equal(tracking('origin/topic/one'), base);
  pick.refName = 'release/v1';
  await h.deleteRemoteTag();
  assert.equal(pushes().at(-1), 'push backup --delete release/v1');
  assert.equal(right.tag('release/v1'), '');
  assert.equal(left.tag('release/v1'), annotated);
  const count = choices.length;
  await graph('origin/graph');
  assert.equal(choices.length, count);
  assert.equal(pushes().at(-1), 'push origin --delete graph');
  assert.equal(left.branch('graph'), '');
  assert.equal(right.branch('graph'), base);

  // Move the branch between listing and selection. The pinned command does
  // not use a lease and therefore removes the new tip as well.
  pick.refName = 'origin/race';
  pick.beforeAccept = () => {
    left.write('refs/heads/race', newer);
    assert.equal(left.branch('race'), newer);
    assert.equal(tracking('origin/race'), base);
  };
  await h.deleteRemoteBranch();
  delete pick.beforeAccept;
  assert.equal(pushes().at(-1), 'push origin --delete race');
  assert.equal(left.branch('race'), '');
  assert.equal(tracking('origin/race'), '');

  const zero = '0'.repeat(40);
  left.write('refs/heads/gone', zero);
  pick.refName = 'origin/gone';
  await h.deleteRemoteBranch();
  failure(/remote ref does not exist/);
  assert.equal(tracking('origin/gone'), base);
  // A settings-protected branch is still listed. The server hook rejects it.
  assert(repo.isBranchProtected({ name: 'blocked' }));
  fs.writeFileSync(path.join(left.dir, 'hooks', 'pre-receive'),
    '#!/bin/sh\necho "protected branch" >&2\nexit 1\n', { mode: 0o755 });
  pick.refName = 'origin/blocked';
  await h.deleteRemoteBranch();
  failure(/protected branch/);
  assert.equal(left.branch('blocked'), base);
  assert.equal(tracking('origin/blocked'), base);
  assert.equal(errors.length, 4);

  // One push-capable remote skips the first picker. The empty-state info
  // item is not a RemoteTagDeleteItem and cannot dispatch a push.
  right.write('refs/tags/light', zero);
  right.write('refs/tags/same', zero);
  repo.remotes = [remotes[1]];
  const previous = choices.length;
  await h.deleteRemoteTag();
  assert.equal(choices.length, previous + 1);
  assert.deepEqual(choices.at(-1).items, [['$(info) Remote "backup" has no tags.', undefined]]);
  assert.equal(calls.at(-1), 'ls-remote --tags backup');
  assert.equal(h.warnings.length, 0);
  assert.equal(pushes().length, 8);
  const writes = results.filter(e => !e.operation.readOnly);
  assert.equal(writes.length, pushes().length);
  assert(writes.every(e => e.operation.kind === 'DeleteRemoteRef' && e.operation.remote && !e.operation.retry));
  assert.equal(snapshot(), original);
  console.log(JSON.stringify({ pushes: pushes(), failures: errors.length, warnings: h.warnings.length }));
}

async function main() {
  manifest();
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'alula-delref-'));
  try {
    await exercise(tmp);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true, maxRetries: 3 });
  }
}
main().then(() => {
  console.log('PASS pinned remote branch/tag deletion, graph, ambiguous names, stale refs, protection and recovery');
}, error => {
  console.error(error);
  process.exitCode = 1;
});
