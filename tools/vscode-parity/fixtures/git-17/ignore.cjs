// Run the pinned SCM resource/folder runner, commands, repository grouping,
// relative paths and write operation. The document host is simulated. Git
// checks the resulting patterns in a disposable repository.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(),
  '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const root = path.join(checkout, 'extensions/git');
const json = file => JSON.parse(fs.readFileSync(path.join(root, file), 'utf8'));
const { commands, menus } = json('package.json').contributes;
const id = 'git.ignore';
const entry = commands.find(c => c.command === id);
assert.equal(json('package.nls.json')[entry.title.slice(1, -1)], 'Add to .gitignore');
assert.equal(entry.enablement, '!operationInProgress');
assert.equal(menus.commandPalette.find(c => c.command === id).when,
  'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0 && resourceScheme == file && scmActiveResourceRepository');
for (const menu of ['scm/resourceState/context', 'scm/resourceFolder/context']) {
  assert.deepEqual(menus[menu].filter(c => c.command === id), ['workingTree', 'untracked'].map(group => ({
    command: id, when: 'scmProvider == git && scmResourceGroup == ' + group, group: '1_modification@3',
  })));
}
assert(!menus['explorer/context']?.some(c => c.command === id));

function source(file) {
  return ts.createSourceFile(file, fs.readFileSync(path.join(root, 'src', file + '.ts'), 'utf8'), ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isTypeAliasDeclaration(n) && !ts.isInterfaceDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
const extract = (unit, name) => declaration(unit, name).getText().replace(/^export /, '');
function methods(unit, type, keys) {
  return keys.flatMap(key => {
    const list = declaration(unit, type).members.filter(n => n.name?.text === key && n.body);
    assert(list.length, type + '.' + key);
    return list.map(n => n.getText());
  }).join('\n');
}
const center = source('commands'), operations = source('operation'), repo = source('repository');
const util = source('util'), uri = source('uri'), constants = source('api/git.constants');
const scm = '../../../src/vs/workbench/contrib/scm/browser/';
const tree = source('../../../src/vs/base/common/resourceTree');
const code = [
  ...['Node', 'collect', 'ResourceTree'].map(key => extract(tree, key)),
  extract(source(scm + 'util'), 'isSCMResourceGroup'), extract(source(scm + 'scmViewPane'), 'RepositoryPaneActionRunner'),
  ...['normalizePath', 'isDescendant', 'pathEquals', 'relativePathWithNoFallback', 'relativePath'].map(key => extract(util, key)),
  extract(uri, 'isGitUri'), extract(uri, 'fromGitUri'), extract(constants, 'Status'), extract(constants, 'GitErrorCodes'),
  extract(repo, 'ResourceGroupType'), extract(repo, 'Resource'), extract(repo, 'RepositoryState'),
  extract(operations, 'OperationKind'), extract(operations, 'Operation'), extract(operations, 'OperationManager'),
  extract(center, 'Commands'), extract(center, 'command'),
  'class Center {', methods(center, 'CommandCenter', ['ignore', 'getSCMResource', 'runByRepository',
    'createCommand', 'showErrorNotification']), '}',
  'class Model {', methods(source('model'), 'Model', ['getOpenRepository', 'getRepository', 'getRepositoryForSubmodule']), '}',
  'class Repository {', methods(repo, 'Repository', ['ignore', 'run', 'retryRun']), '}',
].join('\n');
const compiled = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

class Uri {
  static file(fsPath) { return Object.assign(new Uri(), { fsPath, scheme: 'file' }); }
  with(properties) { return Object.assign(new Uri(), this, properties); }
  toString() { return this.scheme + ':' + this.fsPath; }
}
class WorkspaceEdit {
  insert(uri, at, text) { Object.assign(this, { uri, at, text }); }
}
class MenuItemAction { run(...args) { return run(...args); } }
const documents = new Map(), shown = [], errors = [], edits = [];
const window = {
  tabGroups: { activeTabGroup: {} },
  showTextDocument(doc) { shown.push(doc.uri.toString()); },
  showErrorMessage(...args) { errors.push(args); },
};
const workspace = {
  openTextDocument(target) {
    const key = target instanceof Uri ? target.fsPath : target;
    const doc = documents.get(key);
    assert.equal(target instanceof Uri ? target.scheme : 'file', doc.disk === undefined ? 'untitled' : 'file');
    doc.uri = target instanceof Uri ? target : Uri.file(target);
    return doc;
  },
  applyEdit(edit) {
    const doc = documents.get(edit.uri.fsPath);
    assert.equal(shown.includes(edit.uri.toString()), true);
    assert.deepEqual(edit.at, doc.lineAt(doc.lineCount - 1).range.end);
    edits.push(edit.text);
    if (doc.denyEdit) return false;
    doc.text += doc.text.includes('\r\n') ? edit.text.replaceAll('\n', '\r\n') : edit.text;
    return true;
  },
};
const p = path.win32;
const mocks = {
  path: p, sep: p.sep, normalize: p.normalize, relative: p.relative, isWindows: true, isMacintosh: false,
  fs: { exists: (file, cb) => cb(documents.get(file)?.disk !== undefined) }, Uri, window, WorkspaceEdit, workspace,
  MenuItemAction, TabInputNotebookDiff: class {}, ActionRunner: class {}, ApiRepository: class {}, GitError: class {},
  memoize() {}, getIconUri() {}, l10n: { t: (message, ...args) => message.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
};
const { Node, RepositoryPaneActionRunner, Commands, Center, Model, Repository, RepositoryState,
  Resource, ResourceGroupType, Status, OperationManager, relativePath } = new Function(...Object.keys(mocks), compiled +
  '\nreturn { Node, RepositoryPaneActionRunner, Commands, Center, Model, Repository, RepositoryState,' +
  ' Resource, ResourceGroupType, Status, OperationManager, relativePath };')(...Object.values(mocks));

const model = Object.assign(new Model(), { openRepositories: [], repositories: [] });
const dispatcher = Object.assign(new Center(), { model, logger: { debug() {} }, telemetryReporter: { sendTelemetryEvent() {} } });
const command = Commands.find(c => c.commandId === id);
assert.deepEqual(command.options, {});
const run = dispatcher.createCommand(id, command.key, command.method, command.options);
function fixture(root, disk, text = disk ?? '') {
  const doc = {
    disk, text, saves: 0,
    get lineCount() { return this.text.split('\n').length; },
    lineAt(line) {
      const value = this.text.split(/\r?\n/)[line];
      return { range: { end: { line, character: value.length } }, isEmptyOrWhitespace: !value.trim() };
    },
    save() {
      this.saves++;
      if (this.error) throw new Error(this.error);
      if (this.readOnly) return false;
      this.disk = this.text;
      return true;
    },
  };
  documents.set(p.join(root, '.gitignore'), doc);
  const manager = new OperationManager({ trace() {} });
  const repo = Object.assign(new Repository(), {
    root, repository: { root }, state: RepositoryState.Idle, submodules: [], refresh: 0, doc,
    workingTreeGroup: { resourceStates: [] }, indexGroup: { resourceStates: [] },
    mergeGroup: { resourceStates: [] }, untrackedGroup: { resourceStates: [] },
    _operations: manager,
    _onRunOperation: { fire(kind) { assert.equal(kind, 'Ignore'); assert(manager.shouldShowProgress()); } },
    _onDidRunOperation: { fire() { assert(manager.isIdle()); } },
    optimisticUpdateEnabled: () => false, updateModelState() { this.refresh++; },
  });
  model.openRepositories.push({ repository: repo });
  model.repositories.push(repo);
  return repo;
}
function resource(repo, name, group = 'WorkingTree', status = Status.MODIFIED) {
  const row = new Resource({}, ResourceGroupType[group], Uri.file(p.join(repo.root, name)), status, false);
  repo[group[0].toLowerCase() + group.slice(1) + 'Group'].resourceStates.push(row);
  return row;
}
function menu(context, ...selection) {
  return new RepositoryPaneActionRunner(() => selection).runAction(new MenuItemAction(), context);
}

function checkPatterns(rules) {
  const temp = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'alula-ignore-'));
  const env = { ...process.env };
  for (const key of Object.keys(env)) if (/^GIT_/i.test(key)) delete env[key];
  Object.assign(env, { GIT_CONFIG_NOSYSTEM: '1', HOME: temp, XDG_CONFIG_HOME: temp, GIT_CONFIG_GLOBAL: path.join(temp, 'no-config') });
  const git = (args, input) => execFileSync('git', args, { cwd: temp, env, input, encoding: 'utf8', windowsHide: true });
  try {
    git(['init', '-q']);
    fs.writeFileSync(path.join(temp, '.gitignore'), rules);
    const ignored = ['src/空 格/中文 😀.txt', '[a].txt', 'outABC.tmp', 'pick7.log', 'deep/plain.txt'];
    const visible = ['中文 😀.txt', 'a.txt', '!neg.txt', 'neg.txt', '#hash.txt', 'pick77.log', 'deep/src/空 格/中文 😀.txt'];
    const input = [...ignored, ...visible].join('\0') + '\0';
    assert.deepEqual(git(['check-ignore', '-z', '--stdin'], input).split('\0').filter(Boolean), ignored);
    for (const file of [...ignored, ...visible]) {
      fs.mkdirSync(path.dirname(path.join(temp, file)), { recursive: true });
      fs.writeFileSync(path.join(temp, file), 'test');
    }
    const files = git(['ls-files', '--others', '--exclude-standard', '-z']).split('\0').filter(Boolean);
    assert.deepEqual(files.sort(), ['.gitignore', ...visible].sort());
    console.log('git check-ignore matched:', ignored.join(', '), '| visible:', visible.join(', '));
  } finally {
    fs.rmSync(temp, { recursive: true, force: true });
  }
}

(async () => {
  const a = fixture('C:\\A', 'keep\n', 'keep\nunsaved 😀'), b = fixture('C:\\B');
  const row = resource(a, 'Sub/one file');
  const other = resource(b, 'Sub/two');
  const separate = resource(a, 'untracked', 'Untracked', Status.UNTRACKED);
  await run();
  window.activeTextEditor = { document: { uri: separate.resourceUri } };
  await run(); // getSCMResource does not search the separate untracked group.
  await run({ resourceUri: separate.resourceUri }); // Not an extension Resource.
  assert.deepEqual(shown, []);
  window.activeTextEditor.document.uri = row.resourceUri;
  await run(undefined);
  assert.deepEqual(shown, ['file:C:\\A\\.gitignore']);
  assert.equal(a.doc.disk, 'keep\nunsaved 😀\nSub/one file\n');
  assert.equal(edits.at(-1), '\nSub/one file\n');
  assert.equal(a.refresh, 1);

  // Folder selection flattens its leaves. A selected child and its parent
  // can append the same path twice. Each repository opens a single document.
  const folder = new Node(Uri.file('C:\\A\\Sub'), 'Sub', {});
  const second = resource(a, 'Sub/中文 😀');
  folder.set('one', new Node(row.resourceUri, 'one', {}, row));
  folder.set('two', new Node(second.resourceUri, 'two', {}, second));
  await menu(folder, folder, other, row, separate, { provider: {}, resources: [] });
  assert.equal(a.doc.disk, 'keep\nunsaved 😀\nSub/one file\nSub/one file\nSub/中文 😀\nSub/one file\nuntracked\n');
  assert.equal(b.doc.disk, 'Sub/two\n');
  assert(shown.includes('untitled:C:\\B\\.gitignore'));
  assert.deepEqual([a.refresh, b.refresh], [2, 1]);
  await menu(other, row, separate); // Right-click outside selection.
  assert.equal(b.doc.disk, 'Sub/two\nSub/two\n');
  assert.deepEqual([a.refresh, b.refresh], [2, 2]);

  const c = fixture('C:\\C', 'old\r\n');
  const staged = resource(c, 'stage', 'Index', Status.INDEX_MODIFIED);
  const conflict = resource(c, 'conflict', 'Merge', Status.BOTH_MODIFIED);
  window.activeTextEditor.document.uri = staged.resourceUri;
  await run({}); // Invalid first argument falls back to active SCM resource.
  window.activeNotebookEditor = { notebook: { uri: conflict.resourceUri } };
  await run();
  window.activeNotebookEditor = undefined;
  assert.equal(c.doc.disk, 'old\r\nstage\r\nconflict\r\n');
  assert.deepEqual(edits.slice(-2), ['stage\n', 'conflict\n']);
  const sub = fixture('C:\\C\\module');
  c.submodules.push({ path: 'module' });
  await run(resource(sub, ''), resource(sub, 'inside'));
  assert.equal(c.doc.disk, 'old\r\nstage\r\nconflict\r\nmodule\r\n');
  assert.equal(sub.doc.disk, 'inside\n');
  assert.equal(relativePath('C:\\CASE', 'c:\\case\\MiXeD\\File'), 'MiXeD\\File');

  const special = fixture('C:\\patterns', 'neg.txt\n');
  const names = ['src/空 格/中文 😀.txt', '[a].txt', '!neg.txt', '#hash.txt', 'out*.tmp', 'pick?.log', 'plain.txt'];
  await run(...names.map(name => resource(special, name)));
  assert.equal(special.doc.disk, 'neg.txt\nsrc/空 格/中文 😀.txt\n\\[a].txt\n!neg.txt\n#hash.txt\nout*.tmp\npick?.log\nplain.txt\n');
  checkPatterns(special.doc.disk);

  const d = fixture('C:\\readonly', 'old\n  ');
  const readOnly = resource(d, 'name');
  d.doc.readOnly = true;
  await run(readOnly);
  assert.equal(d.doc.text, 'old\n  name\n'); // Whitespace-only last line.
  assert.equal(d.doc.disk, 'old\n  ');
  assert.deepEqual(errors, []);
  d.doc.denyEdit = true;
  await run(readOnly);
  assert.equal(d.doc.text, 'old\n  name\n');
  assert.equal(d.doc.saves, 2); // Even when applyEdit returned false.
  assert.deepEqual(errors, []);
  d.doc.denyEdit = false;
  d.doc.error = 'read only';
  await run(readOnly);
  assert.deepEqual(errors, [['Git: read only', { modal: true }, 'Open Git Log']]);
  assert.equal(d.refresh, 3);
  assert.equal(d.doc.disk, 'old\n  ');
  console.log('PASS git-17 ignore: menus, active resource, folders, multi-root, duplicates, dirty edits, save failures and Git matching');
})().catch(error => { console.error(error); process.exitCode = 1; });
