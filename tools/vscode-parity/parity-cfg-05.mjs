import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-cfg-05.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);

const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)).href);
const { URI } = await load('base/common/uri.js');
const { ResourceMap } = await load('base/common/map.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { Workspace, WorkspaceFolder } = await load('platform/workspace/common/workspace.js');
const { Configuration, ConfigurationModelParser } =
  await load('platform/configuration/common/configurationModels.js');

const fixture = JSON.parse(readFileSync(new URL('./fixtures/cfg-05/layers.json', import.meta.url), 'utf8'));
const log = new NullLogService();
const folder = URI.file(resolve('cfg-05-root'));
const workspace = new Workspace('cfg-05', [
  new WorkspaceFolder({ uri: folder, name: 'root', index: 0 }),
], false, URI.file(resolve('cfg-05.code-workspace')), () => false);
const resource = URI.joinPath(folder, 'file.txt');

function model(settings = {}) {
  const parser = new ConfigurationModelParser('CFG-05 fixture', log);
  parser.parseRaw(settings);
  return parser.configurationModel;
}

const defaults = Object.fromEntries(fixture.cases
  .filter(test => Object.hasOwn(test, 'defaults'))
  .map(test => [test.key, test.defaults]));

function configuration({ user, workspace: workspaceValues, folder: folderValues }) {
  return new Configuration(
    model(defaults), model(), model(), model(user), model(), model(workspaceValues),
    new ResourceMap(folderValues ? [[folder, model(folderValues)]] : []),
    model(), new ResourceMap(), log,
  );
}

const config = configuration(fixture);
for (const test of fixture.cases) {
  const { key, name, value } = test;
  const result = config.inspect(key, { resource }, workspace);
  assert.deepEqual(result.defaultValue, test.defaults, name + ' default');
  assert.deepEqual(result.userValue, fixture.user[key], name + ' user');
  assert.deepEqual(result.workspaceValue, fixture.workspace[key], name + ' workspace');
  assert.deepEqual(result.workspaceFolderValue, fixture.folder[key], name + ' folder');
  assert.deepEqual(result.value, value, name + ' inspection');
  assert.deepEqual(config.getValue(key, { resource }, workspace), value, name + ' read');
}

const key = 'editor.tabSize';
assert.equal(configuration({ ...fixture, folder: undefined }).getValue(key, { resource }, workspace), 6);
assert.equal(configuration({ user: fixture.user }).getValue(key, { resource }, workspace), 2);
assert.equal(configuration({}).getValue(key, { resource }, workspace), 4);
assert.deepEqual(config.getValue('editor.rulers', {}, workspace), [120]);

console.log('CFG-05 Code-OSS fixture passed (4 layers, inspection, removal, recursive objects, arrays, null and missing)');
