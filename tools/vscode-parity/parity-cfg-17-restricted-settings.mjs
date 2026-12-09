import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [reference] = process.argv.slice(2);
assert(reference, 'Usage: node parity-cfg-17-restricted-settings.mjs <built Code-OSS checkout>');
const inventory = new URL('../../docs/diagnostics/2026-12-07-p07/cfg-01-inventory.ndjson', import.meta.url);
const [header, ...rows] = readFileSync(inventory, 'utf8').trimEnd().split(/\r?\n/u).map(JSON.parse);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), header.reference.commit);

const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)).href);
const { URI } = await load('base/common/uri.js');
const { ResourceMap } = await load('base/common/map.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { Workspace, WorkspaceFolder } = await load('platform/workspace/common/workspace.js');
const { Registry } = await load('platform/registry/common/platform.js');
const { ConfigurationScope, Extensions } = await load('platform/configuration/common/configurationRegistry.js');
const { ConfigurationModelParser } = await load('platform/configuration/common/configurationModels.js');
const { Configuration } = await load('workbench/services/configuration/common/configurationModels.js');
const { WORKSPACE_SCOPES, FOLDER_SCOPES } = await load('workbench/services/configuration/common/configuration.js');

const fixture = JSON.parse(readFileSync(new URL('./fixtures/cfg-17/restricted-settings.json', import.meta.url), 'utf8'));
const log = new NullLogService();
const uri = path => URI.file(resolve('parity-cfg-17-restricted-settings', path));
const keys = [...new Set(fixture.cases.map(test => test.key))];
const measured = new Map(rows.map(row => [row.key, row.platform.host.win32]));
const properties = Object.fromEntries(keys.map(key => {
  const entry = measured.get(key);
  assert.equal(entry.state, 'observed', key);
  const scope = entry.scope.toUpperCase().replaceAll('-', '_');
  return [key, { scope: ConfigurationScope[scope], restricted: entry.restricted, default: entry.default }];
}));
Registry.as(Extensions.Configuration).registerConfiguration({ id: 'parity-cfg-17', properties });

function parser(settings, options) {
  const model = new ConfigurationModelParser('CFG-17 fixture', log);
  model.parseRaw(settings, options);
  return model;
}

const defaults = parser(Object.fromEntries(keys.map(key => [key, properties[key].default]))).configurationModel;
const user = parser(fixture.user).configurationModel;
const empty = parser({}).configurationModel;
const manifest = parser(fixture.workspace, { scopes: WORKSPACE_SCOPES });
const folderParsers = new Map(Object.entries(fixture.folders)
  .map(([name, data]) => [name, parser(data, { scopes: FOLDER_SCOPES })]));
const single = parser(fixture.folders.left, { scopes: WORKSPACE_SCOPES });
assert(manifest.restrictedConfigurations.includes('editor.unicodeHighlight.allowedCharacters'));
assert(folderParsers.get('left').restrictedConfigurations.includes('markdown.styles'));

function verify(test, trusted) {
  const skipRestricted = !trusted;
  const names = test.single ? ['left'] : [...folderParsers.keys()];
  const workspace = new Workspace('cfg-17', names.map((name, index) =>
    new WorkspaceFolder({ uri: uri(name), name, index })), false,
    test.single ? null : uri('example.code-workspace'), () => process.platform === 'win32');
  const workspaceParser = test.single ? single : manifest;
  workspaceParser.reparse({ scopes: WORKSPACE_SCOPES, skipRestricted });
  const workspaceModel = workspaceParser.configurationModel;
  const folders = new ResourceMap();
  if (!test.single) {
    for (const [name, folder] of folderParsers) {
      folder.reparse({ scopes: FOLDER_SCOPES, skipRestricted });
      folders.set(uri(name), folder.configurationModel);
    }
  }
  const config = new Configuration(defaults, empty, empty, user, empty,
    workspaceModel, folders, empty, new ResourceMap(), workspace, log);
  const { key, name, value, language, source } = test;
  const resource = test.resource ? uri(test.resource) : undefined;
  const owner = resource && workspace.getFolder(resource);
  const models = { defaults, user, workspace: workspaceModel, folder: owner && folders.get(owner.uri) };
  const overrides = { resource, overrideIdentifier: language };
  assert.deepEqual(config.getValue(key, overrides), value, name + ' effective value');
  assert.deepEqual(config.inspect(key, overrides).value, value, name + ' inspected value');
  const explicit = Object.fromEntries(['user', 'workspace', 'folder'].flatMap(layer => {
    const entry = models[layer]?.getValue(key);
    return entry === undefined ? [] : [[layer, entry]];
  }));
  assert.deepEqual(explicit, test.layers, name + ' contributing layers');
  // Multiple language groups can overlay an object. Its last member comes
  // from the expected source, even if the object has other contributors.
  const contributor = models[source];
  const contribution = (language ? contributor.getOverrideValue(key, language) : undefined) ?? contributor.getValue(key);
  if (value && typeof value === 'object' && !Array.isArray(value)) {
    assert(contribution && Object.entries(contribution).every(([key, entry]) => value[key] === entry), name + ' source');
  } else {
    assert.deepEqual(contribution, value, name + ' source');
  }
}

// Reparse the same models from the same raw inputs through grant and revoke.
const cases = fixture.cases.filter(test => !test.trusted);
for (const test of cases) verify(test, false);
for (const test of fixture.cases.filter(test => test.trusted)) verify(test, true);
for (const test of cases) verify(test, false);
console.log('parity-cfg-17: ' + fixture.cases.length + ' fixed-reference cases passed, including revocation replay');
