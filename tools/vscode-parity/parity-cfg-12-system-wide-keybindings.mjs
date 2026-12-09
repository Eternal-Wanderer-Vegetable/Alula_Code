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
  { WindowsKeyboardMapper }, { KeybindingIO }, { ResolvedKeybindingItem },
  { ContextKeyExpr }, { selectSystemWideKeybindings },
] = await Promise.all([
  load('workbench/services/keybinding/common/windowsKeyboardMapper.js'),
  load('workbench/services/keybinding/common/keybindingIO.js'),
  load('platform/keybinding/common/resolvedKeybindingItem.js'),
  load('platform/contextkey/common/contextkey.js'),
  load('workbench/contrib/keybindings/electron-browser/systemWideKeybindings.js'),
]);

const fixture = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-12-system-wide.json', import.meta.url,
), 'utf8'));
let mapping;
const mappingPath = resolve(checkout,
  'src/vs/workbench/services/keybinding/test/node/win_en_us.js');
runInNewContext(readFileSync(mappingPath, 'utf8'), { define(data) { mapping = data; } });
const mapper = new WindowsKeyboardMapper(true, mapping, false);
function resolved(rule, isDefault = false) {
  const parsed = KeybindingIO.readUserKeybindingItem(rule);
  const keys = parsed.keybinding ? mapper.resolveKeybinding(parsed.keybinding)[0] : undefined;
  const command = parsed.command?.startsWith('-') ? null : parsed.command;
  return new ResolvedKeybindingItem(
    keys, command, parsed.commandArgs, ContextKeyExpr.deserialize(rule.when),
    isDefault, null, false, parsed.systemWide,
  );
}

const { candidates, unsupported, duplicates } = selectSystemWideKeybindings([
  resolved(fixture.default, true), ...fixture.user.map(rule => resolved(rule)),
]);
// The fixed Windows mapper still emits a label for a single modifier. The
// desktop specification excludes it at the native registration boundary.
const modifier = candidates.find(entry => entry.commandId === 'fixture.modifier');
assert(modifier?.accelerator, 'Windows produces a modifier label');
assert.deepEqual(candidates.filter(entry => entry !== modifier).map(({ commandId, args, hasWhen }) => ({
  command: commandId, args, hasWhen,
})), fixture.expected);
assert.deepEqual(duplicates.map(entry => entry.commandId), ['fixture.duplicate']);
assert.deepEqual(unsupported.map(entry => entry.commandId), ['fixture.chord']);
console.log(`parity-cfg-12: Code-OSS Windows selection and args matched ${revision}; bare modifier label: ${modifier.accelerator}`);
