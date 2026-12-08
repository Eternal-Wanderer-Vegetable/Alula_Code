import assert from 'node:assert/strict';
import { execFileSync, spawnSync } from 'node:child_process';
import { randomUUID } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-cfg-05-policy.mjs <built Code-OSS checkout> [--windows-registry]');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(), pinned);

const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)).href);
const { URI } = await load('base/common/uri.js');
const { ResourceMap } = await load('base/common/map.js');
const { NullLogService } = await load('platform/log/common/log.js');
const { Workspace, WorkspaceFolder } = await load('platform/workspace/common/workspace.js');
const { Configuration, ConfigurationModelParser } =
  await load('platform/configuration/common/configurationModels.js');
const { ConfigurationScope } = await load('platform/configuration/common/configurationRegistry.js');

const fixture = JSON.parse(readFileSync(new URL('./fixtures/cfg-05/policy.json', import.meta.url), 'utf8'));
const evidence = new URL('../../docs/diagnostics/2026-12-07-p07/', import.meta.url);
const readRows = path => readFileSync(new URL(path, evidence), 'utf8').trim().split(/\r?\n/).map(JSON.parse);
const included = new Set(readRows('cfg-01-inventory.ndjson')
  .filter(row => row.decision === 'included').map(row => row.key));
const dart = readFileSync(new URL('../../app/lib/configuration/configuration_policy.dart', import.meta.url), 'utf8');
const registered = Object.fromEntries([...dart.matchAll(/^  '([^']+)': '([^']+)',$/gm)]
  .map(([, key, name]) => [key, name]));
for (const os of ['win32', 'linux']) {
  const policies = Object.fromEntries(readRows('cfg-01-' + os + '.ndjson')
    .filter(row => included.has(row.key) && (row.policy || row.policyReference))
    .map(row => [row.key, row.policy ?? row.policyReference]));
  assert.deepEqual(registered, policies, os);
}
const { key, policyName, languageKey, language, snapshots } = fixture;
assert.equal(registered[key], policyName);
const log = new NullLogService();
const folder = URI.file(resolve('cfg-05-policy-root'));
const workspace = new Workspace('cfg-05-policy', [
  new WorkspaceFolder({ uri: folder, name: 'root', index: 0 }),
], false, URI.file(resolve('cfg-05-policy.code-workspace')), () => false);
const overrides = { resource: URI.joinPath(folder, 'file.md'), overrideIdentifier: language };

function model(settings = {}) {
  const parser = new ConfigurationModelParser('CFG-05 policy fixture', log);
  parser.parseRaw(settings);
  return parser.configurationModel;
}

// The registered managed setting is window-scoped. The language setting's
// injected policy independently verifies the ordering after language overrides.
function scoped(settings, scopes) {
  const { ['[' + language + ']']: overrides, ...ordinary } = settings;
  return {
    ...Object.fromEntries(Object.entries(ordinary).filter(([setting]) => scopes.includes(
      setting === key ? ConfigurationScope.WINDOW : ConfigurationScope.LANGUAGE_OVERRIDABLE))),
    ['[' + language + ']']: { [languageKey]: overrides[languageKey] },
  };
}

const config = new Configuration(
  model(), model(), model(),
  model(scoped(fixture.user, [ConfigurationScope.WINDOW, ConfigurationScope.LANGUAGE_OVERRIDABLE])),
  model(),
  model(scoped(fixture.workspace, [ConfigurationScope.WINDOW, ConfigurationScope.LANGUAGE_OVERRIDABLE])),
  new ResourceMap([[folder, model(scoped(fixture.folder, [ConfigurationScope.LANGUAGE_OVERRIDABLE]))]]),
  model(), new ResourceMap(), log,
);
for (const value of snapshots) {
  config.updatePolicyConfiguration(model(value === null ? {} : { [key]: value, [languageKey]: 12 }));
  const result = config.inspect(key, overrides, workspace);
  assert.equal(result.userValue, fixture.user[key]);
  assert.equal(result.workspaceValue, fixture.workspace[key]);
  assert.equal(result.workspaceFolderValue, undefined);
  assert.equal(result.policyValue, value ?? undefined);
  assert.equal(config.getValue(key, overrides, workspace), value ?? fixture.workspace[key]);
  assert.equal(config.getValue(languageKey, overrides, workspace), value === null ? 8 : 12);
}
console.log('parity-cfg-05-policy: pinned registry (Windows/Linux), precedence, update and removal passed');

if (process.argv.includes('--windows-registry')) {
  assert.equal(process.platform, 'win32');
  const requireReference = createRequire(resolve(reference, 'package.json'));
  const { createWatcher } = requireReference('@vscode/policy-watcher');
  const registryPath = 'Software\\AlulaCodePinnedPolicy-' + randomUUID();
  const registryKey = 'HKCU\\' + registryPath;
  const reg = (...args) => execFileSync('reg.exe', args, { stdio: 'pipe' });
  const readSnapshot = () => new Promise((resolve, reject) => {
    const timeout = setTimeout(() => {
      watcher.dispose();
      reject(new Error('Initial registry snapshot timed out'));
    }, 5000);
    const watcher = createWatcher('CodeOSS', {
      [policyName]: { type: 'string' },
      DictationEnabled: { type: 'boolean' },
    }, values => {
      clearTimeout(timeout);
      watcher.dispose();
      resolve(values);
    }, { registryPath });
  });
  try {
    reg('add', registryKey, '/v', 'DictationEnabled', '/t', 'REG_DWORD', '/d', '0', '/f');
    for (const [type, data, expected] of [
      ['REG_SZ', 'first', 'first'],
      ['REG_SZ', 'second', 'second'],
      ['REG_DWORD', '42', undefined],
      ['REG_SZ', 'restored', 'restored'],
      [null, null, undefined],
    ]) {
      if (type) reg('add', registryKey, '/v', policyName, '/t', type, '/d', data, '/f');
      else reg('delete', registryKey, '/v', policyName, '/f');
      const values = await readSnapshot();
      assert.equal(values[policyName], expected);
      assert.equal(values.DictationEnabled, false);
    }
    console.log('parity-cfg-05-policy: five pinned Windows registry snapshots passed');
  } finally {
    spawnSync('reg.exe', ['delete', registryKey, '/f']);
  }
}
