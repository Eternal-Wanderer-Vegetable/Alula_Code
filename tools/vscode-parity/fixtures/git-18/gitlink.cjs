// Execute pinned resource/command/provider paths with a host double. Only the
// temporary superproject and its local child receive Git writes. No remote URL.
const assert = require('node:assert/strict');
const { execFileSync, spawnSync } = require('node:child_process');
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
const labels = json('package.nls.json');
assert(!commands.some(c => /submodule/i.test(c.command)));
for (const [key, title] of Object.entries({ openChange: 'Open Changes', clean: 'Discard Changes',
  cleanAll: 'Discard All Changes', cleanAllTracked: 'Discard All Tracked Changes' })) {
  const entry = commands.find(c => c.command === 'git.' + key);
  assert.equal(labels[entry.title.slice(1, -1)], title);
  assert(menus.commandPalette.some(c => c.command === entry.command));
}
const menu = menus['scm/resourceState/context'];
for (const group of ['index', 'workingTree']) {
  assert(menu.some(c => c.command === 'git.openChange' && c.when === 'scmProvider == git && scmResourceGroup == ' + group));
}
assert(menu.some(c => c.command === 'git.clean' && c.when === 'scmProvider == git && scmResourceGroup == workingTree'));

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
const cli = source('git'), repo = source('repository'), util = source('util'), uris = source('uri');
const provider = source('fileSystemProvider');
const code = [
  ...['normalizePath', 'isDescendant', 'pathEquals', 'relativePathWithNoFallback', 'splitInChunks'].map(k => extract(util, k)),
  ...['MAX_CLI_LENGTH', 'GitConfigParser', 'parseGitmodules', 'sanitizeRelativePath'].map(k => extract(cli, k)),
  extract(uris, 'fromGitUri'), extract(uris, 'toGitUri'), extract(provider, 'sanitizeRef'),
  extract(repo, 'ResourceGroupType'), extract(source('api/git.constants'), 'Status'),
  'class Backend {', methods(cli, 'Repository', 'sanitizeRelativePath', 'diffWithHEAD', 'diffIndexWithHEAD', 'updateSubmodules'), '}',
  'class Repository {', methods(repo, 'Repository', 'diffWithHEAD', 'diffIndexWithHEAD', 'clean'), '}',
  'class Resource {', methods(repo, 'Resource', 'constructor', 'resources', 'resourceGroupType', 'resourceUri',
    'leftUri', 'rightUri', 'type', 'command', 'open', 'openChange'), '}',
  'class Resolver {', methods(repo, 'ResourceCommandResolver', 'constructor', 'getResources', 'getTitle',
    'resolveDefaultCommand', 'resolveFileCommand', 'resolveChangeCommand'), '}',
  'class Model {', methods(source('model'), 'Model', 'repositories', 'getRepository', 'getOpenRepository',
    'getRepositoryForSubmodule'), '}',
  'class Center {', methods(source('commands'), 'CommandCenter', 'openChange', 'clean', 'cleanAll', 'cleanAllTracked',
    '_cleanAll', '_cleanTrackedChanges', 'runByRepository'), '}',
  'class Provider {', methods(provider, 'GitFileSystemProvider', 'readFile'), '}',
].join('\n');
const js = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

class Uri {
  constructor(fsPath) { this.fsPath = this.path = fsPath; this.scheme = 'file'; }
  toString() { return this.path; }
  with(options) { return Object.assign(new Uri(this.fsPath), options); }
  static file(fsPath) { return new Uri(fsPath); }
}
let confirm = false, openDiffOnClick = configuration.properties['git.openDiffOnClick'].default;
const bindings = new Map(), dialogs = [], actions = [], calls = [], warnings = [];
const mocks = {
  Uri, path, sep: path.sep, normalize: path.normalize, isWindows: process.platform === 'win32',
  isMacintosh: process.platform === 'darwin', ApiRepository: class {}, memoize() {},
  Operation: { Clean: () => 'Clean', Diff: 'Diff' }, console: { warn: message => warnings.push(message) },
  workspace: { getConfiguration: () => ({ get: (key, fallback) => key === 'openDiffOnClick' ? openDiffOnClick : fallback }) },
  command: id => (_, key) => { bindings.set(id, key); },
  l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
  commands: { executeCommand: (...args) => { actions.push(args); } },
  window: { showWarningMessage(message, options, button) {
    assert(options.modal);
    dialogs.push([message, button]);
    return confirm ? button : undefined;
  } },
};
const { Backend, Repository, Resource, Resolver, Model, Center, Provider, ResourceGroupType, Status,
  parseGitmodules, fromGitUri, sanitizeRef } = new Function(...Object.keys(mocks),
  js + '\nreturn { Backend, Repository, Resource, Resolver, Model, Center, Provider, ResourceGroupType, Status,' +
  'parseGitmodules, fromGitUri, sanitizeRef };')(...Object.values(mocks));

const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'gitlink686-')));
const name = '中文 module', pending = 'pending', leaf = '中文 😀.txt';
const child = path.join(root, name), file = path.join(child, leaf);
const head = () => git(child, 'rev-parse', 'HEAD').trim();
const index = () => git(root, 'ls-files', '--stage', '-z');
const state = () => [index(), head(), git(child, 'ls-files', '--stage', '-z'), fs.readFileSync(file)];
const status = () => git(root, 'status', '--porcelain', '-z', '--', name);
const write = value => fs.writeFileSync(file, '\ufeff' + value + ' 😀\r\n');
function link(dir, oid) { git(root, 'update-index', '--add', '--cacheinfo', '160000,' + oid + ',' + dir); }
function seed() {
  git(root, 'init', '-q', '-b', 'main');
  fs.mkdirSync(child);
  fs.mkdirSync(path.join(root, pending));
  const admin = path.join(root, '.git', 'modules', 'active');
  fs.mkdirSync(path.dirname(admin));
  git(child, 'init', '-q', '-b', 'main', '--separate-git-dir=' + admin);
  git(child, 'config', 'core.worktree', path.relative(admin, child).split(path.sep).join('/'));
  write('first');
  git(child, 'add', '--', leaf);
  git(child, 'commit', '-qm', 'first');
  for (const [key, dir] of [['active', name], [pending, pending]]) {
    git(root, 'config', '-f', '.gitmodules', 'submodule.' + key + '.path', dir);
    git(root, 'config', '-f', '.gitmodules', 'submodule.' + key + '.url', './' + key);
    link(dir, head());
  }
  git(root, 'config', 'submodule.active.url', './active');
  git(root, 'add', '--', '.gitmodules');
  git(root, 'commit', '-qm', 'initial gitlinks');
}
async function exercise() {
  seed();
  const backend = Object.assign(new Backend(), {
    repositoryRoot: root, logger: { trace() {} },
    exec(args) {
      const result = spawnSync('git', args, { cwd: root, env, encoding: 'utf8', windowsHide: true });
      calls.push(args);
      if (result.error) throw result.error;
      if (result.status !== 0) throw new Error(result.stderr);
      return result;
    },
  });
  const parent = Object.assign(new Repository(), {
    root, repository: backend, submodules: parseGitmodules(fs.readFileSync(path.join(root, '.gitmodules'), 'utf8')),
    workingTreeGroup: { resourceStates: [] }, untrackedGroup: { resourceStates: [] },
    optimisticUpdateEnabled: () => false, run: (operation, task) => task(),
    closeDiffEditors(staged, work) { assert.deepEqual([staged, work], [[], []]); },
  });
  const nested = Object.assign(new Repository(), { root: child, submodules: [] });
  const model = Object.assign(new Model(), { openRepositories: [{ repository: parent }, { repository: nested }] });
  const center = Object.assign(new Center(), { model });
  const invoke = (id, ...args) => center[bindings.get('git.' + id)](...args);
  const reader = Object.assign(new Provider(), {
    model, getOrOpenRepository(dir) { assert.equal(dir, root); return parent; },
  });
  const resolver = new Resolver(parent);
  function resource(staged, dir = name) {
    return new Resource(resolver, staged ? ResourceGroupType.Index : ResourceGroupType.WorkingTree,
      Uri.file(path.join(root, dir)), staged ? Status.INDEX_MODIFIED : Status.MODIFIED, false);
  }
  const working = resource(false), staged = resource(true);
  parent.workingTreeGroup.resourceStates.push(working);
  async function patch(row, oldId, newId) {
    const cached = row.resourceGroupType === ResourceGroupType.Index;
    const dir = path.basename(row.resourceUri.fsPath);
    await invoke('openChange', row);
    const [cmd, uri, , title] = actions.pop();
    assert.equal(cmd, 'vscode.open');
    assert.equal(title, dir + (cached ? ' (Index)' : ' (Working Tree)'));
    assert.equal(row.leftUri, undefined);
    assert.equal(uri.path, row.resourceUri.path + '.diff');
    assert.equal(uri.scheme, 'git');
    const params = fromGitUri(uri);
    assert.deepEqual(params, { path: row.resourceUri.fsPath, ref: cached ? 'index' : 'wt', submoduleOf: root });
    assert.equal(sanitizeRef(params.ref, params.path, params.submoduleOf, parent), 'HEAD');
    const text = new TextDecoder().decode(await reader.readFile(uri));
    const args = ['diff', ...(cached ? ['--cached'] : []), '--', dir];
    assert.deepEqual(calls.at(-1), args);
    assert.equal(text, git(root, ...args));
    assert(text.includes('-Subproject commit ' + oldId + '\n+Subproject commit ' + newId + '\n'), text);
  }
  assert(openDiffOnClick);
  await working.open();
  assert.equal(actions.pop()[1].scheme, 'git');
  openDiffOnClick = false;
  await working.open();
  assert.equal(actions.pop()[1].scheme, 'file');
  const update = ['submodule', 'update', '--', name];
  const a = head();
  write('dirty only');
  await patch(working, a, a + '-dirty');
  const dirty = state();
  const previous = calls.length;
  await invoke('clean', staged);
  assert.equal(dialogs.length, 0);
  await invoke('clean', working, working);
  assert.deepEqual(dialogs.pop(), ["Are you sure you want to discard changes in '" + name + "'?", 'Discard File']);
  assert.equal(calls.length, previous);
  confirm = true;
  await invoke('cleanAll', parent);
  assert.deepEqual(calls.at(-1), update);
  assert.deepEqual(state(), dirty); // the matching child HEAD makes update a no-op
  assert.equal(status(), ' M ' + name + '\0');

  write('second');
  git(child, 'commit', '-qam', 'second');
  const b = head();
  await patch(working, a, b);
  write('overlap');
  const blocked = state();
  await assert.rejects(invoke('clean', working), /overwritten|checkout/i);
  assert.deepEqual(calls.at(-1), update);
  assert.deepEqual(state(), blocked);
  write('second');
  git(root, 'add', '--', name);
  assert.equal(status(), 'M  ' + name + '\0');
  await patch(staged, a, b);
  write('third');
  git(child, 'commit', '-qam', 'third');
  const c = head();
  write('third with edits');
  assert.equal(status(), 'MM ' + name + '\0');
  await patch(staged, a, b);
  await patch(working, b, c + '-dirty');
  write('third');
  const parentIndex = index();
  await invoke('cleanAllTracked', parent);
  assert.deepEqual(calls.at(-1), update);
  assert.equal(head(), b); // update follows the parent index, not its HEAD
  assert.equal(index(), parentIndex);
  assert.equal(status(), 'M  ' + name + '\0');
  assert.equal(git(child, 'status', '--porcelain'), '');
  assert.equal(git(child, 'rev-parse', '--abbrev-ref', 'HEAD').trim(), 'HEAD');

  link(name, 'f'.repeat(40));
  const missing = state();
  await assert.rejects(invoke('clean', working), /fetch|checkout|not a tree|remote repository/i);
  assert.deepEqual(calls.at(-1), update);
  assert.deepEqual(state(), missing);
  link(name, a);
  await invoke('clean', working);
  assert.deepEqual(calls.at(-1), update);
  assert.equal(head(), a);
  assert.equal(status(), '');

  link(pending, b);
  await patch(resource(true, pending), a, b);
  assert.equal(model.getRepository(path.join(root, pending)), undefined);
  const count = calls.length;
  await invoke('clean', resource(false, pending)); // synthetic stale row, no open child
  assert.equal(calls.length, count);
  assert.equal(warnings.length, 1);
  const external = spawnSync('git', ['submodule', 'update', '--', pending], { cwd: root, env, encoding: 'utf8' });
  assert.equal(external.status, 0);
  assert.match(external.stderr + external.stdout, /not initialized/i);
  assert.deepEqual(fs.readdirSync(path.join(root, pending)), []);
  assert.equal(git(root, 'rev-parse', ':' + pending).trim(), b);
  console.log('PASS pinned gitlink patches (wt, index, dirty, mixed), discard routing and cancellation, ' +
    'no-op, blocked and missing targets, checkout to index, uninitialized external update');
}
exercise().catch(error => { console.error(error); process.exitCode = 1; })
  .finally(() => fs.rmSync(root, { recursive: true, force: true, maxRetries: 3 }));
