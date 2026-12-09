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
const imported = module => import(pathToFileURL(join(resolve(reference), 'out/vs', module)));
const [
  { KeybindingIO }, { KeybindingResolver },
  { ResolvedKeybindingItem }, { AbstractKeybindingService },
] = await Promise.all([
  imported('workbench/services/keybinding/common/keybindingIO.js'),
  imported('platform/keybinding/common/keybindingResolver.js'),
  imported('platform/keybinding/common/resolvedKeybindingItem.js'),
  imported('platform/keybinding/common/abstractKeybindingService.js'),
]);
const fixture = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-10-removal-rules.json', import.meta.url,
), 'utf8'));
const catalog = JSON.parse(readFileSync(new URL(
  '../../app/assets/default_keybindings/windows.json', import.meta.url,
), 'utf8'));
const commands = new Set([
  'workbench.action.quickOpen', 'workbench.action.gotoSymbol',
  'editor.action.trimTrailingWhitespace', 'saveAll',
]);
function item(row, isDefault) {
  const { keybinding, command, when, commandArgs } = KeybindingIO.readUserKeybindingItem(row);
  return new ResolvedKeybindingItem(
    keybinding ? { getDispatchChords: () => row.key.split(' ') } : undefined,
    command, commandArgs, when, isDefault, null, false,
  );
}
const defaults = catalog.bindings.filter(row => commands.has(row.command)).map(row =>
  item(row.command === 'saveAll' ? { ...row, command: 'workbench.action.files.saveAll' } : row, true),
);

function keypress(key) {
  return {
    getLabel: () => key,
    getUserSettingsLabel: () => key,
    hasMultipleChords: () => false,
    getDispatchChords: () => [key],
  };
}

let total = 0;
for (const { label, rules, checks } of fixture) {
  const resolver = new KeybindingResolver(defaults, rules.map(rule => item(rule, false)), () => {});
  for (const [key, command, args, values = {}, isDefault] of checks) {
    const context = { getValue: name => ({ editorTextFocus: true, ...values })[name] };
    const keys = key.split(' ');
    const prefix = [];
    let selected;
    for (const stroke of keys) {
      selected = resolver.resolve(context, prefix, stroke);
      if (selected.kind === 1) prefix.push(stroke);
    }
    assert.equal(selected.commandId ?? null, command, label + ' ' + key);
    assert.deepEqual(selected.commandArgs ?? null, args, label + ' ' + key);
    if (isDefault) {
      assert.ok(resolver.getKeybindings().some(binding =>
        binding.isDefault && binding.command === command && binding.chords.join(' ') === key
      ), label + ' retains ' + key);
    }

    const calls = [];
    const dispatcher = new class extends AbstractKeybindingService {
      _getResolver() { return resolver; }
      _documentHasFocus() { return true; }
    }(
      { getContext: () => context },
      { executeCommand: async (id, payload) => { calls.push([id, payload ?? null]); } },
      { publicLog2() {} },
      { status: () => ({ close() {} }) },
      { trace() {} },
    );
    try {
      const handled = keys.map(stroke => dispatcher._doDispatch(keypress(stroke), undefined, false));
      assert.deepEqual(calls, command ? [[command, args]] : [], label + ' dispatch');
      if (command === '') assert.equal(handled.at(-1), keys.length > 1, label + ' empty dispatch');
    } finally {
      dispatcher.dispose();
    }
    total++;
  }
}
process.stdout.write('parity-cfg-10: ' + total + '/' + total +
  ' removal and dispatch checks matched Code-OSS ' + revision + '\n');
