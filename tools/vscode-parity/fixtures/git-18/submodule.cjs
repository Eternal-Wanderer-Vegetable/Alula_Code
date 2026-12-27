// Run the pinned Git extension against real repositories. The workbench, SCM
// events, trust decisions and the 500 ms discovery timer are host doubles.
const assert = require('node:assert/strict');
const { execFileSync, spawn } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
const clean = Object.fromEntries(Object.entries(process.env).filter(([k]) => !/^GIT_/i.test(k)));
const env = { ...clean, GIT_CONFIG_NOSYSTEM: '1', GIT_CONFIG_GLOBAL: '/dev/null', GIT_OPTIONAL_LOCKS: '0',
  GIT_AUTHOR_NAME: 'Fixture', GIT_AUTHOR_EMAIL: 'sample@example.invalid',
  GIT_COMMITTER_NAME: 'Fixture', GIT_COMMITTER_EMAIL: 'sample@example.invalid' };
function git(cwd, ...args) {
  return execFileSync('git', args, { cwd, env, encoding: 'utf8', windowsHide: true, stdio: 'pipe' });
}
assert(checkout);
assert.equal(git(checkout, 'rev-parse', 'HEAD').trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const extension = path.join(checkout, 'extensions/git');
const manifest = file => JSON.parse(fs.readFileSync(path.join(extension, file), 'utf8'));
const { commands, configuration, menus } = manifest('package.json').contributes;
for (const [key, value] of Object.entries({ detectSubmodules: true, detectSubmodulesLimit: 10, ignoreSubmodules: false })) {
  const setting = configuration.properties['git.' + key];
  assert.deepEqual([setting.scope, setting.type, setting.default], ['resource', typeof value, value]);
}
const id = 'git.openRepository';
const entry = commands.find(c => c.command === id);
assert.equal(manifest('package.nls.json')[entry.title.slice(1, -1)], 'Open Repository');
assert.equal(entry.enablement, '!operationInProgress');
assert.equal(menus.commandPalette.find(c => c.command === id).when, 'config.git.enabled && !git.missing');

function source(name) {
  const text = fs.readFileSync(path.join(extension, 'src', name + '.ts'), 'utf8');
  return ts.createSourceFile(name + '.ts', text, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isInterfaceDeclaration(n) && !ts.isTypeAliasDeclaration(n) && n.name?.text === name);
}
function methods(unit, type, ...names) {
  const { members } = declaration(unit, type);
  return names.map(name => members.find(m => m.body && (name === 'constructor'
    ? ts.isConstructorDeclaration(m) : m.name?.text === name)).getText()).join('\n');
}
const util = source('util'), cli = source('git');
const code = [
  ...['dispose', 'toDisposable', 'combinedDisposable', 'filterEvent', 'anyEvent', 'normalizePath',
    'isDescendant', 'pathEquals'].map(k => declaration(util, k)),
  ...['GitConfigParser', 'parseGitmodules', 'GitStatusParser'].map(k => declaration(cli, k)),
].map(n => n.getText().replace(/^export /, '')).concat([
  'class Git {', methods(cli, 'Git', 'getRepositoryRoot', 'getRepositoryDotGit'), '}',
  'class Backend {', methods(cli, 'Repository', 'constructor', 'kind', 'root', 'getSubmodules', 'getStatus'), '}',
  'class Repository { constructor(backend, model) { attach(this, backend, model); }',
  methods(source('repository'), 'Repository', 'onFileChange'), '}',
  'class Model {', methods(source('model'), 'Model', 'repositories', 'open', 'openRepository', 'getRepositoryRoot',
    'getRepositoryRootRealPath', 'getRepositoryExact', 'getRepository', 'getOpenRepository', 'shouldRepositoryBeIgnored',
    'getRepositoryForSubmodule', 'eventuallyScanPossibleGitRepository', 'onDidChangeWorkspaceFolders',
    'onDidChangeVisibleTextEditors', 'scanWorkspaceFolders', 'traverseWorkspaceFolder'), '}',
  'class Center {', methods(source('commands'), 'CommandCenter', 'openRepository', 'runByRepository'), '}',
]).join('\n');
const js = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;
const settings = { detectWorktrees: false, autoRepositoryDetection: false, autorefresh: false };
class Uri {
  static file(fsPath) { return Object.assign(new Uri(), { fsPath, scheme: 'file', authority: '' }); }
}
const workspace = {
  getConfiguration: () => ({ get: (key, fallback) => settings[key] ?? configuration.properties['git.' + key]?.default ?? fallback }),
  isTrusted: true, requestResourceTrust: async () => true,
};
const warnings = [], requests = [];
let selection;
const editor = {
  visibleTextEditors: [],
  showWarningMessage: (message, options) => warnings.push([options.notificationId, message]),
  showOpenDialog: options => {
    assert(options.canSelectFolders && !options.canSelectFiles && !options.canSelectMany);
    return selection;
  },
};
const mocks = {
  os, path, Uri, workspace, window: editor, attach, ApiRepository: class {}, RepositoryState: {},
  isWindows: process.platform === 'win32', isMacintosh: process.platform === 'darwin',
  normalize: path.normalize, sep: path.sep, fs: { promises: fs.promises, readFile: fs.promises.readFile },
  sequentialize() {}, cpErrorHandler: reject => reject, commands: { executeCommand() {} },
  command: (key, options) => { assert(key === id && !options.repository); return () => {}; },
  l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
};
const { Git, Backend, Model, Center, parseGitmodules } = new Function(...Object.keys(mocks),
  js + '\nreturn { Git, Backend, Model, Center, parseGitmodules };')(...Object.values(mocks));

function signal() {
  const listeners = new Set();
  const event = fn => { listeners.add(fn); return { dispose: () => listeners.delete(fn) }; };
  event.fire = () => listeners.forEach(fn => fn());
  event.count = () => listeners.size;
  return event;
}
function attach(repo, backend, model) {
  const { root, kind, dotGit } = backend;
  const parent = dotGit.superProjectPath && model.getRepository(dotGit.superProjectPath);
  Object.assign(repo, {
    root, kind, parent, logger: model.logger, submodules: [], worktrees: [], sourceControl: { onDidDisposeParent: signal() },
    mergeGroup: { resourceStates: [] }, operations: { shouldDisableCommands: () => false, isIdle: () => true },
    refreshes: 0, eventuallyUpdateWhenIdleAndWait() { this.refreshes++; },
    dispose() {
      this.disposed = true;
      for (const child of model.repositories.filter(r => r.parent === this)) child.sourceControl.onDidDisposeParent.fire();
    },
    async status() {
      this.submodules = await backend.getSubmodules();
      const { status } = await backend.getStatus({ ignoreSubmodules: settings.ignoreSubmodules });
      this.rows = status.map(e => e.x + e.y + ' ' + e.path);
      this.onDidRunGitStatus.fire();
    },
  });
  for (const key of ['onDidRunGitStatus', 'onDidChangeState', 'onDidChangeRepository',
    'onDidChangeOriginalResource', 'onDidRunOperation', 'onRunOperation']) repo[key] = signal();
}
function createModel() {
  const jobs = [];
  const gitService = Object.assign(new Git(), {
    compareGitVersionTo: () => 1, exec: (dir, args) => ({ stdout: git(dir, ...args) }),
    open(root, real, dotGit, logger) {
      const backend = new Backend(this, root, real, dotGit, logger);
      backend.stream = (args, options) => {
        requests.push([root, ...args]);
        return spawn('git', args, { cwd: root, env: { ...env, ...options.env }, windowsHide: true });
      };
      return backend;
    },
  });
  return Object.assign(new Model(), {
    git: gitService, logger: { trace() {}, info() {}, warn() {} },
    globalState: { get() {} }, isRepositoryOutsideWorkspace: async () => false,
    _initialStatusLimiter: { queue: task => { const job = task(); jobs.push(job); return job; } },
    _repositoryCache: { update() {} }, _closedRepositoriesManager: { isRepositoryClosed: () => false, deleteRepository() {} },
    _onDidCloseRepository: { fire() {} }, _onDidOpenRepository: { fire() {} }, onDidChangeActiveTextEditor() {},
    openRepositories: [], possibleGitRepositoryPaths: new Set(), eventuallyScanPossibleGitRepositories() {},
    async flush() {
      while (jobs.length || this.possibleGitRepositoryPaths.size) {
        await Promise.all(jobs.splice(0));
        const batch = [...this.possibleGitRepositoryPaths];
        this.possibleGitRepositoryPaths.clear();
        for (const folder of batch) await this.openRepository(folder);
      }
    },
  });
}

const temp = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'submodule685-')));
const root = path.join(temp, 'repo'), child = path.join(root, 'alpha'), inner = path.join(child, 'deep');
const pending = path.join(root, 'pending'), beta = path.join(root, 'beta'), plain = path.join(root, 'ordinary');
const leaf = '中文 😀.txt', file = dir => path.join(dir, leaf);
function init(dir, admin) {
  fs.mkdirSync(dir);
  if (admin) fs.mkdirSync(path.dirname(admin), { recursive: true });
  git(dir, 'init', '-q', '-b', 'main', ...(admin ? ['--separate-git-dir=' + admin] : []));
  if (admin) git(dir, 'config', 'core.worktree', path.relative(admin, dir).split(path.sep).join('/'));
  fs.writeFileSync(file(dir), 'base ' + path.basename(dir) + '\n');
  git(dir, 'add', '--', leaf);
  git(dir, 'commit', '-qm', 'base');
}
function link(parent, dir, commit = git(dir, 'rev-parse', 'HEAD').trim()) {
  const name = path.basename(dir);
  const section = 'submodule.' + name;
  git(parent, 'config', '-f', '.gitmodules', section + '.path', name);
  git(parent, 'config', '-f', '.gitmodules', section + '.url', './' + name);
  git(parent, 'add', '--', '.gitmodules');
  git(parent, 'update-index', '--add', '--cacheinfo', '160000,' + commit + ',' + name);
}
async function start(overrides = {}) {
  Object.assign(settings, { detectSubmodules: true, detectSubmodulesLimit: 10, ignoreSubmodules: false,
    autoRepositoryDetection: false, autorefresh: false }, overrides);
  workspace.workspaceFolders = [{ uri: Uri.file(root) }];
  const model = createModel();
  await model.openRepository(root);
  await model.flush();
  return model;
}
const roots = model => model.repositories.map(r => r.root).sort();
async function exercise() {
  init(root);
  const admin = path.join(root, '.git', 'modules');
  init(child, path.join(admin, 'alpha'));
  init(inner, path.join(admin, 'alpha', 'modules', 'deep'));
  init(beta, path.join(admin, 'beta'));
  link(child, inner);
  git(child, 'commit', '-qm', 'inner');
  fs.mkdirSync(pending);
  link(root, child);
  link(root, pending, git(beta, 'rev-parse', 'HEAD').trim());
  link(root, beta);
  git(root, 'commit', '-qm', 'parent');
  init(plain);
  for (const dir of [root, child, inner, beta, plain]) fs.appendFileSync(file(dir), 'changed\n');
  git(beta, 'commit', '-qam', 'advance child HEAD');
  assert.equal(git(root, 'ls-files', '--stage').match(/^160000 /gm).length, 3);
  assert.equal(git(root, 'rev-parse', ':alpha'), git(child, 'rev-parse', 'HEAD'));
  assert.equal(git(child, 'rev-parse', ':deep'), git(inner, 'rev-parse', 'HEAD'));
  assert.notEqual(git(root, 'rev-parse', ':beta'), git(beta, 'rev-parse', 'HEAD'));
  assert.deepEqual(parseGitmodules('[submodule "missing"]\npath = missing\n'), []);
  const model = await start();
  assert.deepEqual(roots(model), [root, child, inner, beta].sort());
  const parent = model.getRepository(root), nested = model.getRepository(file(inner));
  assert.deepEqual(parent.submodules.map(m => m.path), ['alpha', 'pending', 'beta']);
  assert.equal(model.getRepository(pending), undefined);
  assert.equal(nested.parent.root, child);
  assert.equal(nested.kind, 'submodule');
  assert(git(root, 'status', '-z', '-uall').includes('?? ordinary/'));
  assert.deepEqual(parent.rows, [' M alpha', ' M beta', ' M ' + leaf]);
  assert.deepEqual(model.getRepository(child).rows, [' M deep', ' M ' + leaf]);
  const center = Object.assign(new Center(), { model });
  const groups = await center.runByRepository([child, file(child), inner, file(inner)].map(Uri.file),
    (repo, items) => [repo.root, items.map(i => i.fsPath)]);
  assert.deepEqual(groups, [[root, [child]], [child, [file(child), inner]], [inner, [file(inner)]]]);
  parent.onFileChange(Uri.file(file(child)));
  assert.equal(parent.refreshes, 0);
  settings.autorefresh = true;
  parent.onFileChange(Uri.file(file(child)));
  assert.equal(parent.refreshes, 1);
  settings.ignoreSubmodules = true;
  await parent.status();
  assert.deepEqual(requests.at(-1), [root, 'status', '-z', '-uall', '--ignore-submodules']);
  assert.deepEqual(parent.rows, [' M ' + leaf]);
  assert.deepEqual(roots(model), [root, child, inner, beta].sort());
  const live = model.repositories;
  const removed = workspace.workspaceFolders;
  workspace.workspaceFolders = [];
  await model.onDidChangeWorkspaceFolders({ added: [], removed });
  assert.deepEqual(roots(model), []);
  for (const repo of live) {
    assert(repo.disposed);
    for (const event of [...Object.values(repo), repo.sourceControl.onDidDisposeParent]) {
      if (event?.count) assert.equal(event.count(), 0);
    }
  }

  const limited = await start({ detectSubmodulesLimit: 2 });
  assert.deepEqual(roots(limited), [root, child, inner].sort()); // pending takes slot two
  assert.deepEqual(warnings.map(w => w[0]), ['git.submoduleLimit']);
  assert.match(warnings[0][1], /3 submodules/);
  assert.equal(limited.getRepository(root).onDidRunGitStatus.count(), 0);
  assert.deepEqual(roots(await start({ detectSubmodulesLimit: 0 })), [root]);
  const disabled = await start({ detectSubmodules: false });
  settings.detectSubmodules = true;
  await disabled.getRepository(root).status();
  await disabled.flush();
  assert.deepEqual(roots(disabled), [root]); // opening captured the original setting
  const manual = Object.assign(new Center(), { model: disabled });
  await manual.openRepository();
  assert.deepEqual(roots(disabled), [root]);
  selection = [Uri.file(beta)];
  await manual.openRepository();
  await manual.openRepository(path.join(root, 'missing'));
  await manual.openRepository(pending);
  await disabled.flush();
  assert.deepEqual(roots(disabled), [root, beta].sort());
  const editors = [{ document: { uri: Uri.file(file(child)) } }];
  await disabled.onDidChangeVisibleTextEditors(editors);
  assert.deepEqual(roots(disabled), [root, beta].sort());
  settings.autoRepositoryDetection = 'openEditors';
  settings.detectSubmodules = false;
  await disabled.onDidChangeVisibleTextEditors(editors);
  await disabled.flush();
  assert.deepEqual(roots(disabled), [root, child, beta].sort());
  settings.autoRepositoryDetection = 'subFolders';
  await disabled.scanWorkspaceFolders();
  await disabled.flush();
  assert.deepEqual(roots(disabled), [root, child, beta, plain].sort());
  assert.equal(disabled.getRepository(plain).kind, 'repository');
  console.log('PASS pinned detection, gitlinks, nested roots, uninitialized slot, limits, ignore/status, manual and editor entry, grouping, disposal');
}
exercise().catch(error => { console.error(error); process.exitCode = 1; })
  .finally(() => fs.rmSync(temp, { recursive: true, force: true, maxRetries: 3 }));
