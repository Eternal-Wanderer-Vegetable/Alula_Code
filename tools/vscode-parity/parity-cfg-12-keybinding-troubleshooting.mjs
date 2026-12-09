import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const checkout = process.argv[2];
assert(checkout, 'Pass a built Code-OSS checkout directory.');
const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), revision);

const load = path => import(pathToFileURL(join(resolve(checkout), 'out/vs/platform', path)));
const [
  { KeybindingResolver }, { ResolvedKeybindingItem }, { ContextKeyExpr },
] = await Promise.all([
  load('keybinding/common/keybindingResolver.js'),
  load('keybinding/common/resolvedKeybindingItem.js'),
  load('contextkey/common/contextkey.js'),
]);

const service = readFileSync(join(checkout,
  'src/vs/workbench/services/keybinding/browser/keybindingService.ts'), 'utf8');
assert.match(service, /Received {2}keydown event.*printKeyboardEvent\(e\)/);
assert.match(service, /Converted keydown event.*printStandardKeyboardEvent\(keyEvent\)/);
const contribution = readFileSync(join(checkout,
  'src/vs/workbench/contrib/keybindings/browser/keybindings.contribution.ts'), 'utf8');
assert.match(contribution, /workbench\.action\.toggleKeybindingsLog/);

function rule(keys, command, when) {
  return new ResolvedKeybindingItem(
    { getDispatchChords: () => keys }, command, undefined,
    ContextKeyExpr.deserialize(when), false, null, false,
  );
}

const lines = [];
const resolver = new KeybindingResolver([], [
  rule(['ctrl+shift+z'], 'fixture.hit', 'editorTextFocus'),
  rule(['f10'], 'fixture.guard', 'fixtureFlag'),
  rule(['ctrl+k', 'f9'], 'fixture.chord', 'editorTextFocus'),
  rule(['ctrl+k', 'f8'], 'fixture.other', 'editorTextFocus'),
], line => lines.push(line));

const editor = { editorTextFocus: true };
const cases = [
  ['hit', editor, [], 'ctrl+shift+z', /1 keybinding entries, matched fixture\.hit.*source: user/, 'fixture.hit'],
  ['miss', editor, [], 'q', /No keybinding entries\./, undefined],
  ['false when', editor, [], 'f10', /1 keybinding entries, no when clauses matched/, undefined],
  ['shared prefix', editor, [], 'ctrl+k', /2 keybinding entries, awaiting 1 more chord/, undefined],
  ['completed chord', editor, ['ctrl+k'], 'f9', /1 keybinding entries, matched fixture\.chord/, 'fixture.chord'],
  ['focus changed', {}, [], 'ctrl+shift+z', /1 keybinding entries, no when clauses matched/, undefined],
];
for (const [label, values, previous, key, evidence, command] of cases) {
  lines.length = 0;
  const result = resolver.resolve({ getValue: name => values[name] }, previous, key);
  assert.match(lines[0], /^\| Resolving /, label);
  assert.match(lines.at(-1), evidence, label);
  assert.equal(result.commandId, command, label);
}
process.stdout.write(`parity-cfg-12: ${cases.length}/${cases.length} Code-OSS resolver log cases (${revision})\n`);
