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
const { FileSystemProviderCapabilities } = await load('platform/files/common/files.js');
const { Event } = await load('base/common/event.js');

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
  ['addFolders', 'doAddFolders', 'removeFolders', 'includesSingleFolderWorkspace'],
  services,
);
const configuration = extract(
  'workbench/services/configuration/browser/configurationService.js',
  ['doUpdateFolders', 'contains'],
  services,
);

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
    addFolders: (...args) => configuration.doUpdateFolders.call(contextService, args[0], [], args[1]),
    removeFolders: removals => configuration.doUpdateFolders.call(contextService, [], removals),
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
