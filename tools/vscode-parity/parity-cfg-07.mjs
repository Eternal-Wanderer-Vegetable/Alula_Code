import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, rename, rm, unlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-cfg-07.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);

const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)).href);
const { VSBuffer } = await load('base/common/buffer.js');
const { ResourceMap } = await load('base/common/map.js');
const { extUriBiasedIgnorePathCase: extUri } = await load('base/common/resources.js');
const { URI } = await load('base/common/uri.js');
const { ConfigurationChangeEvent, ConfigurationModelParser } =
  await load('platform/configuration/common/configurationModels.js');
const { FileService } = await load('platform/files/common/fileService.js');
const { DiskFileSystemProvider } = await load('platform/files/node/diskFileSystemProvider.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { Workspace, WorkspaceFolder } = await load('platform/workspace/common/workspace.js');
const { UserConfiguration } = await load('workbench/services/configuration/browser/configuration.js');
const { Configuration } = await load('workbench/services/configuration/common/configurationModels.js');

const log = new NullLogService();
const root = await mkdtemp(join(tmpdir(), 'parity-cfg-07-'));
const path = join(root, 'settings.json');
const uri = URI.file(path);
const fileService = new FileService(log);
const provider = new DiskFileSystemProvider(log);
const registration = fileService.registerProvider(uri.scheme, provider);
const user = new UserConfiguration(uri, undefined, undefined, {}, fileService, { extUri }, log);
const key = 'editor.tabSize';
const observed = [];
const subscription = user.onDidChangeConfiguration(model => observed.push(model.getValue(key)));
const json = value => JSON.stringify({ [key]: value });

async function expectLast(value) {
  for (let attempt = 0; attempt < 100; attempt++) {
    if (observed.length && observed.at(-1) === value) return;
    await sleep(50);
  }
  assert.deepEqual(observed, [value]);
}

try {
  assert.equal((await user.initialize()).getValue(key), undefined);
  await fileService.writeFile(uri, VSBuffer.fromString(json(3)));
  await expectLast(3);
  console.log('parity-cfg-07 reference saved creation: 3');

  observed.length = 0;
  await writeFile(path, json(5));
  await writeFile(path, json(7));
  await expectLast(7);
  assert(observed.every(value => value === 7));
  console.log('parity-cfg-07 reference external write burst: only 7');

  const replacement = join(root, 'new-settings');
  await writeFile(replacement, json(9));
  await rename(replacement, path);
  await expectLast(9);
  await unlink(path);
  await expectLast(undefined);
  console.log('parity-cfg-07 reference rename replacement and deletion: 9, unset');

  const left = URI.file(join(root, 'left'));
  const right = URI.file(join(root, 'right'));
  const workspace = new Workspace('cfg-07', [left, right].map((folder, index) =>
    new WorkspaceFolder({ uri: folder, name: extUri.basename(folder), index })), false,
    URI.file(join(root, 'pair.code-workspace')), () => process.platform === 'win32');
  function model(values = {}) {
    const parser = new ConfigurationModelParser('CFG-07 fixture', log);
    parser.parseRaw(values);
    return parser.configurationModel;
  }

  const empty = model();
  const folders = new ResourceMap();
  folders.set(left, model({ [key]: 5 }));
  folders.set(right, model({ [key]: 8 }));
  const config = new Configuration(empty, empty, empty, empty, empty, empty, folders,
    empty, new ResourceMap(), workspace, log);
  const previous = { data: config.toData(), workspace };
  const change = config.compareAndUpdateFolderConfiguration(left, model({ [key]: 9 }));
  const event = new ConfigurationChangeEvent(change, previous, config, workspace, log);
  const leftResource = { resource: extUri.joinPath(left, 'one.txt') };
  const rightResource = { resource: extUri.joinPath(right, 'two.txt') };
  assert(event.affectsConfiguration(key, leftResource));
  assert(!event.affectsConfiguration(key, rightResource));
  assert.equal(config.getValue(key, rightResource), 8);
  console.log('parity-cfg-07 reference affected resource: left only, right stays 8');
} finally {
  subscription.dispose();
  user.dispose();
  registration.dispose();
  fileService.dispose();
  provider.dispose();
  await rm(root, { recursive: true, force: true });
}
