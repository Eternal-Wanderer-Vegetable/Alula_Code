// Pin the Git command, Explorer rename handler, working-copy move and dirty
// model restoration. Host services and timers are simulated. Both moves use
// actual files and Git indexes in disposable repositories.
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
const { commands, menus, configuration } = json('package.json').contributes;
const id = 'git.rename', entry = commands.find(c => c.command === id);
assert.equal(json('package.nls.json')[entry.title.slice(1, -1)], 'Rename');
assert.equal(entry.enablement, '!operationInProgress');
assert.deepEqual(Object.keys(menus).filter(m => menus[m].some(c => c.command === id)), ['commandPalette']);
assert.equal(menus.commandPalette.find(c => c.command === id).when,
  'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0 && resourceScheme == file && scmActiveResourceRepository');
let autorefresh = configuration.properties['git.autorefresh'].default;
assert.equal(autorefresh, true);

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
const util = source('util'), model = source('model'), cli = source('git');
const workbench = file => source('../../../src/vs/workbench/' + file);
const explorer = workbench('contrib/files/browser/fileActions'), bulk = workbench('contrib/bulkEdit/browser/bulkFileEdits');
const code = [
  ...['normalizePath', 'isDescendant', 'pathEquals', 'relativePathWithNoFallback', 'relativePath'].map(key => extract(util, key)),
  extract(source('api/git.constants'), 'GitErrorCodes'), extract(cli, 'GitError'), extract(repo, 'RepositoryState'),
  extract(operations, 'OperationKind'), extract(operations, 'Operation'), extract(operations, 'OperationManager'),
  extract(center, 'Commands'), extract(center, 'command'),
  'class Center {', methods(center, 'CommandCenter', ['rename', 'createCommand', 'showErrorNotification']), '}',
  extract(model, 'RepositoryPick'), 'class Model {', methods(model, 'Model', ['pickRepository', 'getOpenRepository', 'getRepository']), '}',
  'class Repository {', methods(repo, 'Repository', ['move', 'run', 'retryRun', 'status', 'onFileChange',
    'eventuallyUpdateWhenIdleAndWait', 'updateWhenIdleAndWait', 'whenIdleAndFocused']), '}',
  'class Git {', methods(cli, 'Repository', ['move']), '}',
  ...['refreshIfSeparator', 'getWellFormedFileName', 'trimLongName', 'validateFileName', 'renameHandler'].map(key => extract(explorer, key)),
  extract(bulk, 'RenameEdit'), extract(bulk, 'RenameOperation'),
  'class Copies {', methods(workbench('services/workingCopy/common/workingCopyFileService'),
    'WorkingCopyFileService', ['move', 'doMoveOrCopy']), '}',
  'class Models {', methods(workbench('services/textfile/common/textFileEditorModelManager'), 'TextFileEditorModelManager',
    ['onWillRunWorkingCopyFileOperation', 'onDidFailWorkingCopyFileOperation', 'onDidRunWorkingCopyFileOperation']), '}',
].join('\n');
const compiled = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

class Uri {
  constructor(fsPath) { this.fsPath = this.path = fsPath; }
  static file(file) { return new Uri(file); }
  toString() { return this.fsPath; }
}
let answer, choose, pending;
const prompts = [], events = [], errors = [], picks = [];
const window = {
  state: { focused: true },
  showQuickPick(items, options) { picks.push(items.map(item => item.label)); return items[choose]; },
  showInputBox(options) { prompts.push(options); return answer; },
  showErrorMessage(...args) { errors.push(args); },
};
const localize = (message, ...args) => message.replace(/\{(\d+)\}/g, (_, i) => args[i]);
const mocks = {
  path, sep: path.sep, normalize: path.normalize, relative: path.relative, isWindows: process.platform === 'win32',
  isMacintosh: process.platform === 'darwin', Uri, window, ViewColumn: { Active: -1 }, ApiRepository: class {}, memoize() {},
  commands: { executeCommand(...args) { events.push(args); return false; } },
  l10n: { t: localize }, nls: { localize: (_, ...args) => localize(...args) },
  workspace: { getConfiguration: () => ({ get: key => key === 'autorefresh' && autorefresh }) },
  debounce(ms) { assert.equal(ms, 1000); return () => {}; },
  throttle(_, key, descriptor) {
    const original = descriptor.value;
    descriptor.value = function () { return pending = original.call(this); };
  },
  timeout(ms) { assert.equal(ms, 5000); },
  IExplorerService: 'explorer', INotificationService: 'notify', IConfigurationService: 'config',
  IRemoteAgentService: 'remote', IPathService: 'paths', IWorkingCopyFileService() {}, IFileService() {},
  OS: process.platform, Severity: { Error: 'error' }, UndoConfirmLevel: { Verbose: 'verbose' },
  resources: { joinPath: (parent, name) => Uri.file(path.join(parent.fsPath, name)) },
  coalesce: list => list.filter(Boolean), trim: s => s, rtrim: s => s,
  ResourceFileEdit: class { constructor(source, target) { Object.assign(this, { source, target }); } },
  FileOperation: { MOVE: 1, COPY: 2 }, CancellationToken: {}, Promises: { settled: list => Promise.all(list) },
  createTextBufferFactoryFromSnapshot: value => value, PLAINTEXT_LANGUAGE_ID: 'plaintext',
};
const types = new Function(...Object.keys(mocks), compiled +
  '\nreturn { Commands, Center, Model, Repository, RepositoryState, OperationManager, Git, GitError,' +
  ' renameHandler, RenameEdit, RenameOperation, Copies, Models };')(...Object.values(mocks));

const temp = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'alula-move-'));
const env = { ...process.env };
for (const key of Object.keys(env)) if (/^GIT_/i.test(key)) delete env[key];
Object.assign(env, { GIT_CONFIG_NOSYSTEM: '1', HOME: temp, XDG_CONFIG_HOME: temp, GIT_CONFIG_GLOBAL: path.join(temp, 'no-config') });
function git(cwd, ...args) {
  return execFileSync('git', args, { cwd, env, windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
}
const sourcePath = '子 目录/中文 😀.txt', moved = '目标/改名 😀.txt', exists = '目标/已存在.txt';
const bytes = note => Buffer.from('\uFEFF' + 'stable line 中文 😀\r\n'.repeat(10) + note + '\r\n');
function setup(name) {
  const cwd = path.join(temp, name);
  const file = name => path.join(cwd, name);
  fs.mkdirSync(file('子 目录'), { recursive: true });
  fs.mkdirSync(file('目标'));
  git(cwd, 'init', '-q', '-b', 'main');
  git(cwd, 'config', 'core.autocrlf', 'false');
  for (const name of [sourcePath, exists, 'Case.txt', 'unrelated']) fs.writeFileSync(file(name), bytes('HEAD'));
  git(cwd, 'add', '--all');
  git(cwd, '-c', 'user.name=Test', '-c', 'user.email=test@example.invalid', 'commit', '-qm', 'baseline');
  fs.writeFileSync(file(sourcePath), bytes('staged'));
  fs.writeFileSync(file('unrelated'), bytes('other staged'));
  git(cwd, 'add', '--all');
  fs.writeFileSync(file(sourcePath), bytes('working'));
  const index = () => git(cwd, 'ls-files', '--stage', '-z');
  const status = () => git(cwd, '--no-optional-locks', 'status', '--porcelain', '-z', '-uall').toString().split('\0');
  const base = index();
  const manager = new types.OperationManager({ trace() {} }), refresh = [];
  const backend = Object.assign(new types.Git(), {
    exec(args) {
      events.push(args);
      assert.equal(args[0], 'mv');
      try { git(cwd, ...args); } catch (e) { throw new types.GitError({ stderr: e.stderr.toString() }); }
    },
  });
  const repository = Object.assign(new types.Repository(), {
    root: cwd, repository: backend, submodules: [], state: types.RepositoryState.Idle,
    _operations: manager, operations: manager, logger: { trace() {} },
    _onRunOperation: { fire(kind) { assert(manager.shouldShowProgress()); } },
    _onDidRunOperation: { fire() { assert(manager.isIdle()); } },
    optimisticUpdateEnabled: () => false, updateModelState() { refresh.push(status()); },
  });
  return { cwd, file, status, index, base, repository, refresh };
}

async function explicit(a, b) {
  const model = Object.assign(new types.Model(), { openRepositories: [b, a] });
  const dispatcher = Object.assign(new types.Center(), { model, telemetryReporter: { sendTelemetryEvent() {} } });
  const command = types.Commands.find(c => c.commandId === id);
  assert.equal(command.options.repository, true);
  const run = dispatcher.createCommand(id, command.key, command.method, command.options);
  const uri = Uri.file(a.file(sourcePath));
  const doc = { fileName: uri.fsPath, uri, isDirty: true, save() { assert.fail('no pre-save'); } };
  window.activeTextEditor = { document: doc };
  await run(); // Cancel the repository picker.
  assert.deepEqual(picks[0], ['explicit', 'other']);
  assert.equal(prompts.length, 0);
  choose = 0;
  await run();
  const from = path.normalize(sourcePath);
  assert.deepEqual(prompts.at(-1), { value: from, valueSelection: [from.length - path.basename(from).length, from.length] });
  answer = '  ';
  await run();
  assert.deepEqual(events, []);
  for (answer of [exists, '../other/cross.txt']) {
    await run(uri);
    assert.deepEqual(events.pop(), ['mv', from, answer]);
    assert.deepEqual(events, []);
    assert.deepEqual(a.index(), a.base);
    assert.deepEqual(b.index(), b.base);
    assert(!fs.existsSync(b.file('cross.txt')));
    assert.deepEqual(fs.readFileSync(a.file(sourcePath)), bytes('working'));
    assert.deepEqual(fs.readFileSync(a.file(exists)), bytes('HEAD'));
  }
  assert.equal(errors.length, 2);
  autorefresh = false;
  answer = '  ' + moved + '  ';
  await run(uri);
  assert.deepEqual(events, [
    ['mv', from, moved],
    ['workbench.action.closeActiveEditor'],
    ['vscode.open', Uri.file(a.file(moved)), { viewColumn: -1 }],
  ]);
  // Simulated close returned false. The handler did not check or transfer the dirty model.
  assert.equal(doc.isDirty, true);
  assert.equal(a.refresh.length, 3);
  assert(!fs.existsSync(a.file(sourcePath)));
  assert.deepEqual(git(a.cwd, 'show', 'HEAD:' + sourcePath), bytes('HEAD'));
  assert.deepEqual(git(a.cwd, 'show', ':' + moved), bytes('staged'));
  assert.deepEqual(fs.readFileSync(a.file(moved)), bytes('working'));
  assert.deepEqual(git(a.cwd, 'show', ':unrelated'), bytes('other staged'));
  const state = a.status();
  assert.equal(state[state.indexOf('RM ' + moved) + 1], sourcePath);
  assert.deepEqual(a.refresh.at(-1), state);
  answer = 'case.txt';
  await run(uri, Uri.file(a.file('Case.txt')));
  assert.deepEqual(events.at(-3), ['mv', 'Case.txt', 'case.txt']);
  assert(fs.readdirSync(a.cwd).includes('case.txt'));
  assert(!fs.readdirSync(a.cwd).includes('Case.txt'));
  assert.deepEqual(git(a.cwd, 'show', ':case.txt'), bytes('HEAD'));
}

async function ordinary(a, b) {
  const uri = Uri.file(a.file(sourcePath)), draft = 'unsaved 草稿 😀';
  const identity = { extUri: {
    isEqual: (a, b) => a.path === b.path,
    isEqualOrParent: (a, b) => a.path === b.path || a.path.startsWith(b.path + path.sep),
  }, asCanonicalUri: uri => uri };
  const model = {
    resource: uri, dirty: true, getLanguageId: () => 'plaintext', getEncoding: () => 'utf8bom',
    isDirty() { return this.dirty; }, createSnapshot: () => draft,
    revert(options) { assert.deepEqual(options, { soft: true }); this.dirty = false; },
    setDirty(value) { this.dirty = value; },
  };
  const restored = [];
  const models = Object.assign(new types.Models(), {
    uriIdentityService: identity, models: [model], mapCorrelationIdToModelsToRestore: new Map(),
    get: () => model, resolve(target, options) { restored.push([target.path, options]); },
  });
  function fire(method) {
    return { async fireAsync(e) {
      const promises = [];
      models[method]({ ...e, waitUntil: value => promises.push(value) });
      await Promise.all(promises);
    } };
  }
  const fileService = {
    canMove: (_, target) => fs.existsSync(target.path) ? new Error('already exists') : true,
    move(source, target) {
      assert.equal(model.dirty, false);
      fs.renameSync(source.path, target.path);
    },
  };
  const copies = Object.assign(new types.Copies(), {
    fileService, uriIdentityService: identity, correlationIds: 0, runFileOperationParticipants() {},
    getDirty: file => model.dirty && file.path === model.resource.path ? [model] : [],
    _onWillRunWorkingCopyFileOperation: fire('onWillRunWorkingCopyFileOperation'),
    _onDidFailWorkingCopyFileOperation: fire('onDidFailWorkingCopyFileOperation'),
    _onDidRunWorkingCopyFileOperation: fire('onDidRunWorkingCopyFileOperation'),
  });
  const move = (source, target) => new types.RenameOperation(
    [new types.RenameEdit(target, source, {})], {}, copies, fileService).perform({});
  const stat = { resource: uri, name: path.basename(uri.path),
    parent: { resource: Uri.file(path.dirname(uri.path)), getChild() {} } };
  let edit;
  const services = {
    explorer: {
      getContext: () => [stat], setEditable(_, next) { edit = next; },
      applyBulkEdit: ([entry]) => move(entry.source, entry.target),
    },
    config: { getValue: () => ({ explorer: {} }) }, remote: { getEnvironment() {} },
    notify: { error: error => assert.fail(error) }, paths: { hasValidBasename: () => true },
  };
  const rename = () => types.renameHandler({ get: key => services[key] });
  const target = '子 目录/新名称.txt';
  await rename();
  assert.equal(edit.validationMessage('/absolute').severity, 'error');
  await edit.onFinish('新名称.txt', false);
  assert(fs.existsSync(uri.path));
  await rename();
  assert.equal(edit.validationMessage('新名称.txt'), null);
  await edit.onFinish('新名称.txt', true);
  assert.deepEqual(restored[0], [a.file(target), { reload: { async: false }, contents: draft, encoding: 'utf8bom' }]);
  assert.deepEqual(fs.readFileSync(a.file(target)), bytes('working'));
  assert.deepEqual(a.index(), a.base);
  assert(a.status().includes('MD ' + sourcePath));
  assert(a.status().includes('?? ' + target));

  // File-change notifications are delivered by the host. Unlike git.rename,
  // disabling autorefresh suppresses the status query, not the filesystem move.
  a.repository.onFileChange(uri);
  assert.equal(pending, undefined);
  autorefresh = true;
  a.repository.isRepositoryHuge = true;
  a.repository.onFileChange(uri);
  assert.equal(pending, undefined);
  a.repository.isRepositoryHuge = false;
  a.repository.onFileChange(uri);
  await pending;
  assert.deepEqual(a.refresh, [a.status()]);

  model.resource = Uri.file(a.file(target));
  model.dirty = true;
  await assert.rejects(move(model.resource, Uri.file(a.file(exists))), /already exists/);
  assert(model.dirty);
  await assert.rejects(move(model.resource, Uri.file(a.file('missing/no.txt'))), /ENOENT/);
  assert(model.dirty);
  await move(model.resource, Uri.file(a.file(moved)));
  assert.deepEqual(fs.readFileSync(a.file(moved)), bytes('working'));
  assert.deepEqual(a.index(), a.base);
  model.resource = Uri.file(a.file(moved));
  model.dirty = true;
  await move(model.resource, Uri.file(b.file('cross.txt')));
  assert.equal(restored.at(-1)[1].contents, draft);
  assert.deepEqual(fs.readFileSync(b.file('cross.txt')), bytes('working'));
  assert.deepEqual(a.index(), a.base);
  assert.deepEqual(b.index(), b.base);
  assert(a.status().includes('MD ' + sourcePath));
  assert(b.status().includes('?? cross.txt'));
}

(async () => {
  const other = setup('other');
  await explicit(setup('explicit'), other);
  await ordinary(setup('explorer'), other);
  console.log('PASS git-17 move: command, selection, cancel, errors, RM vs MD + ??, case, cross-root, dirty models and autorefresh');
})().catch(error => { console.error(error); process.exitCode = 1; })
  .finally(() => fs.rmSync(temp, { recursive: true, force: true }));
