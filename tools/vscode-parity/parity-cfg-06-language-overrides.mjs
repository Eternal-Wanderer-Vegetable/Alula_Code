import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-cfg-06-language-overrides.mjs <built Code-OSS checkout>');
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
const { ConfigurationScope, Extensions, OVERRIDE_PROPERTY_REGEX, resourceLanguageSettingsSchemaId } =
  await load('platform/configuration/common/configurationRegistry.js');
const { Extensions: JSONExtensions } = await load('platform/jsonschemas/common/jsonContributionRegistry.js');
const { ConfigurationModelParser } = await load('platform/configuration/common/configurationModels.js');
const { Configuration } = await load('workbench/services/configuration/common/configurationModels.js');
const { WORKSPACE_SCOPES, FOLDER_SCOPES } =
  await load('workbench/services/configuration/common/configuration.js');

const fixture = JSON.parse(readFileSync(new URL('./fixtures/cfg-06/language-overrides.json', import.meta.url), 'utf8'));
const log = new NullLogService();
const uri = path => URI.file(resolve('parity-cfg-06-language-overrides', path));
const roots = Object.keys(fixture.folders);
const workspace = new Workspace('cfg-06-lang', roots.map((root, index) =>
  new WorkspaceFolder({ uri: uri(root), name: 'same', index })), false,
uri('settings.code-workspace'), () => process.platform === 'win32');

Registry.as(Extensions.Configuration).registerConfiguration({
  id: 'parity-cfg-06-language-overrides',
  properties: Object.fromEntries(Object.keys(fixture.defaults)
    .filter(key => !OVERRIDE_PROPERTY_REGEX.test(key))
    .map(key => [key, {
      scope: key === 'explorer.compactFolders' ? ConfigurationScope.WINDOW : ConfigurationScope.LANGUAGE_OVERRIDABLE,
    }])),
});
const languageSchema = Registry.as(JSONExtensions.JSONContribution)
  .getSchemaContributions().schemas[resourceLanguageSettingsSchemaId].properties;
assert(!Object.hasOwn(languageSchema, 'explorer.compactFolders'));

function model(settings = {}, scopes) {
  // The fixed JSON schema admits only language-overridable keys inside a block.
  // The low-level parser alone can expose out-of-schema data.
  const admitted = Object.fromEntries(Object.entries(settings).flatMap(([key, value]) => {
    if (!OVERRIDE_PROPERTY_REGEX.test(key)) return [[key, value]];
    if (!value || typeof value !== 'object' || Array.isArray(value)) return [];
    return [[key, Object.fromEntries(Object.entries(value)
      .filter(([setting]) => Object.hasOwn(languageSchema, setting)))]];
  }));
  const parser = new ConfigurationModelParser('CFG-06 language overrides fixture', log);
  parser.parseRaw(admitted, { scopes });
  return parser.configurationModel;
}

for (const test of fixture.cases) {
  const { key, name, language, value, source } = test;
  const input = structuredClone(fixture);
  const resource = test.resource ? uri(test.resource) : undefined;
  const owner = resource && roots.find(root => workspace.getFolder(resource)?.uri.toString() === uri(root).toString());
  for (const [layer, block] of test.remove ?? []) {
    const settings = layer === 'folder' ? input.folders[owner] : input[layer];
    assert(Object.hasOwn(settings, block), name + ' removal target');
    delete settings[block];
  }

  const rootModels = new ResourceMap(roots.map(root => [uri(root), model(input.folders[root], FOLDER_SCOPES)]));
  const layers = {
    defaults: model(input.defaults),
    user: model(input.user),
    workspace: model(input.workspace, WORKSPACE_SCOPES),
    folder: owner ? rootModels.get(uri(owner)) : undefined,
  };
  const config = new Configuration(layers.defaults, model(), model(), layers.user, model(),
    layers.workspace, rootModels, model(), new ResourceMap(), workspace, log);
  const overrides = { resource, overrideIdentifier: language };
  assert.deepEqual(config.getValue(key, overrides), value, name + ' read');
  assert.deepEqual(config.inspect(key, overrides).value, value, name + ' inspect');

  const layer = layers[source];
  const candidate = language ? layer.getOverrideValue(key, language) : undefined;
  const contribution = candidate === undefined ? layer.getValue(key) : candidate;
  if (value && !Array.isArray(value) && typeof value === 'object') {
    for (const [property, entry] of Object.entries(contribution)) {
      assert.deepEqual(value[property], entry, name + ' source member ' + property);
    }
  } else {
    assert.deepEqual(contribution, value, name + ' source contribution');
  }
}

console.log('parity-cfg-06: ' + fixture.cases.length + ' Code-OSS language override cases passed');
