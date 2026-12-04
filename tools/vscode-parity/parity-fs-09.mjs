import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { runInNewContext } from 'node:vm';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Pass the checkout root of the compiled Code-OSS reference');
const checkout = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pinned);

const compiled = readFileSync(join(checkout, 'out', 'vs', 'platform', 'windows',
  'electron-main', 'windowsMainService.js'), 'utf8');
const start = compiled.indexOf('\n  shouldOpenNewWindow(openConfig) {');
const end = compiled.indexOf('\n  async openExtensionDevelopmentHostWindow(', start);
assert(start >= 0 && end > start, 'Missing compiled WindowsMainService policy');
const policy = compiled.slice(start, end);
const OpenContext = { DIALOG: 'dialog', API: 'api', MENU: 'menu', DOCK: 'dock' };
let checked = 0;

for (const platform of ['win32', 'linux', 'darwin']) {
  // Execute the actual pinned method with the platform constant and the
  // settings service it reads. Keep Electron window creation outside this probe.
  const shouldOpen = runInNewContext('({' + policy + '}).shouldOpenNewWindow', {
    OpenContext,
    isMacintosh: platform === 'darwin',
  });
  for (const context of [OpenContext.DIALOG, OpenContext.API]) {
    for (const [setting, forceNewWindow, forceReuseWindow] of [
      [undefined, false, false],
      ['off', false, false],
      ['on', false, false],
      ['default', false, false],
      ['off', true, false],
      ['on', false, true],
      ['on', true, true],
    ]) {
      const observed = shouldOpen.call({
        configurationService: {
          getValue: () => ({
            openFoldersInNewWindow: setting,
            openFilesInNewWindow: setting,
          }),
        },
      }, { context, cli: {}, forceNewWindow, forceReuseWindow });
      const newFolder = !forceReuseWindow && (forceNewWindow || setting === 'on');
      const newFile = newFolder || (!forceReuseWindow && setting === 'default' &&
        context === OpenContext.API && platform !== 'darwin');
      assert.equal(observed.openFolderInNewWindow, newFolder,
        JSON.stringify({ platform, context, setting, forceNewWindow, forceReuseWindow, kind: 'folder' }));
      assert.equal(observed.openFilesInNewWindow, newFile,
        JSON.stringify({ platform, context, setting, forceNewWindow, forceReuseWindow, kind: 'file' }));
      checked += 2;
    }
  }
}
console.log('PASS parity-fs-09', pinned, process.platform, checked, 'route decisions');
