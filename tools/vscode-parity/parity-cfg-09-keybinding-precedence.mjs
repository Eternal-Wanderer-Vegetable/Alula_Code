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
const imported = module => import(pathToFileURL(join(resolve(reference), 'out/vs/platform', module)));
const [{ KeybindingResolver }, { ResolvedKeybindingItem }, { ContextKeyExpr }] = await Promise.all([
  imported('keybinding/common/keybindingResolver.js'),
  imported('keybinding/common/resolvedKeybindingItem.js'),
  imported('contextkey/common/contextkey.js'),
]);
const load = path => JSON.parse(readFileSync(new URL(path, import.meta.url), 'utf8'));
const { cases, groups } = load('../../app/test/fixtures/parity-cfg-09-priority.json');
const catalog = load('../../app/assets/default_keybindings/windows.json');
assert.equal(catalog.revision, revision);
function rule(row, isDefault) {
  return new ResolvedKeybindingItem(
    { getDispatchChords: () => [row.key] },
    row.command, row.args, ContextKeyExpr.deserialize(row.when),
    isDefault, row.source === 'core' ? null : row.source, false,
  );
}
const resolvers = new Map(Object.entries(groups).map(([name, group]) => {
  const defaults = catalog.bindings.filter(row =>
    row.key === group.key && group.defaults.includes(row.command));
  assert.equal(defaults.length, group.defaults.length, name);
  const user = group.user.concat(Array.from({ length: group.generatedUserRules ?? 0 },
    (_, index) => ({ key: group.key, command: 'fixture.tag' + index, when: 'tag' + index })));
  return [name, new KeybindingResolver(
    defaults.map(row => rule(row, true)), user.map(row => rule(row, false)), () => {},
  )];
}));
for (const { label, group, values, command } of cases) {
  const context = {
    ...values,
    editorTextFocus: values.editor,
    isMergeEditor: values.merge,
    referenceSearchVisible: values.peek,
    hasSearchResult: values.results,
  };
  const result = resolvers.get(group).resolve({ getValue: key => context[key] }, [], groups[group].key);
  assert.equal(result.commandId, command, label);
}
process.stdout.write('parity-cfg-09: ' + cases.length + '/' + cases.length +
  ' priority cases matched Code-OSS ' + revision + '\n');
