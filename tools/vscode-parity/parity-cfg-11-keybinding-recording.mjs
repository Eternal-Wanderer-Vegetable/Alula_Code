import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { runInNewContext } from 'node:vm';

const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const checkout = process.argv[2];
assert(checkout, 'Pass a built Code-OSS checkout directory.');
assert.equal(execFileSync('git', ['rev-parse', 'HEAD'], {
  cwd: checkout, encoding: 'utf8',
}).trim(), revision);

const service = 'workbench/services/keybinding';
const load = path => import(pathToFileURL(resolve(checkout, 'out/vs', path)));
const { WindowsKeyboardMapper } = await load(service + '/common/windowsKeyboardMapper.js');
const { KeyCodeUtils } = await load('base/common/keyCodes.js');

for (const [locale, key] of [['en_us', 'Y'], ['de_ch', 'Z']]) {
  let mapping;
  const fixture = join(checkout, 'src/vs', service, 'test/node', 'win_' + locale + '.js');
  runInNewContext(readFileSync(fixture, 'utf8'), { define(data) { mapping = data; } });
  const mapper = new WindowsKeyboardMapper(locale === 'en_us', mapping, false);
  const event = (code, control = false, shift = false) => mapper.resolveKeyboardEvent({
    code, keyCode: KeyCodeUtils.fromUserSettings(mapping[code].value || code),
    ctrlKey: control, shiftKey: shift, altKey: false, metaKey: false, altGraphKey: false,
  });
  const stroke = event('KeyY', true, true);
  const pair = [event('KeyK', true), event('KeyX', true)];
  assert.equal(stroke.getLabel(), 'Ctrl+Shift+' + key);
  assert.equal(stroke.getUserSettingsLabel(), 'ctrl+shift+' + key.toLowerCase());
  assert.equal(event('F9').getUserSettingsLabel(), 'f9');
  assert.equal(pair.map(stroke => stroke.getUserSettingsLabel()).join(' '), 'ctrl+k ctrl+x');
  console.log(locale + ' | KeyY | ' + stroke.getLabel() + ' | ' + stroke.getUserSettingsLabel());
}
console.log('parity-cfg-11: 8 recording checks matched Code-OSS ' + revision);
