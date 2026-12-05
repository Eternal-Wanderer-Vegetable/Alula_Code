import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync } from 'node:fs';
import { mkdir, mkdtemp, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const reference = resolve(process.argv[2] ?? '.');
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);
const out = join(reference, 'out/vs');
const load = path => import(pathToFileURL(join(out, path)).href);
const { URI } = await load('base/common/uri.js');
const { basename: resourceBasename, joinPath } = await load('base/common/resources.js');
const { CancellationToken } = await load('base/common/cancellation.js');
const { Promises } = await load('base/common/async.js');
const { coalesce } = await load('base/common/arrays.js');
const { localize } = await load('nls.js');
const { ResourceFileEdit } = await load('editor/browser/services/bulkEditService.js');
const { FileService } = await load('platform/files/common/fileService.js');
const { DiskFileSystemProvider } = await load('platform/files/node/diskFileSystemProvider.js');
const { NullLogService } = await load('platform/log/common/log.js');
const browser = join(out, 'workbench/contrib/files/browser');
const source = await readFile(join(browser, 'fileImportExport.js'), 'utf8');
const fixture = JSON.parse(await readFile(
  new URL('./fixtures/fs-04/native-import.json', import.meta.url),
));

function section(code, first, next) {
  const from = code.indexOf(first);
  const to = code.indexOf(next, from + first.length);
  assert(from >= 0 && to > from, first);
  return code.slice(from, to);
}

class ExplorerItem {
  constructor(path, isRoot, isDirectory, parent) {
    Object.assign(this, { resource: URI.file(path), isRoot, isDirectory, parent });
  }
}
const ExternalFileImport = Function(
  'coalesce', 'extractEditorsAndFilesDropData', 'localize', 'Severity',
  'basename', 'ExplorerItem', 'FileSystemProviderCapabilities', 'Promises',
  'getFileOverwriteConfirm', 'ResourceFileEdit', 'joinPath', 'UndoConfirmLevel',
  'ProgressLocation',
  section(source, 'let ExternalFileImport = class', 'ExternalFileImport = __decorateClass(')
    + '\nreturn ExternalFileImport;',
)(
  coalesce, (_accessor, transfer) => transfer.resources, localize, { Info: 1 },
  resourceBasename, ExplorerItem, { PathCaseSensitive: 1024 }, Promises,
  name => ({ name }), ResourceFileEdit, joinPath, { Verbose: 1, Default: 2 },
  { Window: 10 },
);

class NativeDragAndDropData {}
const explorer = await readFile(join(browser, 'views/explorerViewer.js'), 'utf8');
const FileDragAndDrop = Function(
  'NativeDragAndDropData', 'ExternalFileImport', 'mainWindow', 'isWeb', 'toErrorMessage',
  'ListViewTargetSector',
  section(explorer, 'let FileDragAndDrop = class', 'FileDragAndDrop = __decorateClass(')
    + '\nreturn FileDragAndDrop;',
)(NativeDragAndDropData, ExternalFileImport, {}, false, String, { BOTTOM: 'bottom' });
FileDragAndDrop.getCompressedStatFromDragEvent = item => item;

const log = new NullLogService();
const fileService = new FileService(log);
const provider = new DiskFileSystemProvider(log);
const registration = fileService.registerProvider('file', provider);
const scratch = await mkdtemp(join(tmpdir(), 'alula-native-import-reference-'));

try {
  for (const scenario of fixture.cases) {
    const sandbox = join(scratch, scenario.name);
    const workspace = join(sandbox, 'workspace');
    const nested = join(workspace, 'nested');
    const outside = join(sandbox, 'source');
    const marker = join(nested, 'marker.txt');
    const name = scenario.directory ? fixture.folder : fixture.file;
    const origin = join(outside, name);
    await mkdir(nested, { recursive: true });
    await mkdir(outside);
    await writeFile(marker, 'marker');
    if (scenario.directory) {
      await mkdir(join(origin, 'empty'), { recursive: true });
      await writeFile(join(origin, 'data.bin'), Uint8Array.of(0, 255));
    } else {
      await writeFile(origin, fixture.text);
    }
    const root = new ExplorerItem(workspace, true, true);
    const folder = new ExplorerItem(nested, false, true, root);
    const target = scenario.target === '' ? undefined : scenario.target === '.' ? root
      : scenario.target === 'nested' ? folder : new ExplorerItem(marker, false, false, folder);
    const parent = scenario.target.startsWith('nested') ? nested : workspace;
    const destination = join(parent, name);
    if (scenario.collision) await writeFile(destination, fixture.previous);
    const opened = [];
    const added = [];
    let focused = false;
    let confirmCount = 0;
    const importer = Object.assign(Object.create(ExternalFileImport.prototype), {
      fileService,
      hostService: { focus() { focused = true; } },
      contextService: { getWorkspace: () => ({ folders: [{ uri: root.resource }] }) },
      workspaceEditingService: { addFolders: async folders => added.push(...folders.map(folder => folder.uri.fsPath)) },
      configurationService: { getValue: () => ({ explorer: { autoOpenDroppedFile: true } }) },
      instantiationService: { invokeFunction: callback => callback({}) },
      dialogService: {
        async prompt(options) {
          assert.equal(options.buttons.length, 2);
          assert(!existsSync(destination));
          const index = { add: 0, copy: 1 }[scenario.folderChoice];
          return { result: index == null ? undefined : options.buttons[index].run() };
        },
        async confirm(options) {
          confirmCount++;
          assert.equal(options.name, name);
          assert.equal(await readFile(destination, 'utf8'), fixture.previous);
          return { confirmed: scenario.replace };
        },
      },
      explorerService: {
        async applyBulkEdit(edits) {
          for (const edit of edits) {
            assert.equal(edit.options.copy, true);
            await fileService.copy(edit.oldResource, edit.newResource, edit.options.overwrite);
          }
        },
        findClosest: resource => ({ resource, isDirectory: scenario.directory }),
      },
      editorService: { openEditor: input => opened.push(input.resource.fsPath) },
    });
    importer.import = (target, event, window) =>
      importer.doImport(target, event, window, CancellationToken.None);
    const dnd = Object.assign(Object.create(FileDragAndDrop.prototype), {
      compressedDropTargetDisposable: { dispose() {} },
      explorerService: { roots: [root] },
      instantiationService: { createInstance: () => importer },
      dialogService: { error: error => assert.fail(error) },
    });
    await dnd.drop(new NativeDragAndDropData(), target, undefined, undefined, {
      resources: [{ resource: URI.file(origin) }],
    });
    assert.equal(focused, true, scenario.name);
    assert.equal(confirmCount, scenario.collision ? 1 : 0, scenario.name);
    assert.deepEqual(opened, scenario.result === 'open' ? [URI.file(destination).fsPath] : [], scenario.name);
    assert.deepEqual(added, scenario.result === 'add' ? [URI.file(origin).fsPath] : [], scenario.name);
    if (scenario.result === 'open') {
      assert.equal(await readFile(destination, 'utf8'), fixture.text);
    } else if (scenario.result === 'copy') {
      assert.deepEqual(await readdir(join(destination, 'empty')), []);
      assert.deepEqual(await readFile(join(destination, 'data.bin')), Buffer.from([0, 255]));
    } else if (scenario.collision) {
      assert.equal(await readFile(destination, 'utf8'), fixture.previous);
    } else {
      assert(!existsSync(destination), scenario.name);
    }
    if (scenario.directory) {
      assert.deepEqual(await readdir(join(origin, 'empty')), []);
      assert.deepEqual(await readFile(join(origin, 'data.bin')), Buffer.from([0, 255]));
    } else {
      assert.equal(await readFile(origin, 'utf8'), fixture.text);
    }
    console.log(`PASS ${scenario.name}`);
  }
  console.log(`${fixture.cases.length} FS-04 native import reference scenarios on ${process.platform} / ${pinned}`);
} finally {
  registration.dispose();
  provider.dispose();
  fileService.dispose();
  await rm(scratch, { recursive: true, force: true });
}
