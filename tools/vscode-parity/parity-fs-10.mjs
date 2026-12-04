import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { runInNewContext } from 'node:vm';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Pass the checkout root of the compiled Code-OSS reference');
const checkout = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);

const compiled = path => join(checkout, 'out/vs', path);
const load = path => import(pathToFileURL(compiled(path)).href);
const { URI } = await load('base/common/uri.js');
const resources = await load('base/common/resources.js');
const { distinct } = await load('base/common/arrays.js');
const { WorkbenchState } = await load('platform/workspace/common/workspace.js');
const { getStoredWorkspaceFolder, isStoredWorkspaceFolder, toWorkspaceFolders } =
  await load('platform/workspaces/common/workspaces.js');
const { UriIdentityService } =
  await load('platform/uriIdentity/common/uriIdentityService.js');
const { FileKind, FileSystemProviderCapabilities } = await load('platform/files/common/files.js');
const { Event } = await load('base/common/event.js');
const { ExplorerItem, ExplorerModel } = await load('workbench/contrib/files/common/explorerModel.js');

function extract(file, names, globals) {
  const body = readFileSync(compiled(file), 'utf8');
  return runInNewContext('({' + names.map(name => {
    const start = body.search(new RegExp('\n  (?:async )?' + name + '\\('));
    const end = body.indexOf('\n  }', start);
    assert(start >= 0 && end > start, 'Missing compiled ' + name);
    return body.slice(start, end + 4);
  }).join(',') + '})', globals);
}

const services = {
  ...resources, WorkbenchState, distinct, getStoredWorkspaceFolder,
  isStoredWorkspaceFolder, toWorkspaceFolders, Schemas: { file: 'file' },
};
const editing = extract(
  'workbench/services/workspaces/browser/abstractWorkspaceEditingService.js',
  ['addFolders', 'doAddFolders', 'removeFolders', 'includesSingleFolderWorkspace', 'updateFolders', 'doUpdateFolders'],
  services,
);
const configuration = extract(
  'workbench/services/configuration/browser/configurationService.js',
  ['doUpdateFolders', 'contains'],
  services,
);
const { doHandleRootDrop } = extract(
  'workbench/contrib/files/browser/views/explorerViewer.js',
  ['doHandleRootDrop'],
  { ExplorerItem, ListViewTargetSector: { TOP: 0, BOTTOM: 1, CENTER_BOTTOM: 2 } },
);

// Load the compiled workspace picker registration with only its UI services stubbed.
const pickerModule = readFileSync(compiled('workbench/browser/actions/workspaceCommands.js'), 'utf8');
const pickerStart = pickerModule.indexOf('CommandsRegistry.registerCommand(PICK_WORKSPACE_FOLDER_COMMAND_ID,');
assert(pickerStart >= 0);
const pickerEnd = pickerModule.indexOf('\n});', pickerStart);
assert(pickerEnd > pickerStart);
const pickWorkspaceFolder = runInNewContext(pickerModule.slice(pickerStart, pickerEnd + 4), {
  CommandsRegistry: { registerCommand: (_, handler) => handler },
  PICK_WORKSPACE_FOLDER_COMMAND_ID: '_workbench.pickWorkspaceFolder',
  IQuickInputService: 'quickInput',
  ILabelService: 'label',
  IWorkspaceContextService: 'context',
  IModelService: 'model',
  ILanguageService: 'language',
  dirname: resources.dirname,
  getIconClasses: () => [],
  FileKind,
  localize: (_, message) => message,
  CancellationToken: { None: {} },
});

const directory = join(tmpdir(), 'alula-fs-10');
const first = URI.file(join(directory, 'left', 'same'));
const second = URI.file(join(directory, 'right', 'same'));
const nested = URI.file(join(first.fsPath, 'nested'));
const workspaceFile = URI.file(join(directory, 'test.code-workspace'));
let checked = 0;

for (const caseSensitive of [false, true]) {
  const fileService = {
    hasProvider: () => true,
    hasCapability: (_, capability) =>
      capability === FileSystemProviderCapabilities.PathCaseSensitive && caseSensitive,
    onDidChangeFileSystemProviderRegistrations: Event.None,
    onDidChangeFileSystemProviderCapabilities: Event.None,
    stat: async () => ({ isDirectory: true }),
  };
  const uriIdentityService = new UriIdentityService(fileService);
  const { extUri } = uriIdentityService;
  let state = WorkbenchState.FOLDER;
  let folders = [{ uri: first }];
  const contextService = {
    ...configuration, fileService, uriIdentityService,
    getWorkbenchState: () => state,
    getWorkspace: () => ({ folders, configuration: workspaceFile }),
    onDidChangeWorkspaceFolders: Event.None,
    addFolders: (...args) => configuration.doUpdateFolders.call(contextService, args[0], [], args[1]),
    removeFolders: removals => configuration.doUpdateFolders.call(contextService, [], removals),
    updateFolders: (...args) => configuration.doUpdateFolders.call(contextService, ...args),
    setFolders: async entries => { folders = toWorkspaceFolders(entries, workspaceFile, extUri); },
  };
  const workspace = {
    ...editing, contextService, uriIdentityService,
    environmentService: {},
    createAndEnterWorkspace: async entries => {
      state = WorkbenchState.WORKSPACE;
      await contextService.setFolders(entries.map(({ uri }) => ({ uri: uri.toString() })));
    },
  };
  const add = uri => workspace.addFolders([{ uri }], true);
  const remove = uri => workspace.removeFolders([uri], true);
  function expect(expectedState, ...paths) {
    assert.equal(state, expectedState);
    assert.deepEqual(folders.map(folder => extUri.getComparisonKey(folder.uri)),
      paths.map(uri => extUri.getComparisonKey(uri)));
    checked++;
  }

  await add(first.with({ path: first.path + '/' }));
  expect(WorkbenchState.FOLDER, first);
  await add(second);
  expect(WorkbenchState.WORKSPACE, first, second);
  await add(nested);
  await add(second);
  expect(WorkbenchState.WORKSPACE, first, second, nested);
  const caseVariant = first.with({ path: first.path.replace(/same$/, 'SAME') });
  await add(caseVariant);
  expect(WorkbenchState.WORKSPACE, first, second, nested, ...(caseSensitive ? [caseVariant] : []));
  if (caseSensitive) await remove(caseVariant);

  // Editing a workspace folder name changes the model label, even when the
  // display name collides. Explorer and the picker still carry each URI.
  await workspace.updateFolders(0, 3, [
    { uri: first, name: 'Shared 🐙' },
    { uri: second, name: 'Shared 🐙' },
    { uri: nested, name: 'Nested' },
  ], true);
  expect(WorkbenchState.WORKSPACE, first, second, nested);
  const explorer = new ExplorerModel(contextService, uriIdentityService, fileService, {}, {});
  assert.deepEqual(explorer.roots.map(root => root.name), ['Shared 🐙', 'Shared 🐙', 'Nested']);
  assert.deepEqual(explorer.roots.map(root => extUri.getComparisonKey(root.resource)),
    [first, second, nested].map(uri => extUri.getComparisonKey(uri)));
  const pickerServices = {
    context: contextService,
    label: { getUriLabel: uri => uri.fsPath },
    quickInput: {
      pick: (items, options) => {
        assert.equal(items[0].label, items[1].label);
        assert.notEqual(items[0].description, items[1].description);
        assert.equal(options.activeItem, items[0]);
        assert.equal(options.matchOnDescription, true);
        return items[1];
      },
    },
  };
  const picked = await pickWorkspaceFolder({ get: key => pickerServices[key] });
  assert(extUri.isEqual(picked.uri, second));
  await doHandleRootDrop.call({
    contextService, uriIdentityService, workspaceEditingService: workspace,
  }, [explorer.roots[1]], explorer.roots[0], 0);
  expect(WorkbenchState.WORKSPACE, second, first, nested);
  assert.deepEqual(folders.map(folder => folder.name), ['Shared 🐙', 'Shared 🐙', 'Nested']);
  await doHandleRootDrop.call({
    contextService, uriIdentityService, workspaceEditingService: workspace,
  }, [explorer.roots[2]], explorer.roots[1], 1);
  expect(WorkbenchState.WORKSPACE, second, nested, first);
  explorer.dispose();
  await remove(first);
  expect(WorkbenchState.WORKSPACE, second, nested);
  await remove(second);
  expect(WorkbenchState.WORKSPACE, nested);
  await remove(nested);
  expect(WorkbenchState.WORKSPACE);
  await add(second);
  expect(WorkbenchState.WORKSPACE, second);
  state = WorkbenchState.FOLDER;
  await remove(second);
  expect(WorkbenchState.WORKSPACE);
  uriIdentityService.dispose();
}

console.log('PASS parity-fs-10', pinned, process.platform, checked, 'root transitions');
