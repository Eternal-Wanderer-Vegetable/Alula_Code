import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { chmod, mkdir, mkdtemp, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, dirname, extname, isAbsolute, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const reference = resolve(process.argv[2] ?? '.');
const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);
const load = path => import(pathToFileURL(join(reference, 'out/vs', path)).href);
const { URI } = await load('base/common/uri.js');
const resources = await load('base/common/resources.js');
const { coalesce } = await load('base/common/arrays.js');
const { localize } = await load('nls.js');
const { extUriBiasedIgnorePathCase } = resources;
const { ResourceFileEdit } = await load('editor/browser/services/bulkEditService.js');
const { FileService } = await load('platform/files/common/fileService.js');
const { DiskFileSystemProvider } = await load('platform/files/node/diskFileSystemProvider.js');
const { NullLogService } = await load('platform/log/common/log.js');
const compiled = await readFile(
  join(reference, 'out/vs/workbench/contrib/files/browser/fileActions.js'),
  'utf8',
);
function section(start, end) {
  const from = compiled.indexOf(start);
  const to = compiled.indexOf(end, from + start.length);
  assert(from >= 0 && to > from, start);
  return compiled.slice(from, to);
}
const services = Object.fromEntries([
  'IClipboardService', 'IExplorerService', 'IFileService', 'INotificationService',
  'IEditorService', 'IConfigurationService', 'IUriIdentityService', 'IDialogService',
  'IHostService',
].map(name => [name, name]));
const { copyFileHandler, cutFileHandler, pasteFileHandler } = Function(
  ...Object.keys(services), 'nls', 'URI', 'resources', 'coalesce', 'ResourceFileEdit',
  'basename', 'extname', 'Constants', 'UndoConfirmLevel', 'toErrorMessage',
  'getPathForFile', 'isAbsolute',
  section('async function findValidPasteFileTarget(', 'async function askForOverwrite(')
    + section('let pasteShouldMove', 'const downloadFileHandler')
    + section('const pasteFileHandler =', 'const openFilePreserveFocusHandler')
    + '\nreturn { copyFileHandler, cutFileHandler, pasteFileHandler };',
)(
  ...Object.values(services), { localize }, URI, resources, coalesce, ResourceFileEdit,
  basename, extname, { MAX_SAFE_SMALL_INTEGER: (1 << 30) - 1 },
  { Default: 'default', Verbose: 'verbose' }, String, file => file.path, isAbsolute,
);

const fixture = JSON.parse(await readFile(new URL('./fixtures/fs-03/copy.json', import.meta.url)));
const bulkEdits = await readFile(join(reference,
  'out/vs/workbench/contrib/bulkEdit/browser/bulkFileEdits.js'), 'utf8');
const { RenameEdit, RenameOperation } = Function(bulkEdits.slice(
  bulkEdits.indexOf('class Noop {'), bulkEdits.indexOf('RenameOperation = __decorateClass('),
) + '\nreturn { RenameEdit, RenameOperation };')();
const compiledModels = await readFile(join(reference,
  'out/vs/workbench/services/textfile/common/textFileEditorModelManager.js'), 'utf8');
const modelHooks = compiledModels.slice(
  compiledModels.indexOf('  onWillRunWorkingCopyFileOperation(e) {'),
  compiledModels.indexOf('  get(resource) {'),
);
assert(modelHooks.includes('onDidRunWorkingCopyFileOperation(e) {'));
const FileOperation = { CREATE: 0, MOVE: 2, COPY: 3 };
const modelCallbacks = Function('FileOperation', 'joinPath', 'Promises',
  'createTextBufferFactoryFromSnapshot', 'PLAINTEXT_LANGUAGE_ID',
  `return { ${modelHooks.replaceAll('\n  }\n', '\n  },\n')} };`,
)(
  FileOperation, resources.joinPath, { settled: Promise.all.bind(Promise) },
  snapshot => snapshot, 'plaintext',
);
const scratch = await mkdtemp(join(tmpdir(), 'alula-fs03-reference-'));
const log = new NullLogService();
const fileService = new FileService(log);
const provider = new DiskFileSystemProvider(log);
const registration = fileService.registerProvider('file', provider);
const item = (path, isDirectory = false, parent) =>
  ({ resource: URI.file(path), isDirectory, parent });
const root = item(scratch, true);
const file = item(join(scratch, fixture.file), false, root);
const folder = item(join(scratch, fixture.folder), true, root);
const child = item(join(scratch, fixture.folder, fixture.child), false, folder);
const destination = item(join(scratch, fixture.destination), true, root);
const existing = new Map();
let selection = [];
let clipboard = [];
let cut = false;
let undoMove;
let confirmationCount = 0;
const errors = [];
const selected = [];
const opened = [];
const restored = new Map();
const sourceModel = {
  resource: file.resource,
  contents: fixture.dirty,
  dirty: true,
  isDirty() { return this.dirty; },
  setDirty(dirty) { this.dirty = dirty; },
  getLanguageId: () => 'plaintext',
  getEncoding: () => 'utf8bom',
  createSnapshot() { return this.contents; },
};
const models = {
  ...modelCallbacks,
  models: [sourceModel],
  mapCorrelationIdToModelsToRestore: new Map(),
  uriIdentityService: { extUri: extUriBiasedIgnorePathCase, asCanonicalUri: uri => uri },
  get(uri) {
    return this.models.find(model => extUriBiasedIgnorePathCase.isEqual(uri, model.resource));
  },
  async resolve(uri, options) {
    const model = {
      ...sourceModel, resource: uri, contents: options.contents, encoding: options.encoding,
      dirty: options.contents !== undefined,
    };
    restored.set(uri.fsPath, model);
    return model;
  },
};
const workingCopyMoves = {
  async move(moves) {
    for (const { file: { source, target }, overwrite } of moves) {
      const allowed = await fileService.canMove(source, target, overwrite);
      if (allowed !== true) throw allowed;
    }
    const operation = { operation: FileOperation.MOVE, correlationId: 2,
      files: moves.map(move => move.file) };
    models.onWillRunWorkingCopyFileOperation(operation);
    try {
      for (const { file: { source, target }, overwrite } of moves) {
        const result = await fileService.move(source, target, overwrite);
        existing.delete(extUriBiasedIgnorePathCase.getComparisonKey(source));
        remember(item(target.fsPath, result.isDirectory));
      }
    } catch (error) {
      models.onDidFailWorkingCopyFileOperation(operation);
      throw error;
    }
    const work = [];
    models.onDidRunWorkingCopyFileOperation({ ...operation, waitUntil: task => work.push(task) });
    await Promise.all(work);
    const movedModel = restored.get(moves[0]?.file.target.fsPath);
    if (movedModel) models.models = [movedModel];
  },
};
const explorer = {
  roots: [root],
  getContext: multi => multi ? selection : selection.slice(0, 1),
  getEditable: () => undefined,
  async setToCopy(items, cutMode) {
    clipboard = items.map(item => item.resource);
    cut = cutMode && items.length > 0;
  },
  findClosest: uri => existing.get(extUriBiasedIgnorePathCase.getComparisonKey(uri)),
  async select(uri) { selected.push(uri.fsPath); },
  async applyBulkEdit(edits, options) {
    if (!edits[0].options.copy) {
      assert.equal(options.confirmBeforeUndo, false);
      assert.match(options.undoLabel, /^Move /);
      undoMove = await new RenameOperation(edits.map(edit =>
        new RenameEdit(edit.newResource, edit.oldResource, edit.options)),
      {}, workingCopyMoves, fileService).perform();
      return;
    }
    const operation = {
      operation: FileOperation.COPY,
      correlationId: 1,
      files: edits.map(edit => ({ source: edit.oldResource, target: edit.newResource })),
    };
    models.onWillRunWorkingCopyFileOperation(operation);
    try {
      for (const edit of edits) {
        assert.equal(edit.options.copy, true);
        assert.equal(edit.options.overwrite, false);
        const result = await fileService.copy(edit.oldResource, edit.newResource, false);
        remember(item(edit.newResource.fsPath, result.isDirectory));
      }
    } catch (error) {
      models.onDidFailWorkingCopyFileOperation(operation);
      throw error;
    }
    const work = [];
    models.onDidRunWorkingCopyFileOperation({ ...operation, waitUntil: task => work.push(task) });
    await Promise.all(work);
  },
};
function remember(entry) {
  existing.set(extUriBiasedIgnorePathCase.getComparisonKey(entry.resource), entry);
}
const values = {
  IExplorerService: explorer,
  IClipboardService: { async readResources() { return clipboard; } },
  IFileService: fileService,
  INotificationService: { error(error) { errors.push(error); } },
  IEditorService: { async openEditor(editor) { opened.push(editor); } },
  IConfigurationService: { getValue(key) {
    return key === 'explorer.confirmPasteNative' ? true
      : { explorer: { incrementalNaming: 'simple', confirmUndo: 'default' } };
  } },
  IUriIdentityService: { extUri: extUriBiasedIgnorePathCase },
  IDialogService: { async confirm() {
    confirmationCount++;
    return { confirmed: false };
  } },
  IHostService: {},
};
const accessor = { get: key => values[key] };
const disk = async path => (await fileService.readFile(URI.file(path))).value.buffer;

try {
  await mkdir(dirname(child.resource.fsPath), { recursive: true });
  await mkdir(join(folder.resource.fsPath, fixture.empty));
  await mkdir(destination.resource.fsPath);
  await writeFile(file.resource.fsPath, Buffer.from(fixture.bytes));
  await writeFile(child.resource.fsPath, Buffer.from(fixture.binary));
  for (const entry of [root, file, folder, child, destination]) remember(entry);

  selection = [file];
  await copyFileHandler(accessor);
  for (const name of [fixture.firstCopy, fixture.secondCopy]) {
    await pasteFileHandler(accessor);
    const copied = join(scratch, name);
    assert.deepEqual(Array.from(await disk(copied)), fixture.bytes);
    assert(extUriBiasedIgnorePathCase.isEqual(URI.file(selected.at(-1)), URI.file(copied)));
    assert(extUriBiasedIgnorePathCase.isEqual(opened.at(-1).resource, URI.file(copied)));
    assert.deepEqual(opened.at(-1).options, { pinned: true, preserveFocus: true });
    const targetModel = restored.get(opened.at(-1).resource.fsPath);
    assert.notEqual(targetModel, sourceModel);
    assert.equal(targetModel.contents, fixture.dirty);
    assert.equal(targetModel.encoding, 'utf8bom');
  }
  assert.deepEqual(Array.from(await disk(file.resource.fsPath)), fixture.bytes);
  assert.equal(sourceModel.contents, fixture.dirty);
  assert.equal(sourceModel.isDirty(), true);

  selection = [folder, child, file];
  await copyFileHandler(accessor);
  selection = [destination];
  await pasteFileHandler(accessor);
  const copiedFolder = join(destination.resource.fsPath, fixture.folder);
  assert.deepEqual(await readdir(copiedFolder), [fixture.empty, 'nested']);
  assert.deepEqual(Array.from(await disk(join(copiedFolder, fixture.child))), fixture.binary);
  assert.deepEqual(Array.from(await disk(join(destination.resource.fsPath, fixture.file))), fixture.bytes);
  assert(!(await readdir(destination.resource.fsPath)).includes(basename(fixture.child)));
  assert.equal(opened.length, 2);
  assert.deepEqual(errors, []);

  selection = [item(join(scratch, fixture.folder, dirname(fixture.child)), true, folder)];
  await pasteFileHandler(accessor);
  assert.match(errors.pop(), /ancestor/i);
  selection = [destination];
  const before = await readdir(destination.resource.fsPath);
  await pasteFileHandler(accessor, [{ path: file.resource.fsPath }]);
  assert.equal(confirmationCount, 1);
  assert.deepEqual(await readdir(destination.resource.fsPath), before);
  clipboard = [URI.file(join(scratch, 'missing.txt'))];
  await pasteFileHandler(accessor);
  assert.match(errors.pop(), /missing/i);

  if (process.platform === 'linux' && process.getuid() !== 0) {
    await chmod(destination.resource.fsPath, 0o555);
    try {
      clipboard = [file.resource];
      await pasteFileHandler(accessor);
      assert.match(errors.pop(), /EACCES|permission|denied/i);
      assert.deepEqual(await readdir(destination.resource.fsPath), before);
    } finally {
      await chmod(destination.resource.fsPath, 0o755);
    }
  }
  assert.deepEqual(errors, []);
  const movedFile = join(destination.resource.fsPath, fixture.file);
  selection = [file];
  await cutFileHandler(accessor);
  assert(cut);
  assert.deepEqual(Array.from(await disk(file.resource.fsPath)), fixture.bytes);
  selection = [destination];
  await pasteFileHandler(accessor);
  assert.match(errors.pop(), /already exists/i);
  assert(!cut);
  assert.deepEqual(clipboard, []);
  assert.deepEqual(Array.from(await disk(file.resource.fsPath)), fixture.bytes);
  assert.equal(sourceModel.contents, fixture.dirty);
  assert.equal(sourceModel.isDirty(), true);

  await fileService.del(URI.file(movedFile));
  if (process.platform === 'linux' && process.getuid() !== 0) {
    await chmod(destination.resource.fsPath, 0o555);
    try {
      selection = [file];
      await cutFileHandler(accessor);
      selection = [destination];
      await pasteFileHandler(accessor);
      assert.match(errors.pop(), /EACCES|permission|denied/i);
      assert(!cut);
      assert.equal(await fileService.exists(URI.file(movedFile)), false);
      assert.deepEqual(Array.from(await disk(file.resource.fsPath)), fixture.bytes);
      assert.equal(sourceModel.isDirty(), true);
    } finally {
      await chmod(destination.resource.fsPath, 0o755);
    }
  }

  selection = [file];
  await cutFileHandler(accessor);
  selection = [destination];
  await pasteFileHandler(accessor);
  assert.deepEqual(errors, []);
  assert(!cut);
  assert.equal(await fileService.exists(file.resource), false);
  assert.deepEqual(Array.from(await disk(movedFile)), fixture.bytes);
  assert.equal(restored.get(URI.file(movedFile).fsPath).contents, fixture.dirty);
  await undoMove.perform();
  assert.equal(await fileService.exists(URI.file(movedFile)), false);
  assert.deepEqual(Array.from(await disk(file.resource.fsPath)), fixture.bytes);
  assert.equal(restored.get(file.resource.fsPath).contents, fixture.dirty);
  console.log(`FS-03 pinned Code-OSS ${pinned} passed on ${process.platform}`);
} finally {
  registration.dispose();
  fileService.dispose();
  provider.dispose();
  await rm(scratch, { recursive: true, force: true });
}
