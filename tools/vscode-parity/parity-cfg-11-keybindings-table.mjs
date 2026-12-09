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

// Node only drives the model. These globals satisfy its DOM module imports.
globalThis.window = globalThis;
globalThis.document = {};
globalThis.location = { href: 'http://localhost', origin: 'http://localhost' };
globalThis.HTMLElement = class {};
globalThis.customElements = { define() {}, get() {} };

const imported = module => import(pathToFileURL(join(resolve(reference), 'out/vs', module)));
const [
  { CommandsRegistry }, { KeybindingIO }, { ResolvedKeybindingItem },
  { KeybindingResolver }, { KeybindingsEditorModel },
] = await Promise.all([
  imported('platform/commands/common/commands.js'),
  imported('workbench/services/keybinding/common/keybindingIO.js'),
  imported('platform/keybinding/common/resolvedKeybindingItem.js'),
  imported('platform/keybinding/common/keybindingResolver.js'),
  imported('workbench/services/preferences/browser/keybindingsEditorModel.js'),
]);
const fixture = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-11-keybindings-table.json', import.meta.url,
), 'utf8'));
const catalog = JSON.parse(readFileSync(new URL(
  '../../app/assets/default_keybindings/windows.json', import.meta.url,
), 'utf8'));
const labels = new Map(fixture.commands.map(
  row => [row.id, row.category + ': ' + row.title],
));
const registrations = fixture.commands.map(
  row => CommandsRegistry.registerCommand(row.id, () => {}),
);
function resolved(row, isDefault) {
  const { keybinding, command, when, commandArgs } = KeybindingIO.readUserKeybindingItem(row);
  return new ResolvedKeybindingItem(
    keybinding ? {
      getDispatchChords: () => row.key.split(' '),
      getAriaLabel: () => row.key,
      getLabel: () => row.key,
    } : undefined,
    command, commandArgs, when, isDefault, null, false,
  );
}
const defaults = catalog.bindings.filter(row => labels.has(row.command)).map(
  row => resolved(row, true),
);
const rules = fixture.rules.map(row => resolved(row, false));
const model = new KeybindingsEditorModel(1, {
  getKeybindings: () => KeybindingResolver.handleRemovals([...defaults, ...rules]),
  getDefaultKeybindings: () => defaults,
}, { extensions: [] });
try {
  await model.resolve(labels);
  const rows = model.fetch('').map(entry => entry.keybindingItem).filter(row =>
    labels.has(row.command) || row.command === 'fixture.unknown',
  ).map(row => [
    row.command, row.commandLabel, row.keybinding?.getLabel() ?? null,
    row.when || null, row.source === 'User',
  ]);
  assert.deepEqual(rows, fixture.rows);
  process.stdout.write('parity-cfg-11: ' + rows.length + '/' + rows.length +
    ' rows matched Code-OSS ' + revision + '\n');
} finally {
  model.dispose();
  for (const registration of registrations) registration.dispose();
}
