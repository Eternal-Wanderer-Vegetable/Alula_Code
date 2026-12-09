import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { runInNewContext } from 'node:vm';

const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const checkout = process.argv[2];
assert(checkout, 'Pass a built Code-OSS checkout directory.');
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), revision);
const load = path => import(pathToFileURL(resolve(checkout, 'out/vs', path)));
const [
  { WindowsKeyboardMapper }, { MacLinuxKeyboardMapper }, { OperatingSystem },
  { KeybindingIO }, { ResolvedKeybindingItem },
  { ContextKeyExpr }, { selectSystemWideKeybindings },
] = await Promise.all([
  load('workbench/services/keybinding/common/windowsKeyboardMapper.js'),
  load('workbench/services/keybinding/common/macLinuxKeyboardMapper.js'),
  load('base/common/platform.js'),
  load('workbench/services/keybinding/common/keybindingIO.js'),
  load('platform/keybinding/common/resolvedKeybindingItem.js'),
  load('platform/contextkey/common/contextkey.js'),
  load('workbench/contrib/keybindings/electron-browser/systemWideKeybindings.js'),
]);

const fixture = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-12-system-wide.json', import.meta.url,
), 'utf8'));
function mapping(platform) {
  let loaded;
  const path = resolve(checkout,
    'src/vs/workbench/services/keybinding/test/node', platform + '_en_us.js');
  runInNewContext(readFileSync(path, 'utf8'), { define(data) { loaded = data; } });
  return loaded;
}
function resolved(mapper, rule, isDefault = false) {
  const parsed = KeybindingIO.readUserKeybindingItem(rule);
  const keys = parsed.keybinding ? mapper.resolveKeybinding(parsed.keybinding)[0] : undefined;
  const command = parsed.command?.startsWith('-') ? null : parsed.command;
  return new ResolvedKeybindingItem(
    keys, command, parsed.commandArgs, ContextKeyExpr.deserialize(rule.when),
    isDefault, null, false, parsed.systemWide,
  );
}

for (const [platform, mapper] of [
  ['Windows', new WindowsKeyboardMapper(true, mapping('win'), false)],
  ['Linux', new MacLinuxKeyboardMapper(true, mapping('linux'), false, OperatingSystem.Linux)],
  ['macOS', new MacLinuxKeyboardMapper(true, mapping('mac'), false, OperatingSystem.Macintosh)],
]) {
  const { candidates, unsupported, duplicates } = selectSystemWideKeybindings([
    resolved(mapper, fixture.default, true), ...fixture.user.map(rule => resolved(mapper, rule)),
  ]);
  // A mapper can emit a label for a single modifier. The desktop
  // specification excludes it at the native registration boundary.
  const modifier = candidates.find(entry => entry.commandId === 'fixture.modifier');
  assert.deepEqual(candidates.filter(entry => entry !== modifier).map(({ commandId, args, hasWhen }) => ({
    command: commandId, args, hasWhen,
  })), fixture.expected);
  assert.deepEqual(duplicates.map(entry => entry.commandId), ['fixture.duplicate']);
  assert(unsupported.some(entry => entry.commandId === 'fixture.chord'));
  console.log(`parity-cfg-12: Code-OSS ${platform} selection and args matched ${revision}; bare modifier label: ${modifier?.accelerator ?? 'none'}`);
}
