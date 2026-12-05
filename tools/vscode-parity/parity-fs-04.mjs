import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { existsSync, statSync } from 'node:fs';
import { mkdir, mkdtemp, readdir, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, dirname, extname, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const reference = resolve(process.argv[2] ?? '.');
const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);
const out = join(reference, 'out/vs');
const load = path => import(pathToFileURL(join(out, path)).href);
const { URI } = await load('base/common/uri.js');
const resources = await load('base/common/resources.js');
const { localize } = await load('nls.js');
const { ResourceFileEdit } = await load('editor/browser/services/bulkEditService.js');
const { FileService } = await load('platform/files/common/fileService.js');
const { DiskFileSystemProvider } = await load('platform/files/node/diskFileSystemProvider.js');
const { FileOperationResult } = await load('platform/files/common/files.js');
const { NullLogService } = await load('platform/log/common/log.js');
const browser = 'workbench/contrib/files/browser';
const compiled = path => readFile(join(out, browser, path), 'utf8');

function section(source, start, end) {
  const from = source.indexOf(start);
  const to = source.indexOf(end, from + start.length);
  assert(from >= 0 && to > from, start);
  return source.slice(from, to);
}

const actions = await compiled('fileActions.js');
const findValidPasteFileTarget = Function(
  'resources', 'basename', 'extname', 'Constants',
  section(actions, 'async function findValidPasteFileTarget(', 'async function askForOverwrite(')
    + '\nreturn findValidPasteFileTarget;',
)(resources, basename, extname, { MAX_SAFE_SMALL_INTEGER: (1 << 30) - 1 });
const explorer = await compiled('views/explorerViewer.js');
const noop = { dispose() {} };
const FileDragAndDrop = Function(
  'isMacintosh', 'NativeDragAndDropData', 'ExternalElementsDragAndDropData',
  'ListDragOverEffectType', 'ListDragOverEffectPosition', 'ListViewTargetSector',
  'TreeDragOverBubble', 'dirname', 'distinctParents', 'joinPath', 'localize',
  'getFileNamesMessage', 'findValidPasteFileTarget', 'ResourceFileEdit',
  'UndoConfirmLevel', 'getFileOrFolderLabelSuffix', 'FileOperationResult',
  'getMultipleFilesOverwriteConfirm', 'toErrorMessage',
  section(explorer, 'let FileDragAndDrop = class', 'FileDragAndDrop = __decorateClass(')
    + '\nreturn FileDragAndDrop;',
)(
  process.platform === 'darwin', class {}, class {},
  { Copy: 'copy', Move: 'move' }, { Over: 'over' }, { BOTTOM: 'bottom' },
  { Up: 'up', Down: 'down' }, resources.dirname, resources.distinctParents,
  resources.joinPath, localize, items => items.map(item => item.name).join(', '),
  findValidPasteFileTarget, ResourceFileEdit, { Default: 'default', Verbose: 'verbose' },
  items => String(items.length), FileOperationResult, overwrites => ({ overwrites }),
  String,
);
// Browser hit testing supplies the already resolved row in this fixture.
FileDragAndDrop.getCompressedStatFromDragEvent = target => target;

const fixture = JSON.parse(await readFile(new URL('./fixtures/fs-04/drag-drop.json', import.meta.url)));
const log = new NullLogService();
const fileService = new FileService(log);
const provider = new DiskFileSystemProvider(log);
const registration = fileService.registerProvider('file', provider);
const scratch = await mkdtemp(join(tmpdir(), 'alula-fs04-reference-'));

async function snapshot(path) {
  const result = {};
  for (const entry of await readdir(path, { withFileTypes: true })) {
    const child = join(path, entry.name);
    result[entry.name] = entry.isDirectory() ? await snapshot(child) : [...await readFile(child)];
  }
  return result;
}

try {
  for (const [index, scenario] of fixture.cases.entries()) {
    const path = join(scratch, String(index));
    const left = join(path, 'left');
    const right = join(path, 'right');
    const source = join(left, 'source');
    const folder = join(source, fixture.folder);
    const child = join(folder, fixture.child);
    const landing = join(left, 'dest', fixture.landing);
    await mkdir(dirname(child), { recursive: true });
    await mkdir(join(folder, fixture.empty));
    await mkdir(dirname(landing), { recursive: true });
    await mkdir(right);
    await writeFile(join(source, fixture.file), Uint8Array.from(fixture.bytes));
    await writeFile(child, Uint8Array.from(fixture.binary));
    await writeFile(join(source, fixture.other), Uint8Array.from(fixture.old));
    await writeFile(landing, Uint8Array.from(fixture.old));
    if (scenario.collision === fixture.folder) {
      await mkdir(join(right, fixture.folder));
      await writeFile(join(right, fixture.folder, 'old'), Uint8Array.from(fixture.old));
    } else if (scenario.collision) {
      await writeFile(join(right, scenario.collision), Uint8Array.from(fixture.old));
    }
    const before = await snapshot(path);
    const items = new Map();
    const key = file => process.platform === 'win32' ? file.toLowerCase() : file;
    function item(file) {
      const identity = key(file);
      if (items.has(identity)) return items.get(identity);
      const isRoot = identity === key(left) || identity === key(right);
      const result = {
        resource: URI.file(file), name: basename(file), isRoot,
        isDirectory: statSync(file).isDirectory(),
        parent: isRoot ? undefined : item(dirname(file)),
      };
      items.set(identity, result);
      return result;
    }
    const confirms = [...scenario.confirm];
    const target = scenario.target ? item(join(path, scenario.target)) : undefined;
    const data = { elements: scenario.sources.map(name => item(join(source, name))) };
    const handler = Object.assign(Object.create(FileDragAndDrop.prototype), {
      isCollapsed: () => false,
      uriIdentityService: { extUri: resources.extUriBiasedIgnorePathCase },
      contextService: { getWorkspace: () => ({ folders: [item(left), item(right)].map(i => ({ uri: i.resource })) }) },
      compressedDropTargetDisposable: noop,
      configurationService: { getValue: key => key === 'explorer.confirmDragAndDrop'
        ? true : { explorer: { incrementalNaming: 'simple', confirmUndo: 'default' } } },
      fileService,
      explorerService: {
        roots: [item(left), item(right)],
        findClosest: uri => existsSync(uri.fsPath) ? item(uri.fsPath) : undefined,
        async applyBulkEdit(edits) {
          for (const edit of edits) {
            if (edit.options.copy) continue;
            const allowed = await fileService.canMove(edit.oldResource, edit.newResource, edit.options.overwrite);
            if (allowed !== true) throw allowed;
          }
          for (const edit of edits) {
            await fileService[edit.options.copy ? 'copy' : 'move'](
              edit.oldResource, edit.newResource, edit.options.overwrite,
            );
          }
        },
      },
      editorService: { openEditors: async () => {} },
      dialogService: {
        async confirm(options) {
          assert(confirms.length > 0, `${scenario.name}: unexpected confirmation`);
          if (options.overwrites) assert.equal(key(options.overwrites[0].fsPath), key(join(right, scenario.collision)));
          return { confirmed: confirms.shift() };
        },
        error: error => assert.fail(`${scenario.name}: ${error}`),
      },
    });
    const event = { ctrlKey: !!scenario.copy && process.platform !== 'darwin', altKey: !!scenario.copy && process.platform === 'darwin' };
    const hover = handler.handleDragOver(data, target, undefined, undefined, event);
    if (hover !== false) await handler.drop(data, target, undefined, undefined, event);
    assert.deepEqual(confirms, [], scenario.name);

    const expected = structuredClone(before);
    if (scenario.result !== 'unchanged') {
      const destination = !target || target === item(right)
        ? expected.right
        : target === item(source) ? expected.left.source : expected.left.dest;
      for (const name of scenario.sources.filter(name => !name.includes('/'))) {
        const resultName = scenario.result === 'copy' && name in destination ? fixture.copy : name;
        destination[resultName] = before.left.source[name];
        if (scenario.result === 'move') delete expected.left.source[name];
      }
    }
    assert.deepEqual(await snapshot(path), expected, scenario.name);
    console.log(`PASS ${scenario.name}`);
  }
  console.log(`${fixture.cases.length} FS-04 scenarios on ${process.platform} / ${pinned}`);
} finally {
  registration.dispose();
  provider.dispose();
  fileService.dispose();
  await rm(scratch, { recursive: true, force: true });
}
