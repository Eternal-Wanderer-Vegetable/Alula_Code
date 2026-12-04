import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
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
const { Emitter, Event } = await load('base/common/event.js');
const { ConfirmResult } = await load('platform/dialogs/common/dialogs.js');
const { ExplorerModel } = await load('workbench/contrib/files/common/explorerModel.js');
const { WorkspaceWatcher } = await load('workbench/contrib/files/browser/workspaceWatcher.js');
const { SortOrder } = await load('workbench/contrib/files/common/files.js');

const temp = mkdtempSync(join(tmpdir(), 'code-oss-fs-12-'));
const folder = name => ({ name, uri: URI.file(join(temp, name)) });
const first = folder('first');
const second = folder('second');
const next = folder('next');
const changed = new Emitter();
let folders = [first, second];
const workspace = {
  getWorkspace: () => ({ folders }),
  onDidChangeWorkspaceFolders: changed.event,
  onDidChangeWorkbenchState: Event.None,
};
const uriIdentity = { extUri: { getComparisonKey: uri => uri.toString() } };
const active = new Set();
const disposed = new Set();
const fileService = {
  hasCapability: () => process.platform !== 'win32',
  onDidWatchError: Event.None,
  resolve: async uri => ({
    resource: uri,
    name: basename(uri.fsPath),
    isDirectory: true,
    children: readdirSync(uri.fsPath).map(name => ({
      resource: URI.file(join(uri.fsPath, name)),
      name,
      isDirectory: false,
    })),
  }),
  watch: uri => {
    const path = uri.toString();
    active.add(path);
    return { dispose() {
      assert(active.delete(path), 'watch disposed twice');
      disposed.add(path);
    } };
  },
};
const configuration = {
  onDidChangeConfiguration: Event.None,
  getValue: () => ({ watcherExclude: {}, explorer: { fileNesting: { enabled: false } } }),
};

const explorer = new ExplorerModel(workspace, uriIdentity, fileService, configuration, {});
const watcher = new WorkspaceWatcher(fileService, configuration, workspace, {}, {}, uriIdentity, {}, {});
try {
  for (const { name, uri } of [first, second, next]) {
    mkdirSync(uri.fsPath);
    writeFileSync(join(uri.fsPath, name + '.txt'), name);
  }
  const [left, right] = explorer.roots;
  const children = async root => (await root.fetchChildren(SortOrder.Default)).map(child => child.name);
  assert.deepEqual(await children(left), ['first.txt']);
  assert.deepEqual(await children(right), ['second.txt']);

  const moved = join(temp, 'away');
  renameSync(first.uri.fsPath, moved);
  left.forgetChildren();
  await assert.rejects(() => children(left), { code: 'ENOENT' });
  assert.equal(left.error.code, 'ENOENT');
  assert.deepEqual(explorer.roots, [left, right]);
  assert.deepEqual(await children(right), ['second.txt']);

  renameSync(moved, first.uri.fsPath);
  assert.deepEqual(await children(left), ['first.txt']);
  assert.equal(left.error, undefined);
  rmSync(first.uri.fsPath, { recursive: true });
  left.forgetChildren();
  await assert.rejects(() => children(left), { code: 'ENOENT' });
  assert.deepEqual(await children(right), ['second.txt']);

  // The confirmation branch runs after the hot-exit decision.
  const source = readFileSync(compiled(
    'workbench/services/workingCopy/electron-browser/workingCopyBackupTracker.js',
  ), 'utf8');
  const start = source.indexOf('\n  async confirmBeforeShutdown(');
  const end = source.indexOf('\n  }', start);
  assert(start >= 0 && end > start);
  const tracker = runInNewContext('({' + source.slice(start, end + 4) + '})', { ConfirmResult });
  let decision = ConfirmResult.CANCEL;
  let dirty = true;
  tracker.fileDialogService = { showSaveConfirm: async () => decision };
  tracker.doRevertAllBeforeShutdown = async () => { dirty = false; };
  tracker.noVeto = async () => false;
  const modified = [{ name: 'first.txt' }];
  assert.equal(await tracker.confirmBeforeShutdown(modified), true);
  assert.equal(dirty, true);
  assert.deepEqual([...active], [first.uri.toString(), second.uri.toString()]);

  decision = ConfirmResult.DONT_SAVE;
  assert.equal(await tracker.confirmBeforeShutdown(modified), false);
  assert.equal(dirty, false);
  folders = [second, next];
  changed.fire({ removed: [first], added: [next], changed: [] });
  assert.deepEqual(explorer.roots.map(root => root.resource), [second.uri, next.uri]);
  assert.deepEqual([...active], [second.uri.toString(), next.uri.toString()]);
  assert.deepEqual([...disposed], [first.uri.toString()]);
  console.log('FS-12 pinned Code-OSS: root delete, rename, recovery, cancel and scoped watch disposal passed.');
} finally {
  watcher.dispose();
  explorer.dispose();
  changed.dispose();
  assert.equal(active.size, 0);
  rmSync(temp, { recursive: true, force: true });
}
