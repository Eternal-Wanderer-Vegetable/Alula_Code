import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { runInNewContext } from 'node:vm';

const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const checkout = process.argv[2];
assert(checkout, 'Usage: node parity-cfg-08-keyboard-layout.mjs <built Code-OSS checkout>');
assert.equal(execFileSync('git', ['rev-parse', 'HEAD'], {
  cwd: checkout, encoding: 'utf8',
}).trim(), revision);

const service = 'workbench/services/keybinding';
const load = path => import(pathToFileURL(resolve(checkout, 'out/vs', path)).href);
const { WindowsKeyboardMapper } = await load(service + '/common/windowsKeyboardMapper.js');
const { MacLinuxKeyboardMapper } = await load(service + '/common/macLinuxKeyboardMapper.js');
const { KeybindingParser } = await load('base/common/keybindingParser.js');
const { KeyCodeUtils } = await load('base/common/keyCodes.js');

for (const platform of ['win', 'linux']) {
  for (const locale of ['en_us', 'de_ch']) {
    const name = platform + '_' + locale;
    const us = locale === 'en_us';
    const fixture = join(checkout, 'src/vs', service, 'test/node', name + '.js');
    let mapping;
    runInNewContext(readFileSync(fixture, 'utf8'), {
      define(data) { mapping = data; },
    });
    const mapper = platform === 'win'
      ? new WindowsKeyboardMapper(us, mapping, false)
      : new MacLinuxKeyboardMapper(us, mapping, false, 3);
    function binding(spec) {
      const resolved = mapper.resolveKeybinding(KeybindingParser.parseKeybinding(spec));
      assert.equal(resolved.length, 1);
      return resolved[0];
    }
    function event(code) {
      return mapper.resolveKeyboardEvent({
        code,
        keyCode: KeyCodeUtils.fromUserSettings(mapping[code].value),
        ctrlKey: true,
        shiftKey: true,
        altKey: false,
        metaKey: false,
        altGraphKey: false,
      });
    }
    const physical = binding('ctrl+shift+[KeyY]');
    const logical = binding('ctrl+shift+y');
    const mixed = binding('ctrl+shift+[KeyY] [KeyX]');
    assert.equal(physical.getLabel(), us ? 'Ctrl+Shift+Y' : 'Ctrl+Shift+Z');
    assert.equal(logical.getLabel(), 'Ctrl+Shift+Y');
    assert.equal(mixed.getLabel(), physical.getLabel() + ' X');
    assert.deepEqual(physical.getDispatchChords(), event('KeyY').getDispatchChords());
    assert.deepEqual(logical.getDispatchChords(), event(us ? 'KeyY' : 'KeyZ').getDispatchChords());
    console.log([name, physical.getLabel(), logical.getLabel(), mixed.getLabel()].join(' | '));
  }
}
