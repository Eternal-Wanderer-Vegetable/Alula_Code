import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, readdir, rename, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, dirname, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Pass the checkout root of compiled Code-OSS');
const checkout = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

const load = path => import(pathToFileURL(join(checkout, 'out/vs', path)).href);
const { URI } = await load('base/common/uri.js');
const resources = await load('base/common/resources.js');
const { trim, rtrim } = await load('base/common/strings.js');
const { coalesce } = await load('base/common/arrays.js');
const { indexOfPath, isValidBasename } = await load('base/common/extpath.js');
const { OS, isWindows, isMacintosh } = await load('base/common/platform.js');
const nls = await load('nls.js');
const { FileService } = await load('platform/files/common/fileService.js');
const { DiskFileSystemProvider } = await load('platform/files/node/diskFileSystemProvider.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { ResourceFileEdit } = await load('editor/browser/services/bulkEditService.js');

async function compiledSections(module, sections) {
  const source = await readFile(join(checkout, 'out/vs', module), 'utf8');
  return sections.map(([start, end]) => {
    const from = source.indexOf(start);
    const to = source.indexOf(end, from + start.length);
    assert(from >= 0 && to > from, start);
    return source.slice(from, to);
  }).join('\n');
}

// Execute the pinned compiled handlers with adapters for view-only services.
const actions = await compiledSections('workbench/contrib/files/browser/fileActions.js', [
  ['async function refreshIfSeparator(', 'async function deleteFiles('],
  ['function validateFileName(', 'class CompareNewUntitledTextFilesAction'],
  ['const renameHandler =', 'const moveFileToTrashHandler ='],
]);
const services = [
  'IExplorerService', 'INotificationService', 'IRemoteAgentService',
  'IPathService', 'IConfigurationService',
];
const loadRename = Function(...services, 'resources', 'trim', 'rtrim', 'coalesce',
  'nls', 'Severity', 'OS', 'ResourceFileEdit', 'UndoConfirmLevel',
  actions + '\nreturn renameHandler;');
const editorMove = await compiledSections('workbench/services/editor/browser/editorService.js', [
  ['async handleMovedFile(', 'onConfigurationUpdated(e) {'],
]);
const handleMovedFile = Function('EditorResourceAccessor', 'indexOfPath', 'joinPath',
  'isEditorInput', 'return ({' + editorMove + '}).handleMovedFile;')(
  { getOriginalUri: editor => editor.resource }, indexOfPath, resources.joinPath, () => false,
);

const cases = JSON.parse(await readFile(new URL('./fixtures/fs-01/rename.json', import.meta.url)));
const sandbox = await mkdtemp(join(tmpdir(), 'alula-fs01-rename-'));
const log = new NullLogService();
const fileService = new FileService(log);
const provider = new DiskFileSystemProvider(log);
const registration = fileService.registerProvider('file', provider);

try {
  const originalBytes = Buffer.from('\ufeffsaved 🐙\r\nline\r\n');
  const initialPaths = ['folder/nested/keep.txt', 'folder/nested/second.txt',
    'folder-other/unrelated.txt'];
  for (const file of [...initialPaths, 'folder/nested/existing.txt']) {
    await mkdir(dirname(join(sandbox, file)), { recursive: true });
    await writeFile(join(sandbox, file), originalBytes);
  }
  const editors = initialPaths.map(file => ({
    resource: URI.file(join(sandbox, file)),
    async rename(_group, resource) { return { editor: { resource } }; },
  }));
  const group = {
    editors, id: 1, isPinned: () => true, isSticky: () => false,
    getIndexOfEditor: editor => editors.indexOf(editor),
    isActive: editor => editor === editors[0],
  };
  const editorService = {
    editorGroupsContainer: { groups: [group] },
    uriIdentityService: { extUri: new resources.ExtUri(() => isWindows || isMacintosh) },
    replaceEditors(replacements) {
      for (const { editor, replacement } of replacements) {
        assert.equal(replacement.options.preserveFocus, true);
        assert.equal(replacement.options.pinned, true);
        editor.resource = replacement.resource;
      }
    },
  };
  let item;
  let editable;
  let failure;
  const explorer = {
    getContext: () => [item],
    async setEditable(_, next) { editable = next; },
    async applyBulkEdit([{ oldResource, newResource }]) {
      await fileService.move(oldResource, newResource, false);
      await handleMovedFile.call(editorService, oldResource, newResource);
    },
  };
  const renameEntry = loadRename(...services, resources, trim, rtrim, coalesce,
    nls, { Error: 'error', Warning: 'warning' }, OS, ResourceFileEdit, { Verbose: 2 });
  const serviceMap = new Map([
    [services[0], explorer],
    [services[1], { error: error => { failure = error; } }],
    [services[2], { getEnvironment: async () => undefined }],
    [services[3], { hasValidBasename: (_, __, name) => isValidBasename(name, isWindows) }],
    [services[4], { getValue: () => ({ explorer: {} }) }],
  ]);

  for (const { source, input, result } of cases) {
    failure = undefined;
    const fullPath = join(sandbox, source);
    const parent = dirname(fullPath);
    const names = await readdir(parent);
    item = {
      name: basename(fullPath), resource: URI.file(fullPath),
      parent: {
        resource: URI.file(parent),
        getChild(name) {
          const match = names.find(existing => isWindows || isMacintosh
            ? existing.toLowerCase() === name.toLowerCase() : existing === name);
          return match === item.name ? item : match && { name: match };
        },
      },
    };
    const originalUris = editors.map(editor => editor.resource);
    await renameEntry({ get: service => serviceMap.get(service) });
    const validation = editable.validationMessage(input);
    if (result === 'invalid' || result === 'conflict') {
      assert.equal(validation?.severity, 'error');
    } else {
      assert.notEqual(validation?.severity, 'error');
    }
    if (result === 'missing') await rename(fullPath, fullPath + '.held');
    try {
      await editable.onFinish(input, result === 'rename' || result === 'missing');
      assert.equal(editable, null);
      if (result === 'missing') assert(failure);
      else assert.equal(failure, undefined);
    } finally {
      if (result === 'missing') await rename(fullPath + '.held', fullPath);
    }

    const listing = await readdir(parent);
    if (result === 'rename') {
      assert(listing.includes(input));
      assert(!listing.includes(item.name));
    } else {
      assert(listing.includes(item.name));
      assert.deepEqual(editors.map(editor => editor.resource), originalUris);
    }
    for (const editor of editors) {
      assert.deepEqual(await readFile(editor.resource.fsPath), originalBytes);
    }
    console.log(source, '→', input, result);
  }
  assert.deepEqual(editors.map(editor => editor.resource.toString()), [
    'moved/nested/RENAMED-🐙.txt', 'moved/nested/second.txt', 'folder-other/unrelated.txt',
  ].map(path => URI.file(join(sandbox, path)).toString()));
} finally {
  registration.dispose();
  provider.dispose();
  fileService.dispose();
  await rm(sandbox, { recursive: true, force: true });
}
