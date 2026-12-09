import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { chmod, mkdir, mkdtemp, readFile, rm, unlink, utimes, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-cfg-07-settings-recovery.mjs <built Code OSS checkout>');
const checkout = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(), pinned);

const load = path => import(pathToFileURL(resolve(checkout, 'out/vs', path)).href);
const { VSBuffer } = await load('base/common/buffer.js');
const { Event } = await load('base/common/event.js');
const { extUriBiasedIgnorePathCase: extUri } = await load('base/common/resources.js');
const { URI } = await load('base/common/uri.js');
const { FileService } = await load('platform/files/common/fileService.js');
const { FileOperationResult } = await load('platform/files/common/files.js');
const { DiskFileSystemProvider } = await load('platform/files/node/diskFileSystemProvider.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { UserConfiguration } = await load('workbench/services/configuration/browser/configuration.js');
const { TextFileSaveErrorHandler } =
  await load('workbench/contrib/files/browser/editors/textFileSaveErrorHandler.js');
const { getLanguageService, TextDocument } = await import(pathToFileURL(resolve(checkout,
  'extensions/json-language-features/server/node_modules/vscode-json-languageservice/lib/esm/jsonLanguageService.js')).href);

const root = await mkdtemp(join(tmpdir(), 'cfg-07-recovery-'));
const path = join(root, 'settings.json');
const uri = URI.file(path);
const log = new NullLogService();
const fileService = new FileService(log);
const provider = new DiskFileSystemProvider(log);
const registration = fileService.registerProvider(uri.scheme, provider);
const user = new UserConfiguration(uri, undefined, undefined, {}, fileService, { extUri }, log);
const languageService = getLanguageService({});
const font = 'editor.fontSize';
const tab = 'editor.tabSize';
const schema = { schema: { type: 'object', properties: { [font]: { type: 'number' }, [tab]: { type: 'number' } } } };
languageService.configure({
  allowComments: true,
  schemas: [{ uri: 'vscode://schemas/cfg-07-fixture', fileMatch: ['**/settings.json'], ...schema }],
});

async function diagnostics(text) {
  const document = TextDocument.create(uri.toString(), 'jsonc', 1, text);
  return languageService.doValidation(document, languageService.parseJSONDocument(document),
    { comments: 'ignore', trailingCommas: 'ignore' });
}

function saveErrorActions(error) {
  let observed;
  const handler = Object.assign(Object.create(TextFileSaveErrorHandler.prototype), {
    messages: new Map(),
    notificationService: {
      notify(notification) {
        observed = notification;
        return { onDidClose: Event.None };
      },
    },
    instantiationService: {
      createInstance: Action => ({ name: Action.name, dispose() {} }),
    },
  });
  handler.onSaveError(error, { resource: uri }, {});
  return observed;
}

async function failure(operation, expectedCode) {
  try {
    await operation();
  } catch (error) {
    assert.equal(error.fileOperationResult, expectedCode);
    return saveErrorActions(error);
  }
  assert.fail('expected save error');
}

try {
  await user.initialize();
  const malformed = '{\r\n  // 😀\r\n  "editor.fontSize": 28,\r\n  "editor.tabSize": }';
  await writeFile(path, malformed);
  let model = await user.reload();
  assert.equal(model.getValue(font), 28);
  assert.equal(model.getValue(tab), undefined);
  assert((await diagnostics(malformed)).some(item => item.severity === 1));

  const wrongType = '{"editor.fontSize":"large","editor.tabSize":5}';
  await writeFile(path, wrongType);
  model = await user.reload();
  assert.equal(model.getValue(font), 'large');
  assert.equal(model.getValue(tab), 5);
  const typeProblems = await diagnostics(wrongType);
  assert.equal(typeProblems.length, 1);
  assert.match(typeProblems[0].message, /number/i);

  await unlink(path);
  model = await user.reload();
  assert.equal(model.getValue(font), undefined);
  assert.equal(model.getValue(tab), undefined);

  const original = '\uFEFF{\r\n  "editor.fontSize": 15\r\n}\r\n';
  const external = '\uFEFF{\r\n  // 外部 😀\r\n  "editor.fontSize": 25\r\n}\r\n';
  const draft = '\uFEFF{\r\n  // 本地 😀\r\n  "editor.fontSize": 19\r\n}\r\n';
  await writeFile(path, original);
  const baseline = await fileService.resolve(uri);
  await writeFile(path, external);
  const advanced = new Date(baseline.mtime + 3000);
  await utimes(path, advanced, advanced);
  const save = options => fileService.writeFile(uri, VSBuffer.fromString(draft), options);
  const stale = await failure(() => save({ mtime: baseline.mtime, etag: baseline.etag }),
    FileOperationResult.FILE_MODIFIED_SINCE);
  assert.match(stale.message, /newer/i);
  assert.deepEqual(stale.actions.primary.map(action => action.name),
    ['ResolveSaveConflictAction', 'SaveModelIgnoreModifiedSinceAction']);
  assert.deepEqual(await readFile(path), Buffer.from(external));

  await chmod(path, 0o444);
  try {
    const readOnly = await failure(() => save(), FileOperationResult.FILE_WRITE_LOCKED);
    assert.match(readOnly.message, /read-only/i);
    assert.deepEqual(readOnly.actions.primary.map(action => action.name),
      ['UnlockModelAction', 'SaveModelAsAction', 'RevertModelAction']);
    assert.deepEqual(await readFile(path), Buffer.from(external));
  } finally {
    await chmod(path, 0o644);
  }

  const blocked = URI.file(join(root, 'blocked.json'));
  await mkdir(blocked.fsPath);
  const invalid = await failure(() => fileService.writeFile(blocked, VSBuffer.fromString(draft)),
    FileOperationResult.FILE_IS_DIRECTORY);
  assert.deepEqual(invalid.actions.primary.map(action => action.name),
    ['RetrySaveModelAction', 'SaveModelAsAction', 'RevertModelAction']);
  assert.deepEqual(await readFile(path), Buffer.from(external));

  await save();
  assert.deepEqual(await readFile(path), Buffer.from(draft));
  model = await user.reload();
  assert.equal(model.getValue(font), 19);
  assert.deepEqual(await diagnostics(draft.slice(1)), []);
  console.log('parity-cfg-07 Code OSS: partial JSONC, type diagnostic, deletion, conflict, write lock, retry and exact bytes passed');
} finally {
  user.dispose();
  registration.dispose();
  fileService.dispose();
  provider.dispose();
  await rm(root, { recursive: true, force: true });
}
