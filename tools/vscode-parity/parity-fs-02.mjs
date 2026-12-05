import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, rename, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const reference = resolve(process.argv[2] ?? '.');
const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);
const load = relative => import(pathToFileURL(join(reference, 'out/vs', relative)).href);
const { URI } = await load('base/common/uri.js');
const resources = await load('base/common/resources.js');
const { isWindows } = await load('base/common/platform.js');
const { localize } = await load('nls.js');
const { ResourceFileEdit } = await load('editor/browser/services/bulkEditService.js');
const { FileService } = await load('platform/files/common/fileService.js');
const { DiskFileSystemProvider } = await load('platform/files/node/diskFileSystemProvider.js');
const { NullLogService } = await load('platform/log/common/log.js');
const compiled = await readFile(
  join(reference, 'out/vs/workbench/contrib/files/browser/fileActions.js'), 'utf8',
);
function section(source, start, end) {
  const from = source.indexOf(start);
  const to = source.indexOf(end, from + start.length);
  assert(from >= 0 && to > from, start);
  return source.slice(from, to);
}
const deleteFiles = Function('nls', 'resources', 'isWindows', 'ResourceFileEdit',
  'CONFIRM_DELETE_SETTING_KEY', 'MAX_UNDO_FILE_SIZE', 'getFileNamesMessage', 'toErrorMessage',
  section(compiled, 'async function deleteFiles(', 'async function findValidPasteFileTarget(')
  + '\nreturn deleteFiles;')(
  { localize }, resources, isWindows, ResourceFileEdit, 'explorer.confirmDelete',
  5_000_000, uris => uris.map(uri => uri.fsPath).join('\n'), String,
);
const bulk = await readFile(
  join(reference, 'out/vs/workbench/contrib/bulkEdit/browser/bulkFileEdits.js'), 'utf8',
);
const DeleteOperation = Function('FileSystemProviderCapabilities', 'Noop', 'CreateOperation',
  section(bulk, 'class CreateEdit', 'let CreateOperation =')
  + section(bulk, 'let DeleteOperation =', 'DeleteOperation = __decorateClass(')
  + '\nreturn DeleteOperation;')({ Trash: 1 }, class {}, class {});
const fixture = JSON.parse(
  await readFile(new URL('./fixtures/fs-02/delete.json', import.meta.url), 'utf8'),
);
const scratch = await mkdtemp(join(tmpdir(), 'alula-fs02-reference-'));
const trash = join(scratch, 'trash-adapter');
const root = join(scratch, 'workspace');
const log = new NullLogService();
const fileService = new FileService(log);
const provider = new DiskFileSystemProvider(log);
const registration = fileService.registerProvider('file', provider);
const item = (name, isDirectory = false) => ({
  name, isDirectory, resource: URI.file(join(root, name)),
});
const file = item(fixture.file);
const folder = item(fixture.folder, true);
const child = item(join(fixture.folder, fixture.child));
const other = item(fixture.other);
const dirty = new Map();
const effects = [];
const dialogs = [];
let answers = [];
let failsTrash = false;
let undoCreates;
const explorer = {
  async applyBulkEdit(edits) {
    const mode = edits[0].options.skipTrashBin ? 'permanent' : 'trash';
    effects.push({ mode, paths: edits.map(edit => edit.oldResource.fsPath) });
    assert(edits.every(edit => edit.options.maxSize === 5_000_000));
    await new DeleteOperation(
      edits.map(edit => ({ oldUri: edit.oldResource, options: edit.options })),
      {},
      { async delete(deletes) {
        for (const deletion of deletes) {
          assert.equal(deletion.useTrash, mode === 'trash');
          if (deletion.useTrash) {
            if (failsTrash) throw new Error('trash unavailable');
            // The Electron trash host is outside this headless workbench adapter.
            await rename(deletion.resource.fsPath, join(trash, fixture.file));
          } else {
            await fileService.del(deletion.resource, { recursive: true, useTrash: false });
          }
        }
      } },
      { hasCapability: () => true, resolve: fileService.resolve.bind(fileService),
        readFile: fileService.readFile.bind(fileService) },
      { getValue: () => true },
      { createInstance(_type, creates) { undoCreates = creates; } },
      log,
    ).perform({});
  },
};
const workingCopies = { getDirty: uri => dirty.get(uri.fsPath) ?? [] };
const dialog = {
  async confirm(request) {
    dialogs.push(request);
    assert(answers.length > 0, 'unexpected extra confirmation');
    return { confirmed: answers.shift() };
  },
};
const config = { getValue: () => true };
const filesConfig = { isReadonly: () => false };
const invoke = (targets, useTrash) =>
  deleteFiles(explorer, workingCopies, dialog, config, filesConfig, targets, useTrash);

try {
  await mkdir(join(root, fixture.folder), { recursive: true });
  await mkdir(trash);
  await writeFile(file.resource.fsPath, fixture.bytes);
  await writeFile(child.resource.fsPath, fixture.bytes);
  await writeFile(other.resource.fsPath, fixture.bytes);

  dirty.set(folder.resource.fsPath, [{}]);
  answers = [false];
  await invoke([folder, child], true);
  assert.match(dialogs.at(-1).detail, /changes will be lost/i);
  assert.equal(effects.length, 0);
  assert.equal(await readFile(child.resource.fsPath, 'utf8'), fixture.bytes);
  dirty.clear();

  failsTrash = true;
  answers = [true, false];
  await invoke([file], true);
  assert.match(dialogs.at(-1).message, /failed to delete/i);
  assert.deepEqual(effects.map(effect => effect.mode), ['trash']);
  assert.equal(await readFile(file.resource.fsPath, 'utf8'), fixture.bytes);

  failsTrash = false;
  answers = [true];
  await invoke([file], true);
  assert.match(dialogs.at(-1).detail, /restore.*(?:recycle bin|trash)/i);
  assert.equal(await readFile(join(trash, fixture.file), 'utf8'), fixture.bytes);
  await rename(join(trash, fixture.file), file.resource.fsPath);

  answers = [false];
  await invoke([file], false);
  assert.match(dialogs.at(-1).detail, /using the Undo command/i);
  assert.equal(await readFile(file.resource.fsPath, 'utf8'), fixture.bytes);

  answers = [true];
  await invoke([file, folder, child], false);
  assert.match(dialogs.at(-1).detail, /irreversible/i);
  assert.deepEqual(effects.at(-1), {
    mode: 'permanent', paths: [file.resource.fsPath, folder.resource.fsPath],
  });
  await assert.rejects(readFile(file.resource.fsPath), { code: 'ENOENT' });
  await assert.rejects(readFile(child.resource.fsPath), { code: 'ENOENT' });
  const undoFile = undoCreates.find(edit => edit.newUri.fsPath === file.resource.fsPath);
  await fileService.createFile(undoFile.newUri, undoFile.contents);
  assert.equal(await readFile(file.resource.fsPath, 'utf8'), fixture.bytes);
  assert.equal(await readFile(other.resource.fsPath, 'utf8'), fixture.bytes);
  console.log('FS-02 pinned Code-OSS: dirty cancel, trash failure, trash routing, permanent cancel, multi-delete and undo bytes passed');
} finally {
  registration.dispose();
  provider.dispose();
  fileService.dispose();
  await rm(scratch, { recursive: true, force: true });
}
