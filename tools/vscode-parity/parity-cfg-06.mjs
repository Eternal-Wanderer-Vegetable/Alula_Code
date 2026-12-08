import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-cfg-06.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);

const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)).href);
const { URI } = await load('base/common/uri.js');
const { ResourceMap } = await load('base/common/map.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { Workspace, WorkspaceFolder } = await load('platform/workspace/common/workspace.js');
const { Registry } = await load('platform/registry/common/platform.js');
const { ConfigurationScope, Extensions } = await load('platform/configuration/common/configurationRegistry.js');
const { ConfigurationModelParser } = await load('platform/configuration/common/configurationModels.js');
const { Configuration } = await load('workbench/services/configuration/common/configurationModels.js');
const { WORKSPACE_SCOPES, FOLDER_SCOPES } =
  await load('workbench/services/configuration/common/configuration.js');

const fixture = JSON.parse(readFileSync(new URL('./fixtures/cfg-06/scopes.json', import.meta.url), 'utf8'));
const log = new NullLogService();
const uri = path => URI.file(resolve('parity-cfg-06', path));

Registry.as(Extensions.Configuration).registerConfiguration({
  id: 'parity-cfg-06',
  properties: Object.fromEntries(Object.entries(fixture.scopes).map(([key, scope]) =>
    [key, { scope: ConfigurationScope[scope] }])),
});

function model(settings = {}, scopes) {
  const parser = new ConfigurationModelParser('CFG-06 fixture', log);
  parser.parseRaw(settings, { scopes });
  return parser.configurationModel;
}

for (const test of fixture.cases) {
  const single = test.mode === 'single';
  const roots = test.mode === 'empty' ? [] : single ? ['left/same'] : Object.keys(fixture.folders);
  const folders = roots.map((path, index) =>
    new WorkspaceFolder({ uri: uri(path), name: path.split('/').at(-1), index }));
  const workspace = new Workspace('cfg-06', folders, false,
    test.mode === 'multi' ? uri('parity.code-workspace') : null, () => process.platform === 'win32');
  if (test.remove) {
    // Keep the removed folder's configuration in the fixture to ensure ownership
    // is recomputed from the current roots.
    workspace.folders = folders.filter(folder => folder.uri.toString() !== uri(test.remove).toString());
  }
  const defaults = model(fixture.defaults);
  const user = model(fixture.user);
  const rootModels = new ResourceMap(roots.map(path => [uri(path),
    model(fixture.folders[path], single ? WORKSPACE_SCOPES : FOLDER_SCOPES)]));
  const project = single ? rootModels.get(uri('left/same'))
    : model(test.mode === 'multi' ? fixture.workspace : {}, WORKSPACE_SCOPES);
  const config = new Configuration(defaults, model(), model(), user, model(), project,
    rootModels, model(), new ResourceMap(), workspace, log);
  const resource = test.resource === null ? undefined : uri(test.resource);
  const owner = resource ? workspace.getFolder(resource) : null;
  assert.equal(owner?.uri.toString(), test.owner ? uri(test.owner).toString() : undefined, test.name);
  const overrides = { resource };

  for (const key of Object.keys(fixture.scopes).filter(key => key !== 'files.exclude')) {
    // The upstream inspect API exposes the raw contents of filtered models.
    // Attribute the effective value using the models' admitted values.
    const admitted = [
      ['defaults', defaults.getValue(key)],
      ['user', user.getValue(key)],
      ['workspace', project.getValue(key)],
      ['folder', single || !owner ? undefined : rootModels.get(owner.uri)?.getValue(key)],
    ];
    const [source, value] = admitted.findLast(([, value]) => value !== undefined);
    const [expectedSource, expectedValue] = ({
      'editor.tabSize': [test.source, test.tabSize],
      'explorer.compactFolders': [test.mode === 'empty' ? 'user' : 'workspace', test.mode !== 'multi'],
      'update.mode': ['user', 'manual'],
      'git.path': ['user', 'user-git'],
      'security.allowedUNCHosts': ['user', ['user']],
      'emmet.extensionsPath': [test.source, test.source === 'folder'
        ? fixture.folders[test.owner][key] : test.source === 'workspace'
          ? (single ? fixture.folders['left/same'] : fixture.workspace)[key] : fixture.user[key]],
    })[key];
    assert.deepEqual([source, value], [expectedSource, expectedValue], test.name + ' ' + key);
    assert.deepEqual(config.getValue(key, overrides), expectedValue, test.name + ' ' + key);
    assert.deepEqual(config.inspect(key, overrides).value, expectedValue, test.name + ' ' + key);
  }

  const selected = single ? 'left/same' : test.owner;
  const excludes = fixture.folders[selected]?.['files.exclude'];
  assert.deepEqual(config.getValue('files.exclude', overrides), excludes, test.name + ' files.exclude');
}

console.log(`parity-cfg-06: ${fixture.cases.length} Code-OSS resource and scope cases passed`);
