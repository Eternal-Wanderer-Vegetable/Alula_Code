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
const fixture = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-09-chord-sequences.json', import.meta.url,
), 'utf8'));
const rules = fixture.rules.map(row => new ResolvedKeybindingItem(
  { getDispatchChords: () => row.key.split(' ') },
  row.command, row.args, ContextKeyExpr.deserialize(row.when), false, null, false,
));
const resolver = new KeybindingResolver([], rules, () => {});
for (const { label, keys, values, results } of fixture.cases) {
  const pressed = [];
  const actual = keys.map(key => {
    const result = resolver.resolve({ getValue: name => values[name] }, pressed, key);
    switch (result.kind) {
      case 0: return null;
      case 1: pressed.push(key); return 'wait';
      case 2: return result.commandId;
      default: throw new Error('Unexpected resolver result');
    }
  });
  assert.deepEqual(actual, results, label);
}
process.stdout.write('parity-cfg-09: ' + fixture.cases.length + '/' + fixture.cases.length +
  ' chord cases matched Code-OSS ' + revision + '\n');

// Exercise the pinned dispatch lifecycle with a fixed clock. The app releases
// the chord immediately on window blur and after a five-second one-shot timer.
const { AbstractKeybindingService } = await imported('keybinding/common/abstractKeybindingService.js');
const { mock } = await import('node:test');
const statuses = [];
const invoked = [];
let focused = true;
class ReferenceDispatcher extends AbstractKeybindingService {
  _getResolver() { return resolver; }
  _documentHasFocus() { return focused; }
}
const dispatcher = new ReferenceDispatcher(
  { getContext: () => ({ getValue: key => key === 'mode' ? 'three' : undefined }) },
  { executeCommand: async id => { invoked.push(id); } },
  { publicLog2() {} },
  { status: message => {
    statuses.push(message);
    return { close() {} };
  } },
  { trace() {} },
);
const dispatch = key => dispatcher._doDispatch({
  getLabel: () => key.toUpperCase(),
  getUserSettingsLabel: () => key,
  hasMultipleChords: () => false,
  getDispatchChords: () => [key],
}, undefined, false);

mock.timers.enable({ apis: ['setInterval', 'Date'], now: Date.now() });
try {
  assert.equal(dispatch('f7'), true);
  assert.match(statuses.at(-1), /Waiting for second key/);
  mock.timers.tick(4000);
  assert.equal(dispatch('f8'), true);
  assert.match(statuses.at(-1), /Waiting for next key/);
  mock.timers.tick(2000);
  assert.equal(dispatcher.inChordMode, true);
  assert.equal(dispatch('f9'), true);
  assert.deepEqual(invoked, ['fixture.three']);
  assert.equal(dispatcher.inChordMode, false);

  for (const invalid of ['f10', 'escape']) {
    assert.equal(dispatch('f7'), true);
    assert.equal(dispatch(invalid), true);
    assert.equal(dispatcher.inChordMode, false);
    assert.match(statuses.at(-1), /is not a command/);
  }
  assert.equal(dispatch('f7'), true);
  focused = false;
  mock.timers.tick(500);
  assert.equal(dispatcher.inChordMode, false);

  focused = true;
  assert.equal(dispatch('f7'), true);
  mock.timers.tick(6000);
  assert.equal(dispatcher.inChordMode, false);
  assert.equal(dispatch('f8'), false);
  assert.deepEqual(invoked, ['fixture.three']);
} finally {
  dispatcher.dispose();
  mock.timers.reset();
}
process.stdout.write('parity-cfg-09: pinned wait, wrong key, Escape, blur and timeout checks passed\n');
