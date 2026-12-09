import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const checkout = process.argv[2];
assert(checkout, 'Pass a built Code-OSS checkout directory.');
assert.equal(execFileSync('git', ['rev-parse', 'HEAD'], {
  cwd: checkout, encoding: 'utf8',
}).trim(), revision);

globalThis.window = globalThis;
globalThis.document = {};
globalThis.location = { href: 'http://localhost', origin: 'http://localhost' };
globalThis.HTMLElement = class {};
globalThis.customElements = { define() {}, get() {} };

const load = path => import(pathToFileURL(join(resolve(checkout), 'out/vs', path)));
const [
  { KeybindingsEditingService }, { ResolvedKeybindingItem },
  { ContextKeyExpr }, { parse },
] = await Promise.all([
  load('workbench/services/keybinding/common/keybindingEditing.js'),
  load('platform/keybinding/common/resolvedKeybindingItem.js'),
  load('platform/contextkey/common/contextkey.js'),
  load('base/common/json.js'),
]);
const fixture = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-11-keybinding-row-edits.json', import.meta.url,
), 'utf8'));

class TextModel {
  constructor(source) { this.source = source; }
  getOptions() { return { tabSize: 2, insertSpaces: true }; }
  getEOL() { return '\n'; }
  getValue() { return this.source; }
  getPositionAt(offset) {
    const lines = this.source.slice(0, offset).split('\n');
    return { lineNumber: lines.length, column: lines.at(-1).length + 1 };
  }
  offset(line, column) {
    const lines = this.source.split('\n');
    return lines.slice(0, line - 1).reduce((sum, line) => sum + line.length + 1, 0) +
      column - 1;
  }
  getValueInRange(range) {
    return this.source.slice(
      this.offset(range.startLineNumber, range.startColumn),
      this.offset(range.endLineNumber, range.endColumn),
    );
  }
  pushEditOperations(_, [edit]) {
    const { startLineNumber, startColumn, endLineNumber, endColumn } = edit.range;
    const start = this.offset(startLineNumber, startColumn);
    const end = this.offset(endLineNumber, endColumn);
    this.source = this.source.slice(0, start) + (edit.text ?? '') + this.source.slice(end);
  }
}

const keybinding = key => key ? { getUserSettingsLabel: () => key, getDispatchChords: () => [key] } : undefined;
for (const scenario of fixture) {
  const model = new TextModel(JSON.stringify(scenario.source, null, 2));
  let saved = 0;
  let disposed = 0;
  const service = new KeybindingsEditingService(
    { createModelReference: async () => ({
      object: { textEditorModel: model },
      dispose: () => disposed++,
    }) },
    { isDirty: () => false, save: async () => saved++ },
    { exists: async () => true },
    { currentProfile: { keybindingsResource: 'keys.json' } },
  );
  const row = new ResolvedKeybindingItem(
    keybinding(scenario.oldKey),
    scenario.command,
    scenario.userIndex == null ? undefined : scenario.source[scenario.userIndex].args,
    ContextKeyExpr.deserialize(scenario.oldWhen),
    scenario.userIndex == null,
    null, false,
  );
  try {
    switch (scenario.kind) {
      case 'add':
        await service.addKeybinding(row, scenario.newKey, scenario.newWhen);
        break;
      case 'replace':
      case 'condition':
        await service.editKeybinding(row, scenario.newKey ?? scenario.oldKey, scenario.newWhen);
        break;
      case 'remove':
        await service.removeKeybinding(row);
        break;
      case 'reset':
        await service.resetKeybinding(row);
        break;
    }
    assert.deepEqual(parse(model.getValue()), scenario.expected, scenario.name);
    assert.equal(saved, 1, scenario.name);
    assert.equal(disposed, 1, scenario.name);
  } finally {
    service.dispose();
  }
}
console.log('parity-cfg-11: ' + fixture.length + ' keybinding file edits matched Code-OSS ' + revision);
