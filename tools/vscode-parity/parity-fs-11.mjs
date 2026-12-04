import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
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
const { parse } = await load('base/common/json.js');
const { extUriBiasedIgnorePathCase } = await load('base/common/resources.js');
const { isStoredWorkspaceFolder, rewriteWorkspaceFileForNewLocation, toWorkspaceFolders } =
  await load('platform/workspaces/common/workspaces.js');
const { WorkspaceConfigurationModelParser } =
  await load('workbench/services/configuration/common/configurationModels.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { Extensions } = await load('platform/jsonschemas/common/jsonContributionRegistry.js');
const { Registry } = await load('platform/registry/common/platform.js');
await load('workbench/api/common/configurationExtensionPoint.js');

const base = join(tmpdir(), 'alula-parity-fs-11');
const first = join(base, 'left', 'same');
const second = join(base, 'right', 'same');
const nested = join(first, 'nested');
const config = URI.file(join(base, 'projects', 'multi-root.code-workspace'));
const text = readFileSync(new URL('./fixtures/fs-11/multi-root.code-workspace', import.meta.url), 'utf8')
  .replace('@ABSOLUTE_PATH@', JSON.stringify(second))
  .replace('@FILE_URI@', JSON.stringify(URI.file(nested).toString()));
const decoded = parse(text);
const roots = toWorkspaceFolders(
  decoded.folders.filter(isStoredWorkspaceFolder),
  config,
  extUriBiasedIgnorePathCase,
);
assert.deepEqual(
  roots.map(root => root.uri.fsPath),
  [first, second, nested].map(path => URI.file(path).fsPath),
);
assert.deepEqual(roots.map(root => root.name), [' Relative 🐙 ', 'Absolute', 'Nested']);

const parser = new WorkspaceConfigurationModelParser(config.fsPath, new NullLogService());
parser.parse(text);
assert.equal(parser.settingsModel.getValue('editor.tabSize'), 2);
assert.equal(parser.settingsModel.getValue('fixture.literal'), 'https://example.test/*keep*/');
assert.equal(parser.tasksModel.getValue('tasks.version'), '2.0.0');
assert.deepEqual(parser.tasksModel.getValue('tasks.tasks'), []);
assert.equal(parser.launchModel.getValue('launch.version'), '0.2.0');
assert.deepEqual(parser.launchModel.getValue('launch.configurations'), []);

const schema = Registry.as(Extensions.JSONContribution).getSchemaContributions()
  .schemas['vscode://schemas/workspaceConfig'];
assert(schema.allowComments);
assert(schema.allowTrailingCommas);
assert.deepEqual(schema.required, ['folders']);
for (const section of ['settings', 'tasks', 'launch']) {
  assert.equal(schema.properties[section].type, 'object');
}
assert.equal(schema.properties.folders.minItems, 0);
assert(!Array.isArray(parse('{"settings": {}}').folders));

const target = URI.file(join(base, 'archive', '2026', 'renamed.code-workspace'));
const rewrittenText = rewriteWorkspaceFileForNewLocation(
  text, config, false, target, extUriBiasedIgnorePathCase,
);
const rewritten = parse(rewrittenText);
const moved = toWorkspaceFolders(rewritten.folders, target, extUriBiasedIgnorePathCase);
assert.deepEqual(moved.map(root => [root.uri.fsPath, root.name]),
  roots.map(root => [root.uri.fsPath, root.name]));
assert.equal(rewritten.folders[0].path, '../../left/same');
assert.equal(URI.file(rewritten.folders[1].path).fsPath, URI.file(second).fsPath);
assert.equal(URI.file(rewritten.folders[3].path).fsPath, URI.file(nested).fsPath);
for (const key of ['settings', 'tasks', 'launch', 'fixture.extra']) {
  assert.deepEqual(rewritten[key], decoded[key]);
}
assert(rewrittenText.includes('/* Section payloads use the same JSONC grammar. */'));

const untitled = parse(rewriteWorkspaceFileForNewLocation(
  JSON.stringify({ folders: [{ uri: URI.file(first).toString(), name: 'First' }] }),
  config, true, target, extUriBiasedIgnorePathCase,
));
assert.deepEqual(untitled.folders, [{ path: '../../left/same', name: 'First' }]);
console.log('FS-11 Code-OSS fixture passed (JSONC, settings, tasks, launch, schema and Save Workspace As)');
