import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const reference = process.argv[2];
if (!reference) throw new Error('Pass the built Code-OSS checkout directory.');
const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), revision);

// Only the model runs in Node. Its imports need these DOM globals.
globalThis.window = globalThis;
globalThis.document = {};
globalThis.location = { href: 'http://localhost', origin: 'http://localhost' };
globalThis.HTMLElement = class {};
globalThis.customElements = { define() {}, get() {} };

const imported = module => import(pathToFileURL(join(resolve(reference), 'out/vs', module)));
const [
  { CommandsRegistry }, { KeybindingIO }, { ResolvedKeybindingItem },
  { KeybindingResolver }, { KeybindingsEditorModel }, { USLayoutResolvedKeybinding },
] = await Promise.all([
  imported('platform/commands/common/commands.js'),
  imported('workbench/services/keybinding/common/keybindingIO.js'),
  imported('platform/keybinding/common/resolvedKeybindingItem.js'),
  imported('platform/keybinding/common/keybindingResolver.js'),
  imported('workbench/services/preferences/browser/keybindingsEditorModel.js'),
  imported('platform/keybinding/common/usLayoutResolvedKeybinding.js'),
]);
const fixture = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-11-keybindings-search.json', import.meta.url,
), 'utf8'));
const catalog = JSON.parse(readFileSync(new URL(
  '../../app/assets/default_keybindings/windows.json', import.meta.url,
), 'utf8'));
const labels = new Map(fixture.commands);
const registrations = fixture.commands.map(([id]) => CommandsRegistry.registerCommand(id, () => {}));

function resolved(row, isDefault) {
  const { keybinding, command, when, commandArgs } = KeybindingIO.readUserKeybindingItem(row);
  const [key] = USLayoutResolvedKeybinding.resolveKeybinding(keybinding, 1);
  assert.ok(key, row.key);
  return new ResolvedKeybindingItem(key, command, commandArgs, when, isDefault, null, false);
}
const defaults = catalog.bindings.filter(row => labels.has(row.command)).map(row => resolved(row, true));
const overrides = fixture.overrides.map(row => resolved(row, false));
const resolver = new KeybindingResolver(defaults, overrides, () => {});
const model = new KeybindingsEditorModel(1, {
  getKeybindings: () => resolver.getKeybindings(),
  getDefaultKeybindings: () => defaults,
}, { extensions: [] });
const ids = entries => [...new Set(entries.map(({ keybindingItem }) => keybindingItem.command)
  .filter(command => labels.has(command)))];
try {
  await model.resolve(labels);
  for (const [query, expected] of fixture.queries) {
    assert.deepEqual(ids(model.fetch(query)), expected, query);
  }
  const synthetic = model.fetch('@command:fixture.saveEditor +when:filesExplorerFocus')[0].keybindingItem;
  assert.equal(synthetic.when, 'filesExplorerFocus');
  assert.equal(synthetic.keybinding, undefined);
  // The upstream table returns registry order here. Its resolver walks the
  // candidates in reverse, and the toolbar describes highest precedence first.
  assert.deepEqual(ids(model.fetch('"f4"', true)).reverse(), fixture.precedence);
  for (const [focus, command] of [
    ['editorTextFocus', 'fixture.saveEditor'],
    ['filesExplorerFocus', 'fixture.saveExplorer'],
    ['hasSearchResult', 'search.action.focusNextSearchResult'],
    ['referenceSearchVisible', 'goToNextReference'],
  ]) {
    assert.equal(resolver.resolve({ getValue: name => name === focus }, [], 'F4').commandId, command, focus);
  }
  process.stdout.write('parity-cfg-11: ' + (fixture.queries.length + 6) +
    ' query, precedence, and dispatch checks matched Code-OSS ' + revision + '\n');
} finally {
  model.dispose();
  for (const registration of registrations) registration.dispose();
}
