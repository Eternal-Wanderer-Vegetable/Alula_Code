// Execute pinned worktree selection, removal, refresh and artifact logic.
// The Git process, metadata on disk and editor host are simulated in memory.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const extension = path.join(checkout, 'extensions/git');
const json = file => JSON.parse(fs.readFileSync(path.join(extension, file), 'utf8'));
const { contributes: { commands, menus } } = json('package.json');
const titles = json('package.nls.json');
function parse(file) {
  const src = fs.readFileSync(path.join(extension, 'src', file + '.ts'), 'utf8');
  return ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => (!ts.isTypeAliasDeclaration(n) && n.name?.text === name) ||
    (ts.isVariableStatement(n) && n.declarationList.declarations[0].name.text === name));
}
function methods(unit, type, names) {
  const cls = declaration(unit, type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
const center = parse('commands'), git = parse('git'), repo = parse('repository');
const util = parse('util'), artifacts = parse('artifactProvider'), op = parse('operation');
const extract = (unit, name) => declaration(unit, name).getText().replace(/^export /, '');
const source = [
  ...['coalesce', 'filterEvent', 'isCopilotWorktreeFolder'].map(key => extract(util, key)),
  extract(op, 'OperationKind'), extract(op, 'Operation'), extract(parse('api/git.constants'), 'GitErrorCodes'),
  extract(artifacts, 'sortByWorktreeTypeAndNameAsc'), extract(artifacts, 'GitArtifactProvider'),
  extract(git, 'getGitErrorCode'), extract(git, 'GitError'),
  extract(center, 'WorktreeItem'), extract(center, 'WorktreeDeleteItem'),
  'class Center {', methods(center, 'CommandCenter', ['deleteWorktreeFromPalette', 'deleteWorktree', 'artifactDeleteWorktree']),
  '} class Repository {', methods(repo, 'Repository', ['getWorktreeDetails', 'deleteWorktree', 'run']),
  '} class Backend {', methods(git, 'Repository', ['getWorktrees', 'getWorktreesFS', 'deleteWorktree']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const palette = 'git.deleteWorktree', current = 'git.deleteWorktree2', artifact = 'git.repositories.deleteWorktree';
const main = '/projects/main', dev = '/projects/开发 😀', lock = '/projects/locked', detached = '/projects/detached';
const common = main + '/.git', admin = common + '/worktrees/';
const sha = 'a'.repeat(40), other = 'b'.repeat(40);
const metadata = new Map([
  [common + '/HEAD', 'ref: refs/heads/main\n'],
  [admin + 'topic/HEAD', 'ref: refs/heads/dev/topic\n'], [admin + 'topic/gitdir', dev + '/.git\n'],
  [admin + 'locked/HEAD', 'ref: refs/heads/locked\n'], [admin + 'locked/gitdir', lock + '/.git\n'],
  [admin + 'locked/locked', 'held\n'],
  [admin + 'detached/HEAD', other + '\n'], [admin + 'detached/gitdir', detached + '/.git\n'],
]);
const bindings = new Map(), events = [];
let confirmed, selected, picks, length, failures = [], mainOpen = true, devOpen = true;
class EventEmitter {
  listeners = [];
  event = fn => this.listeners.push(fn);
  fire(value) { this.listeners.forEach(fn => fn(value)); }
}
const mocks = {
  EventEmitter, RepositoryState: { Idle: 'idle' }, Icons: { repository: 'repo', worktree: 'tree' },
  command: (id, options) => (_, key) => { bindings.set(id, { key, options }); },
  l10n: { t: (s, ...values) => s.replace(/\{(\d+)\}/g, (_, i) => values[i]) },
  Uri: { file: fsPath => ({ fsPath }) }, path: path.posix, basename: path.posix.basename,
  workspace: { getConfiguration: () => ({ get: (key, fallback) => {
    assert.equal(key, 'commitShortHashLength');
    return length ?? fallback;
  } }) },
  window: {
    showErrorMessage(text, options) {
      assert.deepEqual(options, { modal: true });
      events.push(text);
    },
    showWarningMessage(text, options, button) {
      assert.deepEqual(options, { modal: true, detail: 'Worktree: ' + dev });
      assert.equal(button, 'Force Delete');
      events.push(text);
      return confirmed ? button : undefined;
    },
  },
  commands: { executeCommand(id) { assert.fail('unexpected window or branch command: ' + id); } },
  fs: {
    readdir(folder) {
      assert.equal(folder, common + '/worktrees');
      return ['topic', 'locked', 'detached'].map(name => ({ name, isDirectory: () => true }));
    },
    readFile(file) { assert(metadata.has(file), file); return metadata.get(file); },
  },
};
const { Center, Repository, Backend, GitError, getGitErrorCode, GitArtifactProvider } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Repository,Backend,GitError,getGitErrorCode,GitArtifactProvider};')(...Object.values(mocks));

const backend = Object.assign(new Backend(), {
  dotGit: { path: common },
  getCommit: hash => ({ hash, message: 'detached subject\nbody' }),
  exec(args) {
    events.push(args);
    const stderr = failures.shift();
    if (stderr) throw new GitError({ stderr, gitErrorCode: getGitErrorCode(stderr) });
  },
});
const done = new EventEmitter();
const linked = { root: dev, dotGit: { commonPath: common }, dispose() { events.push(['disposed', dev]); } };
const model = { getRepository: root => root === main && mainOpen ? repository : root === dev && devOpen ? linked : undefined };
const repository = Object.assign(new Repository(), {
  root: main, repository: backend, repositoryResolver: model, state: 'idle',
  _operations: { start() {}, end() {} }, _onRunOperation: new EventEmitter(),
  _onDidRunOperation: done, onDidRunOperation: done.event,
  historyProvider: { onDidChangeHistoryItemRefs() {} },
  retryRun: (operation, run) => run(), optimisticUpdateEnabled: () => false,
  updateModelState: () => events.push('refresh'),
  getRefs: () => ['main', 'dev/topic'].map(name => ({ name, commitDetails: { hash: sha, message: 'subject\nbody' } })),
});
const provider = new GitArtifactProvider(repository, { error(e) { throw e; } });
provider.onDidChangeArtifacts(groups => events.push(groups));
const host = Object.assign(new Center(), {
  model,
  async pickRef(items, title) {
    assert.equal(title, 'Select a worktree to delete');
    picks = await items;
    return picks[selected];
  },
});
const execute = (id, ...args) => host[bindings.get(id).key](...args);
const check = (...expected) => assert.deepEqual(events.splice(0), expected);
const remove = root => ['worktree', 'remove', root];
const force = ['worktree', 'remove', '--force', dev], disposed = ['disposed', dev];
const refresh = ['refresh', ['worktrees']];
const dirty = "fatal: '/projects/开发 😀' contains modified or untracked files, use --force to delete it";
const prompt = 'The worktree contains modified or untracked files. Do you want to force delete?';
const locked = "fatal: cannot remove a locked working tree, lock reason: held\nuse 'remove -f -f' to override or unlock first";

(async () => {
  const when = (menu, id) => menus[menu].find(item => item.command === id).when;
  for (const [id, title, filter] of [
    [palette, 'Delete Worktree...', ['repository', 'submodule']],
    [current, 'Delete Worktree', ['worktree']], [artifact, 'Delete', undefined],
  ]) {
    const entry = commands.find(item => item.command === id);
    assert.equal(entry.enablement, '!operationInProgress');
    assert.equal(titles[entry.title.slice(1, -1)], title);
    assert.equal(bindings.get(id).options.repository, true);
    assert.deepEqual(bindings.get(id).options.repositoryFilter, filter);
    assert.equal(when('commandPalette', id), id === palette
      ? 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0' : 'false');
  }
  assert.equal(when('scm/sourceControl', current), 'scmProvider == git && scmProviderContext == worktree');
  assert.equal(when('git.worktrees', current), 'scmProviderContext == worktree');
  assert.equal(when('scm/artifact/context', artifact), 'scmProvider == git && scmArtifactGroupId == worktrees');

  selected = 0;
  await execute(palette, { root: main, getWorktreeDetails: () => [] });
  assert.equal(picks[0].label, '$(info) This repository has no worktrees.');
  selected = undefined;
  await execute(palette, repository);
  assert.deepEqual(picks.map(item => [item.label, item.description, item.detail]), [
    ['$(list-tree) main', 'main • aaaaaaa • subject', main],
    ['$(list-tree) topic', 'dev/topic • aaaaaaa • subject', dev],
    ['$(list-tree) locked', undefined, lock],
    ['$(list-tree) detached', 'detached • bbbbbbb • detached subject', detached],
  ]);
  const rows = await provider.provideArtifacts('worktrees');
  assert.deepEqual(rows.map(r => r.id), [main, detached, lock, dev]);
  await execute(artifact, repository, undefined);
  await execute(current, { dotGit: {} });
  check();

  // Main and locked rows are present; Git rejects them, with no force prompt.
  for (const [index, root, stderr] of [[0, main, 'fatal: is a main working tree'], [2, lock, locked]]) {
    selected = index;
    failures = [stderr];
    await assert.rejects(execute(palette, repository), e => e.stderr === stderr);
    check(remove(root), ...refresh);
  }

  length = 10;
  selected = 1;
  await execute(palette, repository);
  assert.equal(picks[1].description, 'dev/topic • aaaaaaaaaa • subject');
  check(remove(dev), disposed, ...refresh);
  devOpen = false;
  await execute(artifact, repository, rows[1]);
  check(remove(detached), ...refresh);
  devOpen = true;
  mainOpen = false;
  await execute(current, linked);
  check('You cannot delete the worktree you are currently in. Please switch to the main repository first.');
  mainOpen = true;
  await execute(current, linked);
  check(remove(dev), disposed, ...refresh);

  failures = [dirty];
  await execute(artifact, repository, rows[3]);
  check(remove(dev), prompt, ...refresh); // cancel leaves the linked SCM alive
  confirmed = true;
  failures = ['fatal: use --force to delete it'];
  await execute(palette, repository);
  check(remove(dev), prompt, force, disposed, ...refresh);
  failures = [dirty, locked];
  await assert.rejects(execute(current, linked), e => e.stderr === locked);
  check(remove(dev), prompt, force, ...refresh); // no second force or branch deletion

  confirmed = false;
  failures = [dirty];
  await repository.deleteWorktree(dev, { label: 'session' });
  check(remove(dev), 'The worktree for session "session" contains modified or untracked files. Do you want to force delete?', ...refresh);
  console.log('PASS pinned worktree removal: palette, SCM, artifacts, main/locked failures, dirty cancel, one force, disposal and refresh');
})().catch(error => { console.error(error); process.exitCode = 1; });
