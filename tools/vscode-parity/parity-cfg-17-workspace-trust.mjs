import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Pass the built Code OSS reference checkout.');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(), pinned);

const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)).href);
const { Emitter } = await load('base/common/event.js');
const { extUriBiasedIgnorePathCase: extUri } = await load('base/common/resources.js');
const { URI } = await load('base/common/uri.js');
const { InMemoryStorageService, StorageScope, StorageTarget } = await load('platform/storage/common/storage.js');
const { Workspace, WorkspaceFolder, WorkbenchState } = await load('platform/workspace/common/workspace.js');
const {
  WORKSPACE_TRUST_STORAGE_KEY: storageKey,
  WorkspaceTrustManagementService,
} = await load('workbench/services/workspaces/common/workspaceTrust.js');

const fixture = join(tmpdir(), 'parity-cfg-17');
const uri = (...parts) => URI.file(join(fixture, ...parts));
const parent = uri('trusted parent');
const root = uri('trusted parent', 'project');
const nested = uri('trusted parent', 'project', 'nested');
const prefix = uri('trusted parent extra', 'project');
const peer = uri('elsewhere', 'project');
const saved = uri('trusted parent', 'session.code-workspace');
const outsideManifest = uri('elsewhere', 'session.code-workspace');
const folder = (resource, index) =>
  new WorkspaceFolder({ uri: resource, index, name: basename(resource.fsPath) }, { uri: resource.toString() });

async function open(roots, manifest, serializedTrust) {
  const storage = new InMemoryStorageService();
  if (serializedTrust) storage.store(storageKey, serializedTrust, StorageScope.APPLICATION_SHARED, StorageTarget.MACHINE);
  const foldersChanged = new Emitter();
  const workspace = new Workspace('parity-cfg-17', roots.map(folder), false, manifest, uri => extUri.ignorePathCasing(uri));
  const service = new WorkspaceTrustManagementService(
    { getValue: () => true },
    {},
    storage,
    { extUri },
    { untitledWorkspacesHome: uri('untitled'), agentSessionsWorkspace: uri('agent.code-workspace') },
    {
      getWorkspace: () => workspace,
      getWorkbenchState: () => workspace.configuration || workspace.folders.length > 1
        ? WorkbenchState.WORKSPACE
        : WorkbenchState.FOLDER,
      onDidChangeWorkspaceFolders: foldersChanged.event,
    },
    { isWorkspaceTrustEnabled: () => true },
    {},
  );
  await service.workspaceTrustInitialized;
  return {
    service,
    serialize: () => storage.get(storageKey, StorageScope.APPLICATION_SHARED),
    async changeRoots(next, expected) {
      const changed = new Promise(resolve => {
        const listener = service.onDidChangeTrust(value => {
          listener.dispose();
          resolve(value);
        });
      });
      workspace.folders = next.map(folder);
      foldersChanged.fire();
      const timeout = AbortSignal.timeout(5000);
      const observed = await Promise.race([
        changed,
        new Promise((_, reject) => timeout.addEventListener('abort', () => reject(timeout.reason))),
      ]);
      assert.equal(observed, expected);
    },
    dispose() {
      service.dispose();
      foldersChanged.dispose();
      storage.dispose();
    },
  };
}

let window;
try {
  window = await open([root, nested], saved);
  const { service } = window;
  assert.equal(service.isWorkspaceTrusted(), false);
  await service.setUrisTrust([parent, nested], true);
  assert.equal(service.isWorkspaceTrusted(), true);

  const file = URI.joinPath(nested, 'sample #.txt');
  const resources = [
    [root, parent],
    [file.with({ query: 'ignored', fragment: 'ignored' }), nested],
    [prefix, null],
    [peer, null],
    ...(process.platform === 'win32' || process.platform === 'darwin'
      ? [[URI.file(root.fsPath.toUpperCase()), parent]]
      : []),
  ];
  for (const [resource, source] of resources) {
    const result = await service.getUriTrustInfo(resource);
    assert.equal(result.trusted, source !== null, resource.toString());
    if (source) assert.equal(result.uri.toString(), source.toString());
  }

  await window.changeRoots([root, nested, peer], false);
  await window.changeRoots([root, nested], true);
  const separateManifest = await open([root, nested], outsideManifest, window.serialize());
  try {
    assert.equal(separateManifest.service.isWorkspaceTrusted(), false);
  } finally {
    separateManifest.dispose();
  }

  await service.setUrisTrust([parent], false);
  const afterRevocation = window.serialize();
  window.dispose();
  window = undefined;
  window = await open([root, nested], saved, afterRevocation);
  assert.equal(window.service.isWorkspaceTrusted(), false);
  assert.equal((await window.service.getUriTrustInfo(root)).trusted, false);
  assert.equal((await window.service.getUriTrustInfo(nested)).trusted, true);
  const direct = await open([root], undefined);
  try {
    assert.equal(direct.service.canSetWorkspaceTrust(), true);
    await direct.service.setWorkspaceTrust(true);
    assert.equal(direct.service.isWorkspaceTrusted(), true);
    assert.equal(direct.service.canSetWorkspaceTrust(), true);
    await direct.service.setWorkspaceTrust(false);
    assert.equal(direct.service.isWorkspaceTrusted(), false);
    await direct.service.setUrisTrust([parent], true);
    // A direct grant inside a trusted parent still cannot be revoked from
    // the workspace action because the parent would continue to grant trust.
    await direct.service.setUrisTrust([root], true);
    assert.equal(direct.service.isWorkspaceTrusted(), true);
    assert.equal(direct.service.canSetWorkspaceTrust(), false);
    await direct.service.setUrisTrust([root, parent], false);
    assert.equal(direct.service.isWorkspaceTrusted(), false);
    assert.equal(direct.service.canSetWorkspaceTrust(), true);
  } finally {
    direct.dispose();
  }

  const multi = await open([root, peer], saved);
  try {
    assert.equal(multi.service.canSetWorkspaceTrust(), true);
    await multi.service.setWorkspaceTrust(true);
    assert.equal(multi.service.isWorkspaceTrusted(), true);
    assert.equal(multi.service.canSetWorkspaceTrust(), false);
    assert.deepEqual(
      new Set(multi.service.getTrustedUris().map(uri => uri.toString())),
      new Set([root, peer, saved].map(uri => uri.toString())),
    );
    const switched = await open([root, peer], outsideManifest, multi.serialize());
    try {
      assert.equal(switched.service.isWorkspaceTrusted(), false);
      assert.equal(switched.service.canSetWorkspaceTrust(), true);
    } finally {
      switched.dispose();
    }
  } finally {
    multi.dispose();
  }

  console.log(JSON.stringify({
    pinned,
    platform: process.platform,
    resources: resources.length,
    workspaceTransitions: [false, true, false, true],
    outsideManifestTrusted: false,
    manageTrust: { direct: true, inherited: false, trustedMultiRoot: false, switchedManifestTrusted: false },
    restarted: { workspace: false, root: false, nested: true },
  }));
} finally {
  window?.dispose();
}
