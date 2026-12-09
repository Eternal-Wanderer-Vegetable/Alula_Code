import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const [checkout, mode = '--desktop'] = process.argv.slice(2);
assert(checkout && ['--desktop', '--web'].includes(mode),
  'Usage: node tools/vscode-parity/parity-cfg-07-setting-activation.mjs <built Code OSS checkout> [--desktop|--web]');
const reference = resolve(checkout);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);

const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)).href);
const hostProcess = globalThis.process;
const emulateWeb = mode === '--web';
let platform;
try {
  // Import once so the compiled contribution takes the requested platform branch.
  if (emulateWeb) globalThis.process = undefined;
  platform = await load('base/common/platform.js');
} finally {
  globalThis.process = hostProcess;
}
assert.equal(platform.isNative, !emulateWeb);

const { Event } = await load('base/common/event.js');
const { TestConfigurationService } =
  await load('platform/configuration/test/common/testConfigurationService.js');
const { getTitleBarStyle } = await load('platform/window/common/window.js');
const { SettingsChangeRelauncher } =
  await load('workbench/contrib/relauncher/browser/relauncher.contribution.js');

const settings = {
  window: { titleBarStyle: 'custom' },
  explorer: { compactFolders: true },
  workbench: { enableExperiments: true },
};
const configuration = new TestConfigurationService(settings);
let prompts = 0;
let restarts = 0;
let confirm = false;
const relauncher = new SettingsChangeRelauncher(
  { hasFocus: true, restart: () => restarts++ },
  configuration,
  { status: 'idle' },
  { isEnabled: () => true },
  { onDidTurnOnSync: Event.None },
  { nameLong: 'Code OSS' },
  { confirm: async options => {
    prompts++;
    assert.match(options.message, emulateWeb ? /requires a reload/ : /requires a restart/);
    return { confirmed: confirm };
  } },
);

async function change(key) {
  configuration.onDidChangeConfigurationEmitter.fire({
    source: 2, // ConfigurationTarget.USER
    affectsConfiguration: name => name === key,
  });
  await Promise.resolve();
}

try {
  if (emulateWeb) {
    settings.workbench.enableExperiments = false;
    await change('workbench.enableExperiments');
    assert.deepEqual([prompts, restarts], [1, 0]);
    console.log('parity-cfg-07 Code OSS web branch: reload prompt, cancellation keeps the session');
  } else {
    const applied = getTitleBarStyle(configuration);
    assert.equal(applied, 'custom');
    settings.explorer.compactFolders = false;
    await change('explorer.compactFolders');
    assert.equal(configuration.getValue('explorer.compactFolders'), false);
    assert.equal(prompts, 0);
    console.log('parity-cfg-07 Code OSS desktop: compact folders changed without a restart prompt');

    settings.window.titleBarStyle = 'native';
    await change('window.titleBarStyle');
    await change('window.titleBarStyle');
    assert.equal(applied, 'custom');
    assert.equal(getTitleBarStyle(configuration), 'native');
    assert.deepEqual([prompts, restarts], [1, 0]);
    console.log('parity-cfg-07 Code OSS desktop: duplicate event and cancel produce one prompt and zero restarts');

    confirm = true;
    settings.window.titleBarStyle = 'custom';
    await change('window.titleBarStyle');
    assert.deepEqual([prompts, restarts], [2, 1]);
    console.log('parity-cfg-07 Code OSS desktop: confirm calls the host restart once');
  }
} finally {
  relauncher.dispose();
}
