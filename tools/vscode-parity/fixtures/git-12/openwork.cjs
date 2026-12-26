// Execute the pinned worktree reader, model, artifacts, commands and openFolder
// handler against synthetic metadata, editor services and event subscriptions.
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
const { contributes } = JSON.parse(fs.readFileSync(path.join(extension, 'package.json'), 'utf8'));
function parse(file) {
  const src = fs.readFileSync(path.join(extension, 'src', file), 'utf8');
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
const commands = parse('commands.ts'), git = parse('git.ts');
const util = parse('util.ts'), model = parse('model.ts'), artifacts = parse('artifactProvider.ts');
const workspaceFile = path.join(checkout, 'src/vs/workbench/browser/actions/workspaceCommands.ts');
const workspaceCommands = ts.createSourceFile(workspaceFile, fs.readFileSync(workspaceFile, 'utf8'),
  ts.ScriptTarget.Latest, true);
const openFolder = workspaceCommands.statements.map(n => n.expression?.arguments?.[0])
  .find(arg => arg?.properties?.some(p => p.initializer?.text === 'vscode.openFolder'));
const source = [
  'const folderHandler = ' + openFolder.properties.find(p => p.name.text === 'handler').initializer.getText() + ';',
  ...['dispose', 'toDisposable', 'combinedDisposable', 'filterEvent', 'anyEvent', 'normalizePath', 'isDescendant',
    'isCopilotWorktreeFolder', 'coalesce'].map(key => declaration(util, key).getText().replace(/^export /, '')),
  declaration(artifacts, 'sortByWorktreeTypeAndNameAsc').getText(),
  'class Artifacts {', methods(artifacts, 'GitArtifactProvider', ['provideArtifacts']),
  '} class Backend {', methods(git, 'Repository', ['getWorktrees', 'getWorktreesFS']),
  '} class Repository {', methods(parse('repository.ts'), 'Repository', ['getWorktreeDetails']),
  '} class Model {', methods(model, 'Model', ['open', 'close', 'getOpenRepository', 'getRepository',
    'onDidChangeWorkspaceFolders', 'eventuallyScanPossibleGitRepository', 'dispose']),
  '} class Center {', methods(commands, 'CommandCenter', ['openWorktreeInCurrentWindow', 'openWorktreeInNewWindow',
    'artifactOpenWorktree', 'artifactOpenWorktreeInNewWindow', 'artifactWorktreeCopyPath',
    'artifactWorktreeCopyBranchName', 'artifactWorktreeCopyCommitHash']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const main = '/projects/root', linked = '/projects/开发 副本', detached = '/projects/alpha';
const shared = main + '/.git', admin = shared + '/worktrees/';
const sha = 'a'.repeat(40), other = 'b'.repeat(40), detachedId = 'c'.repeat(40);
const metadata = new Map([
  [shared + '/HEAD', 'ref: refs/heads/main\n'],
  [admin + 'zulu/HEAD', 'ref: refs/heads/dev/topic\n'], [admin + 'zulu/gitdir', linked + '/.git\n'],
  [admin + 'alpha/HEAD', detachedId + '\n'], [admin + 'alpha/gitdir', detached + '/.git\n'],
]);
const bindings = new Map(), clipboard = [], windows = [], warnings = [], closed = [], remembered = [];
const props = contributes.configuration.properties, settings = { detectSubmodules: false };
class Uri {
  static file(fsPath) { return Object.assign(new Uri(), { fsPath, scheme: 'file' }); }
}
const workspace = {
  workspaceFolders: [],
  getConfiguration: () => ({ get: (key, fallback) => settings[key] ?? props['git.' + key]?.default ?? fallback }),
};
const editor = {
  visibleTextEditors: [],
  showWarningMessage: (message, options) => warnings.push([message, options.notificationId]),
};
let cancel = false;
const services = { get: () => ({
  executeCommand(id, targets, options) {
    assert.equal(id, '_files.windowOpen');
    assert.equal(targets.length, 1);
    windows.push([targets[0].folderUri.fsPath, options.forceReuseWindow, options.forceNewWindow]);
    return !cancel;
  },
}) };
const mocks = {
  command: (id, options) => (_, key) => { assert(options.repository); bindings.set(id, key); },
  l10n: { t: (s, ...values) => s.replace(/\{(\d+)\}/g, (_, i) => values[i]) },
  Uri, URI: { from: value => value }, ICommandService: {}, Schemas: { untitled: 'untitled' },
  hasWorkspaceFileExtension: () => false, ApiRepository: class {}, workspace, window: editor,
  path: path.posix, basename: path.posix.basename, normalize: path.posix.normalize, sep: '/',
  isWindows: false, isMacintosh: false, RepositoryState: { Disposed: 'disposed' },
  Icons: { repository: 'main', worktree: 'linked' }, Operation: { Worktree: readOnly => ({ readOnly }) },
  env: { clipboard: { writeText: text => clipboard.push(text) } },
  commands: { executeCommand(id, ...args) {
    if (id === 'setContext') return;
    assert.equal(id, 'vscode.openFolder');
    return folderHandler(services, ...args);
  } },
  fs: {
    readFile(file) {
      if (!metadata.has(file)) throw new Error('ENOENT ' + file);
      return metadata.get(file);
    },
    readdir(dir) {
      assert.equal(dir, shared + '/worktrees');
      return ['zulu', 'missing', 'alpha'].map(name => ({ name, isDirectory: () => true }));
    },
  },
};
const { Center, Model, Artifacts, Repository, Backend, folderHandler } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Model,Artifacts,Repository,Backend,folderHandler};')(...Object.values(mocks));
function signal() {
  const listeners = new Set();
  const event = fn => { listeners.add(fn); return { dispose: () => listeners.delete(fn) }; };
  event.fire = value => listeners.forEach(fn => fn(value));
  event.count = () => listeners.size;
  return event;
}
function makeModel() {
  return Object.assign(new Model(), {
    openRepositories: [], possibleGitRepositoryPaths: new Set(), disposables: [],
    logger: { trace() {}, info() {}, warn(message) { throw new Error(message); } },
    _onDidCloseRepository: { fire: repo => closed.push(repo.root) }, _onDidOpenRepository: { fire() {} },
    _closedRepositoriesManager: { addRepository: root => remembered.push(root) },
    _repositoryCache: { update() {} }, onDidChangeActiveTextEditor() {},
    eventuallyScanPossibleGitRepositories() {}, // inspect the pending set before the debounce timer
  });
}
function repository(root, trees) {
  const repo = Object.assign(new Repository(), {
    root, worktrees: trees, kind: root === main ? 'repository' : 'worktree',
    sourceControl: { onDidDisposeParent: signal() }, mergeGroup: { resourceStates: [] }, submodules: [],
    operations: { shouldDisableCommands: () => false }, dispose() { this.disposed = true; },
    run(op, fn) { assert(op.readOnly); return fn(); },
    getRefs(query) {
      assert(query.includeCommitDetails);
      return [{ name: 'main', commitDetails: { hash: sha, message: 'base' } },
        { name: 'dev/topic', commitDetails: { hash: other, message: 'topic\nbody' } }];
    },
  });
  for (const name of ['onDidRunGitStatus', 'onDidChangeState', 'onDidChangeRepository',
    'onDidChangeOriginalResource', 'onDidRunOperation', 'onRunOperation']) repo[name] = signal();
  return repo;
}
function released(repo) {
  assert(repo.disposed);
  for (const event of [...Object.values(repo), repo.sourceControl.onDidDisposeParent]) {
    if (event?.count) assert.equal(event.count(), 0);
  }
}
const center = new Center();
function invoke(id, repo, artifact) { return center[bindings.get('git.' + id)](repo, artifact); }
(async () => {
  assert.equal(props['git.detectWorktrees'].default, false);
  assert.equal(props['git.detectWorktreesLimit'].default, 50);
  assert.equal(bindings.size, 7);
  for (const id of bindings.keys()) {
    if (id.startsWith('git.repositories.')) {
      assert(contributes.menus['scm/artifact/context'].some(e => e.command === id && e.when.includes('worktrees')));
    } else {
      assert(contributes.menus['git.worktrees'].some(e => e.command === id && e.when.includes('== worktree')));
    }
  }
  const backend = new Backend();
  backend.dotGit = { commonPath: shared, path: admin + 'zulu' };
  backend.getCommit = hash => ({ hash, message: 'older' });
  const trees = await backend.getWorktrees();
  assert.deepEqual(trees.map(t => t.path), [main, linked, detached]);
  backend.dotGit.isBare = true;
  assert.deepEqual((await backend.getWorktrees()).map(t => t.path), [linked, detached]);
  backend.dotGit = { path: shared };
  const root = repository(main, trees), child = repository(linked, trees);
  root.repository = backend;
  const provider = Object.assign(new Artifacts(), { repository: root, logger: { error: (_, err) => { throw err; } } });
  const rows = await provider.provideArtifacts('worktrees');
  assert.deepEqual(rows.map(w => [w.id, w.name, w.description]), [
    [main, 'root', 'main • aaaaaaa • base'], [detached, 'alpha', 'detached • ccccccc • older'],
    [linked, 'zulu', 'dev/topic • bbbbbbb • topic'],
  ]);
  const [, loose, item] = rows;
  for (const entry of [item, loose]) {
    for (const suffix of ['Path', 'BranchName', 'CommitHash']) {
      await invoke('repositories.worktreeCopy' + suffix, root, entry);
    }
  }
  assert.deepEqual(clipboard.splice(0), [linked, 'dev/topic', other, detached, detachedId]);
  for (const suffix of ['', 'InNewWindow']) {
    await invoke('openWorktree' + suffix, child);
    await invoke('repositories.openWorktree' + suffix, root, loose);
  }
  assert.deepEqual(windows.splice(0), [[linked, true, undefined], [detached, true, undefined],
    [linked, undefined, true], [detached, undefined, true]]);

  const model = makeModel(), pending = model.possibleGitRepositoryPaths;
  model.open(root);
  assert.equal(pending.size, 0);
  settings.detectWorktrees = true;
  settings.detectWorktreesLimit = 2;
  root.onDidRunGitStatus.fire();
  assert.equal(pending.size, 0); // the pinned listener captured the old configuration
  model.close(root);
  released(root);
  assert.deepEqual(remembered, [main]);
  const reopened = repository(main, trees);
  model.open(reopened);
  assert.deepEqual([...pending], [main, linked]);
  assert.equal(warnings.length, 1);
  assert.equal(warnings[0][1], 'git.worktreeLimit');
  assert.equal(reopened.onDidRunGitStatus.count(), 0);
  pending.clear();
  model.open(child);
  assert.equal(pending.size, 0); // a linked worktree cannot recursively open its siblings
  child.sourceControl.onDidDisposeParent.fire();
  released(child);
  model.close(reopened);
  released(reopened);

  settings.detectWorktreesLimit = 3;
  const exact = repository(main, trees);
  model.open(exact);
  assert.deepEqual([...pending], [main, linked, detached]);
  assert.equal(warnings.length, 1);
  pending.clear();
  exact.onDidRunGitStatus.fire();
  assert.equal(pending.size, 3);
  const remove = () => model.onDidChangeWorkspaceFolders({ added: [], removed: [{ uri: Uri.file(main) }] });
  editor.visibleTextEditors = [{ document: { uri: Uri.file(main + '/dirty.txt'), isDirty: true } }];
  cancel = true;
  await invoke('repositories.openWorktree', root, item);
  assert.deepEqual(windows.pop(), [linked, true, undefined]);
  await remove();
  assert(!exact.disposed);
  assert(editor.visibleTextEditors[0].document.isDirty);
  editor.visibleTextEditors = [];
  await remove();
  released(exact);
  assert.deepEqual(closed, [main, linked, main, main]);

  // An old row is re-resolved for branch/hash, but its path is passed through to the host.
  metadata.delete(admin + 'zulu/HEAD');
  for (const suffix of ['BranchName', 'CommitHash', 'Path']) {
    await invoke('repositories.worktreeCopy' + suffix, root, item);
  }
  assert.deepEqual(clipboard, [linked]);
  await invoke('repositories.openWorktreeInNewWindow', root, item);
  assert.deepEqual(windows.pop(), [linked, undefined, true]);
  const remaining = repository(detached, trees);
  model.open(remaining);
  model.dispose();
  released(remaining);
  assert.equal(pending.size, 0);
  assert.equal(model.openRepositories.length, 0);
  console.log('PASS seven worktree commands, metadata and copy, window flags, stale paths, detection limits, root removal and listener disposal');
})().catch(error => { console.error(error); process.exitCode = 1; });
