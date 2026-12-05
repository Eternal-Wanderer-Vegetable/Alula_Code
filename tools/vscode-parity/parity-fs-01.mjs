import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { chmod, mkdir, mkdtemp, readFile, readdir, rm, stat, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Pass the checkout root of the compiled Code-OSS reference');
const checkout = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);

const load = path => import(pathToFileURL(join(checkout, 'out/vs', path)).href);
const { URI } = await load('base/common/uri.js');
const resources = await load('base/common/resources.js');
const { trim, rtrim } = await load('base/common/strings.js');
const { coalesce } = await load('base/common/arrays.js');
const { isValidBasename } = await load('base/common/extpath.js');
const { OS, isWindows } = await load('base/common/platform.js');
const { localize } = await load('nls.js');
const { FileService } = await load('platform/files/common/fileService.js');
const { DiskFileSystemProvider } = await load('platform/files/node/diskFileSystemProvider.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { ResourceFileEdit } = await load('editor/browser/services/bulkEditService.js');

// The browser module imports CSS and requires a workbench window. Execute its
// compiled creation handler and validator with recorded view/editor adapters.
const compiled = await readFile(join(checkout, 'out/vs/workbench/contrib/files/browser/fileActions.js'), 'utf8');
function section(start, end) {
  const from = compiled.indexOf(start);
  const to = compiled.indexOf(end, from + start.length);
  assert(from >= 0 && to > from, start);
  return compiled.slice(from, to);
}
const services = [
  'IExplorerService', 'IFileService', 'IConfigurationService', 'IFilesConfigurationService',
  'IEditorService', 'IViewsService', 'INotificationService', 'IRemoteAgentService',
  'ICommandService', 'IPathService',
];
const bootstrap = Function(...services, 'resources', 'trim', 'rtrim', 'coalesce',
  'nls', 'Severity', 'OS', 'NewExplorerItem', 'ResourceFileEdit', 'onErrorWithRetry',
  'NEW_UNTITLED_FILE_COMMAND_ID',
  section('async function refreshIfSeparator(', 'async function deleteFiles(')
  + section('function validateFileName(', 'class CompareNewUntitledTextFilesAction')
  + section('async function openExplorerAndCreate(', 'CommandsRegistry.registerCommand(')
  + 'return openExplorerAndCreate;');

const cases = JSON.parse(await readFile(new URL('./fixtures/fs-01/create.json', import.meta.url), 'utf8'));
const sandbox = await mkdtemp(join(tmpdir(), 'alula-fs01-'));
const log = new NullLogService();
const fileService = new FileService(log);
const provider = new DiskFileSystemProvider(log);
const registration = fileService.registerProvider('file', provider);

try {
  const selectedPath = join(sandbox, 'right', 'selected');
  await mkdir(join(sandbox, 'left'));
  await mkdir(selectedPath, { recursive: true });
  await writeFile(join(selectedPath, 'keep.txt'), 'original 🐙');
  await mkdir(join(selectedPath, 'locked'));
  const item = (path, directory, parent) => ({
    resource: URI.file(path), isDirectory: directory, parent,
    getChild(name) {
      // ExplorerItem.getChild looks up immediate model children.
      const expected = isWindows ? name.toLowerCase() : name;
      return this === selected && expected === 'keep.txt' ? keep : undefined;
    },
    addChild() {}, removeChild() {},
  });
  const first = item(join(sandbox, 'left'), true);
  const selected = item(selectedPath, true);
  const keep = item(join(selectedPath, 'keep.txt'), false, selected);
  const locked = item(join(selectedPath, 'locked'), true, selected);
  let context;
  let editable;
  let outcome;
  let finish;
  const explorer = {
    roots: [first, item(join(sandbox, 'right'), true)],
    getViewId: () => 'explorer',
    getContext: () => context ? [context] : [],
    async setEditable(_, next) { editable = next; },
    async refresh() {},
    async select(uri) { finish({ kind: 'folder', path: uri.fsPath }); },
    async applyBulkEdit([edit]) {
      if (edit.options.folder) await fileService.createFolder(edit.newResource);
      else await fileService.createFile(edit.newResource);
    },
  };
  const dependencies = [
    explorer, fileService, {}, {}, {
      async openEditor({ resource, options }) {
        assert.equal(options.pinned, true);
        finish({ kind: 'file', path: resource.fsPath });
      },
    }, { isViewVisible: () => true, openView: async () => ({}) }, {},
    { getEnvironment: async () => undefined }, {},
    { hasValidBasename: (_, __, name) => isValidBasename(name, isWindows) },
  ];
  const open = bootstrap(...services, resources, trim, rtrim, coalesce, { localize },
    { Error: 'error', Warning: 'warning' }, OS,
    class { constructor(_file, _config, _files, parent) {
      this.name = ''; this.parent = parent; this.resource = parent.resource;
    } }, ResourceFileEdit, (_, error) => finish({ kind: 'failure', error }), 'untitled');
  const accessor = { get: name => dependencies[services.indexOf(name)] };

  for (const test of cases) {
    context = { selected, keep }[test.target];
    await open(accessor, test.command === 'folder');
    const validation = editable.validationMessage(test.input);
    if (test.result === 'invalid' || test.result === 'conflict') {
      assert.equal(validation?.severity, 'error', test.input);
      await editable.onFinish(test.input, false);
    } else if (test.result === 'cancel') {
      assert.notEqual(validation?.severity, 'error');
      await editable.onFinish(test.input, false);
    } else {
      assert.notEqual(validation?.severity, 'error', test.input);
      outcome = new Promise(resolve => { finish = resolve; });
      await editable.onFinish(test.input, true);
      const result = await outcome;
      assert.equal(result.kind, test.result, String(result.error));
      assert.equal(resolve(result.path), resolve(URI.file(join(sandbox, test.path)).fsPath));
      const entry = await stat(result.path);
      assert.equal(entry.isDirectory(), test.result === 'folder');
      if (entry.isFile()) assert.equal(entry.size, 0);
    }
    assert.equal(editable, null);
  }
  if (isWindows || process.getuid() !== 0) {
    context = locked;
    const lockPath = locked.resource.fsPath;
    const sid = isWindows
      ? /S-1-[\d-]+/.exec(execFileSync('whoami', ['/user', '/fo', 'csv', '/nh'], {
        encoding: 'utf8',
      }))[0]
      : null;
    if (sid) execFileSync('icacls', [lockPath, '/deny', '*' + sid + ':(WD,AD)']);
    else await chmod(lockPath, 0o555);
    try {
      await open(accessor, false);
      outcome = new Promise(resolve => { finish = resolve; });
      await editable.onFinish('denied.txt', true);
      assert.equal((await outcome).kind, 'failure');
      assert.deepEqual(await readdir(locked.resource.fsPath), []);
    } finally {
      if (sid) execFileSync('icacls', [lockPath, '/remove:d', '*' + sid]);
      else await chmod(lockPath, 0o755);
    }
  }
  assert.equal(await readFile(keep.resource.fsPath, 'utf8'), 'original 🐙');
  assert.deepEqual(await readdir(join(sandbox, 'left')), ['first.txt']);
  assert.deepEqual((await readdir(selectedPath)).sort(), ['branch', 'folder', 'keep.txt', 'locked', 'slash']);
  console.log('FS-01 Code-OSS fixture passed');
} finally {
  registration.dispose();
  provider.dispose();
  fileService.dispose();
  await rm(sandbox, { recursive: true, force: true });
}
