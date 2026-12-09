import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-cfg-07-explorer-settings.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
const git = (...args) => execFileSync('git', ['-C', reference, ...args], { encoding: 'utf8' });
assert.equal(git('rev-parse', 'HEAD').trim(), pinned);
const contributions = git('show', 'HEAD:src/vs/workbench/contrib/files/browser/files.contribution.ts');

const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)).href);
const { URI } = await load('base/common/uri.js');
const { ResourceMap } = await load('base/common/map.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { Registry } = await load('platform/registry/common/platform.js');
const { Workspace, WorkspaceFolder } = await load('platform/workspace/common/workspace.js');
const { ConfigurationScope, Extensions } = await load('platform/configuration/common/configurationRegistry.js');
const { ConfigurationModelParser } = await load('platform/configuration/common/configurationModels.js');
const { Configuration } = await load('workbench/services/configuration/common/configurationModels.js');
const { WORKSPACE_SCOPES, FOLDER_SCOPES } = await load('workbench/services/configuration/common/configuration.js');
const { ExplorerFileNestingTrie } = await load('workbench/contrib/files/common/explorerFileNestingTrie.js');

const windowKeys = [
  'explorer.sortOrder', 'explorer.sortOrderLexicographicOptions', 'explorer.sortOrderReverse',
  'explorer.compactFolders', 'explorer.fileNesting.expand', 'explorer.autoReveal',
  'explorer.autoRevealExclude',
];
const resourceKeys = [
  'explorer.fileNesting.enabled', 'explorer.fileNesting.patterns',
  'files.exclude', 'explorer.excludeGitIgnore',
];
const properties = {};
const lines = contributions.split(/\r?\n/);
for (const key of [...windowKeys, ...resourceKeys]) {
  const registrationKey = key === 'files.exclude' ? '[FILES_EXCLUDE_CONFIG]' : "'" + key + "'";
  const start = lines.findIndex(line => line.trim() === registrationKey + ': {');
  assert.notEqual(start, -1, key);
  const indent = lines[start].match(/^\s+/)[0];
  const end = lines.findIndex((line, index) => index > start &&
    (line === indent + '},' || line === indent + '}'));
  assert(end > start, key);
  const declared = lines.slice(start, end).join('\n').match(/['"]?scope['"]?: ConfigurationScope\.(\w+)/);
  const scope = declared?.[1] ?? 'WINDOW';
  assert.equal(scope, resourceKeys.includes(key) ? 'RESOURCE' : 'WINDOW', key);
  properties[key] = { scope: ConfigurationScope[scope] };
}
Registry.as(Extensions.Configuration).registerConfiguration({ id: 'parity-cfg-07-explorer', properties });

const log = new NullLogService();
function model(data = {}, scopes) {
  const parser = new ConfigurationModelParser('Explorer settings', log);
  parser.parseRaw(data, { scopes });
  return parser.configurationModel;
}

const uri = path => URI.file(resolve('parity-cfg-07', path));
const roots = ['left', 'right'].map((name, index) =>
  new WorkspaceFolder({ name, index, uri: uri(name) }));
const workspace = new Workspace('cfg-07', roots, false, uri('project.code-workspace'));
const values = {
  'explorer.sortOrder': ['default', 'filesFirst', 'mixed'],
  'explorer.sortOrderLexicographicOptions': ['default', 'upper', 'lower'],
  'explorer.sortOrderReverse': [false, true, false],
  'explorer.compactFolders': [true, false, true],
  'explorer.fileNesting.expand': [true, false, true],
  'explorer.autoReveal': [true, false, 'focusNoScroll'],
  'explorer.autoRevealExclude': [{ 'node_modules': true }, { 'node_modules': false }, { 'shared.ts': true }],
  'explorer.fileNesting.enabled': [false, true, false],
  'explorer.fileNesting.patterns': [{ 'user.ts': 'user.js' }, { 'shared.ts': 'shared.js' }, { 'shared.ts': 'left.out' }],
  'files.exclude': [{ '.git': true }, { 'shared.hide': true }, { 'shared.hide': false }],
  'explorer.excludeGitIgnore': [false, true, false],
};
const layer = index => Object.fromEntries(Object.entries(values).map(([key, entries]) => [key, entries[index]]));
const defaults = model({ 'explorer.fileNesting.patterns': { 'package.json': 'package-lock.json' } });
const user = model(layer(0));
const project = model(layer(1), WORKSPACE_SCOPES);
const folders = new ResourceMap([[roots[0].uri, model(layer(2), FOLDER_SCOPES)]]);
const config = new Configuration(defaults, model(), model(), user, model(), project,
  folders, model(), new ResourceMap(), workspace, log);
const left = { resource: uri('left/shared.ts') };
const right = { resource: uri('right/shared.ts') };
for (const key of [...windowKeys, ...resourceKeys]) {
  const [userValue, workspaceValue, folderValue] = values[key];
  const workspaceEffective = typeof workspaceValue === 'object'
    ? { ...defaults.getValue(key), ...userValue, ...workspaceValue }
    : workspaceValue;
  const folderEffective = typeof folderValue === 'object'
    ? { ...workspaceEffective, ...folderValue }
    : folderValue;
  assert.deepEqual(config.getValue(key, right), workspaceEffective, key + ' right');
  assert.deepEqual(config.getValue(key, left),
    windowKeys.includes(key) ? workspaceEffective : folderEffective, key + ' left');
}

const files = ['shared.ts', 'left.out', 'shared.js'];
for (const [resource, child] of [[left, 'left.out'], [right, 'shared.js']]) {
  const patterns = config.getValue('explorer.fileNesting.patterns', resource);
  const nester = new ExplorerFileNestingTrie(Object.entries(patterns)
    .map(([parent, children]) => [parent, children.split(',')]));
  assert.deepEqual([...nester.nest(files, 'root').get('shared.ts')], [child]);
}
console.log('parity-cfg-07 Explorer: 11 registered scopes, effective values across two roots, and two nesting groups passed');
