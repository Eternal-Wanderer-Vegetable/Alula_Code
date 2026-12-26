// Execute the pinned Git extension and workbench merge entry points.
// Git commands, document loading, editor service and saves use in-memory fakes.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { api, ts, document } = require('./markers.cjs');

const git = path.join(process.argv[2], 'extensions/git');
const browser = path.join(api, '../../contrib/mergeEditor/browser');
const json = file => JSON.parse(fs.readFileSync(path.join(git, file), 'utf8'));
const { commands, menus, configuration } = json('package.json').contributes;
const defaults = Object.fromEntries(Object.entries(configuration.properties).map(([k, v]) => [k, v.default]));
const open = 'git.openMergeEditor', migration = 'git.openWorktreeMergeEditor', change = 'git.openChange';
assert.equal(defaults['git.mergeEditor'], false);
assert.equal(defaults['git.openDiffOnClick'], true);
assert.equal(defaults['git.showInlineOpenFileAction'], true);
assert.equal(json('package.nls.json')[commands.find(c => c.command === open).title.slice(1, -1)], 'Resolve in Merge Editor');
assert.equal(menus.commandPalette.find(c => c.command === open).when, 'false');
assert.equal(menus['editor/content'].find(c => c.command === open).when,
  'config.git.enabled && !git.missing && !isInDiffEditor && !isMergeEditor && resource in git.mergeChanges && git.activeResourceHasMergeConflicts');
assert(!commands.some(c => c.command === migration));
assert(!Object.values(menus).flat().some(c => c.command === migration));
assert.deepEqual(menus['scm/resourceState/context'].filter(c => c.group === 'inline@1' && c.when.includes('scmResourceGroup == merge'))
  .map(c => [c.command, c.when.split(' && ').slice(-2)]), [
  ['git.openFile2', ['config.git.showInlineOpenFileAction', 'config.git.openDiffOnClick']],
  [change, ['config.git.showInlineOpenFileAction', '!config.git.openDiffOnClick']],
]);

function source(file, root = path.join(git, 'src')) {
  return ts.createSourceFile(file, fs.readFileSync(path.join(root, file + '.ts'), 'utf8'), ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isTypeAliasDeclaration(n) && !ts.isInterfaceDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
function extract(unit, name) {
  return declaration(unit, name).getText().replace(/^export /, '');
}
function subset(unit, cls, keys) {
  const members = declaration(unit, cls).members;
  return 'class ' + cls + ' {\n' + keys.map(key => members.find(m =>
    key === 'constructor' ? ts.isConstructorDeclaration(m) : m.name?.text === key).getText()).join('\n') + '\n}';
}
const uri = source('uri'), repository = source('repository'), provider = source('fileSystemProvider');
const action = source('commands/commands', browser), factory = source('mergeEditorInputModel', browser);
const code = [
  extract(source('api/git.constants'), 'Status'),
  ...['isGitUri', 'toGitUri', 'fromGitUri', 'toMergeUris'].map(name => extract(uri, name)),
  extract(repository, 'ResourceGroupType'), extract(repository, 'ResourceCommandResolver'),
  subset(repository, 'Resource', ['constructor', 'resourceUri', 'renameResourceUri', 'leftUri', 'rightUri',
    'resources', 'type', 'command', 'open', 'openFile', 'openChange']),
  subset(source('commands'), 'CommandCenter', ['openMergeEditor', 'openWorktreeMergeEditor', 'openChange', 'getSCMResource']),
  subset(source('model'), 'Model', ['onDidChangeActiveTextEditor']),
  extract(provider, 'sanitizeRef'), subset(provider, 'GitFileSystemProvider', ['stat', 'readFile']),
  subset(source('git'), 'Repository', ['buffer', 'getObjectDetails']),
  extract(source('mergeEditorInput', browser), 'MergeEditorInputData'),
  extract(action, 'IRelaxedOpenArgs'), extract(action, 'OpenMergeEditor'),
  extract(factory, 'toInputData'), subset(factory, 'WorkspaceMergeEditorModeFactory', ['createInputModel']),
].join('\n');

class Uri {
  static file(path) { return new Uri({ scheme: 'file', path }); }
  static revive(value) { return value; }
  constructor(data) { Object.assign(this, { authority: '', fragment: '', query: '' }, data); }
  get fsPath() { return this.path; }
  with(data) { return new Uri({ ...this, ...data }); }
  toString() { return this.scheme + ':' + this.path + '?' + this.query; }
}
class TabInputText { constructor(uri) { this.uri = uri; } }
const file = Uri.file('/repo/中文 😀.txt');
const doc = document(file, ['<<<<<<< HEAD', 'ours', '=======', 'theirs', '>>>>>>> topic']);
const window = { activeTextEditor: { document: doc }, tabGroups: { activeTabGroup: { activeTab: { input: new TabInputText(file) } } } };
const settings = { ...defaults }, bindings = new Map(), context = new Map(), log = [], opened = [];
const services = {
  window, Uri, URI: Uri, TabInputText, path: path.posix, pathEquals: (a, b) => a === b,
  l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, n) => args[n]) },
  command: id => (_, method) => { bindings.set(id, method); }, memoize() {},
  workspace: {
    getConfiguration: section => ({ get: (key, fallback) => settings[section + '.' + key] ?? fallback }),
    openTextDocument: async () => doc,
  },
  commands: { executeCommand(id, ...args) {
    if (id === 'setContext') return context.set(...args);
    log.push([id, ...args]);
    if (bindings.has(id)) return center[bindings.get(id)](...args);
    if (id === openAction.desc.id) openAction.run({ get: () => ({ openEditor: input => opened.push(input) }) }, ...args);
  } },
  Action2: class { constructor(desc) { this.desc = desc; } }, localize2: (_, text) => text, IEditorService: {},
  FileSystemError: { FileNotFound: () => new Error('missing Git object') }, FileType: { File: 1 }, exec: async child => child,
  console: { error() {} }, onUnexpectedError() {}, DisposableStore: class { add() {} },
  MergeEditorModel: {}, WorkspaceMergeEditorInputModel: {}, MergeDiffComputer: {}, conflictMarkers: { start: '<<<<<<<' },
};
const compiled = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;
const { Status, ResourceCommandResolver, Resource, CommandCenter, Model, GitFileSystemProvider, Repository,
  OpenMergeEditor, WorkspaceMergeEditorModeFactory, fromGitUri } = new Function(...Object.keys(services), compiled +
  '\nreturn { Status, ResourceCommandResolver, Resource, CommandCenter, Model, GitFileSystemProvider, Repository,' +
  ' OpenMergeEditor, WorkspaceMergeEditorModeFactory, fromGitUri };')(...Object.values(services));
const openAction = new OpenMergeEditor();
assert.equal(openAction.desc.id, '_open.mergeEditor');
assert.deepEqual([...bindings.keys()], [open, migration, change]);

const local = 'a'.repeat(40), remote = 'b'.repeat(40);
const objects = new Map([[':1:中文 😀.txt', 'base'], [':2:中文 😀.txt', 'ours'], [':3:中文 😀.txt', 'theirs']]);
const gitRepo = Object.assign(new Repository(), {
  sanitizeRelativePath: name => path.posix.relative('/repo', name),
  lsfiles(name) {
    return ['1', '2', '3'].map(stage => ({ stage, mode: '100644', object: ':' + stage + ':' + this.sanitizeRelativePath(name) }))
      .filter(entry => objects.has(entry.object));
  },
  exec([cmd, flag, object]) {
    assert.deepEqual([cmd, flag], ['cat-file', '-s']);
    return { stdout: String(Buffer.byteLength(objects.get(object))) };
  },
  stream([cmd, flag, spec]) {
    assert.deepEqual([cmd, flag], ['show', '--textconv']);
    if (!objects.has(spec)) throw new Error('object missing');
    return { stdout: Buffer.from(objects.get(spec)), exitCode: 0 };
  },
});
const lookups = [], diffs = [];
let commits = false, renamed = false;
const repo = {
  root: '/repo', submodules: [], mergeGroup: {}, indexGroup: { resourceStates: [] }, workingTreeGroup: { resourceStates: [] },
  getCommit(ref) {
    lookups.push(ref);
    if (ref === 'HEAD') return { hash: local, refNames: ['HEAD -> main', 'origin/main'] };
    if (!commits) throw new Error('no merge head');
    return { hash: remote, refNames: ['topic'] };
  },
  diffBetween(a, b) {
    diffs.push([a, b]);
    return renamed ? [{ uri: file, originalUri: Uri.file(b === 'HEAD' ? '/repo/their-old' : '/repo/our-old') }] : [];
  },
  getEmptyTree: () => 'empty tree', buffer: (ref, name) => gitRepo.buffer(ref, name),
  getObjectDetails: (ref, name) => gitRepo.getObjectDetails(ref, name),
};
const model = Object.assign(new Model(), { getRepository: uri => uri.fsPath.startsWith('/repo/') ? repo : undefined, repositories: [repo] });
const center = Object.assign(new CommandCenter(), { model, logger: { debug() {} } });
const files = Object.assign(new GitFileSystemProvider(), { model, getOrOpenRepository: () => repo, cache: new Map(), logger: { warn() {} } });
const resolver = new ResourceCommandResolver(repo);
function row(type) {
  const resource = new Resource(resolver, 0, file, type, true);
  repo.mergeGroup.resourceStates = [resource];
  return resource;
}
const run = (id, ...args) => center[bindings.get(id)](...args);
function checkMerge(label1, ref1, label2, ref2) {
  const { base, input1, input2, result, options } = opened.at(-1);
  assert.deepEqual(fromGitUri(base.resource), { path: file.path, ref: ':1' });
  assert.equal(result.resource, file);
  assert.equal(options.preserveFocus, true);
  assert.deepEqual([input1.label, fromGitUri(input1.resource).ref, input2.label, fromGitUri(input2.resource).ref],
    [label1, ref1, label2, ref2]);
  return opened.at(-1);
}

// Resolve the real workspace factory up to its calls to instantiate the editor model.
// Only the text service simulates binary rejection and the result model records saves.
const saves = [];
const resultModel = { resource: file, save: options => saves.push(options),
  textEditorModel: { uri: file, getLinesContent: () => doc.content } };
const workspaceFactory = Object.assign(new WorkspaceMergeEditorModeFactory(), {
  _textModelService: { async createModelReference(uri) {
    if (uri === file) return { object: { ...resultModel, getLanguageId: () => 'text' } };
    const bytes = await files.readFile(uri);
    if (bytes.includes(0)) throw new Error('binary model refused');
    return { object: { textEditorModel: bytes.toString() } };
  } },
  _modelService: { createModel: text => text }, _languageService: { createById: id => id },
  textFileService: { files: { models: [resultModel] } },
  _instantiationService: { createInstance(type, ...args) {
    if (type === services.MergeEditorModel) {
      const [base, first, second, result, , options] = args;
      assert.equal(result, resultModel.textEditorModel);
      return [base, first.textModel, second.textModel, options.resetResult];
    }
    if (type === services.WorkspaceMergeEditorInputModel) return args[0];
  } },
});
function resolve({ base, input1, input2, result }) {
  const input = side => ({ uri: side.resource, title: side.label });
  return workspaceFactory.createInputModel({ base: base.resource, input1: input(input1), input2: input(input2), result: result.resource });
}

(async () => {
  const modified = row(Status.BOTH_MODIFIED);
  await modified.open();
  assert.deepEqual(log.at(-1).slice(0, 3), ['vscode.open', file, { override: false }]);
  await run(change, file);
  assert.equal(log.at(-1)[0], 'vscode.open');
  for (const [lines, enabled] of [[['no marker'], false], [[' ======='], false], [['other', '======='], true], [doc.content, true]]) {
    window.activeTextEditor.document = document(file, lines);
    model.onDidChangeActiveTextEditor();
    assert.equal(context.get('git.activeResourceHasMergeConflicts'), enabled);
  }
  repo.mergeGroup.resourceStates = [];
  model.onDidChangeActiveTextEditor();
  assert.equal(context.get('git.activeResourceHasMergeConflicts'), false);
  await run(open, modified);
  await run(open, Uri.file('/elsewhere'));
  assert.equal(opened.length, 0);
  await run(open); // Active TabInputText, independent of SCM click settings.
  const staged = checkMerge('Incoming', ':3', 'Current', ':2');
  assert.deepEqual(await resolve(staged), ['base', 'theirs', 'ours', true]);
  assert.deepEqual(lookups, ['HEAD', 'MERGE_HEAD']);

  settings['git.mergeEditor'] = true;
  settings['git.openDiffOnClick'] = false;
  const added = row(Status.BOTH_ADDED);
  await added.open();
  assert.deepEqual(log.at(-1), ['vscode.open', file]);
  await run(change); // Explicit Open Changes bypasses openDiffOnClick.
  assert.equal(opened.length, 2);
  objects.delete(':1:中文 😀.txt');
  // A missing stage can inherit the first index entry's size but never its content.
  assert.equal((await files.stat(staged.base.resource)).size, Buffer.byteLength('ours'));
  await assert.rejects(files.readFile(staged.base.resource), /missing Git object/);
  assert.deepEqual(await resolve(checkMerge('Incoming', ':3', 'Current', ':2')), ['', 'theirs', 'ours', true]);
  objects.set(':1:中文 😀.txt', 'base');
  settings['git.openDiffOnClick'] = true;
  for (const [type, missing, present, label] of [
    [Status.DELETED_BY_US, 2, 3, 'Theirs'], [Status.DELETED_BY_THEM, 3, 2, 'Ours'],
  ]) {
    const key = ':' + missing + ':' + path.posix.basename(file.path), value = objects.get(key);
    objects.delete(key);
    await row(type).open();
    const [command, left, right, title] = log.at(-1);
    assert.deepEqual([command, fromGitUri(left).ref, fromGitUri(right).ref, title],
      ['vscode.diff', '~1', '~' + present, '中文 😀.txt (' + label + ')']);
    assert.equal((await files.readFile(right)).toString(), present === 2 ? 'ours' : 'theirs');
    await run(open, file);
    await assert.rejects(resolve(opened.at(-1)), /missing Git object/);
    objects.set(key, value);
  }
  objects.set(':2:中文 😀.txt', Buffer.from([0, 255]));
  await assert.rejects(resolve(staged), /binary model refused/);
  assert.equal(saves.length, 2); // Neither missing inputs nor rejected text models reach save.
  objects.set(':2:中文 😀.txt', 'replaced');
  assert.deepEqual(await resolve(staged), ['base', 'theirs', 'replaced', true]);
  repo.rebaseCommit = {};
  await run(open, file);
  checkMerge('Current', ':2', 'Incoming', ':3');
  repo.rebaseCommit = undefined;
  doc.content[4] = '>>>>>>> Stashed changes';
  await row(Status.BOTH_MODIFIED).open();
  checkMerge('Stashed Changes', ':3', 'Current', ':2');
  await run(change, file);
  assert.equal(log.at(-2)[0], open);
  await row(Status.BOTH_MODIFIED).openFile();
  assert.deepEqual(log.at(-1), ['vscode.open', file]);
  repo.isWorktreeMigrating = true;
  await run(change, row(Status.BOTH_MODIFIED));
  assert.equal(log.at(-2)[0], migration);
  checkMerge('Workspace', ':2', 'Worktree', ':3');
  repo.isWorktreeMigrating = false;
  doc.content[4] = '>>>>>>> topic';

  commits = true;
  for (const rebasing of [false, true]) {
    repo.rebaseCommit = rebasing ? {} : undefined;
    const other = rebasing ? 'REBASE_HEAD' : 'MERGE_HEAD';
    await run(change, row(Status.BOTH_MODIFIED));
    assert.deepEqual(lookups.slice(-2), ['HEAD', other]);
    assert.deepEqual(diffs.slice(-2), [[other, 'HEAD'], ['HEAD', other]]);
    const request = rebasing ? checkMerge('Current', local, 'Incoming', remote) : checkMerge('Incoming', remote, 'Current', local);
    const [current, incoming] = rebasing ? [request.input1, request.input2] : [request.input2, request.input1];
    assert.deepEqual([current.description, current.detail, incoming.description, incoming.detail],
      ['$(git-commit) aaaaaaa', ' main, origin/main', '$(git-commit) bbbbbbb', 'topic']);
  }
  renamed = true;
  repo.rebaseCommit = undefined;
  await run(open, file);
  const request = checkMerge('Incoming', remote, 'Current', local);
  objects.set(remote + ':their-old', 'their commit');
  objects.set(local + ':our-old', 'our commit');
  assert.deepEqual(await resolve(request), ['base', 'their commit', 'our commit', true]);
  objects.delete(':3:中文 😀.txt');
  await assert.rejects(resolve(staged), /missing Git object/);
  assert.deepEqual(await resolve(request), ['base', 'their commit', 'our commit', true]);
  console.log('PASS git-15 mergeeditor: SCM defaults, explicit changes, editor context, worktree, stash, stages, add/add, delete/modify, text rejection, rebase, rename and mutable index');
})().catch(error => { console.error(error); process.exitCode = 1; });
