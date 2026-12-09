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
const [{ parse }, { KeybindingIO }] = await Promise.all([
  imported('base/common/json.js'),
  imported('workbench/services/keybinding/common/keybindingIO.js'),
]);
const fixtures = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-10-keybindings-jsonc.json', import.meta.url,
), 'utf8'));

for (const { label, source, matches, expectedArgs } of fixtures) {
  const parsed = source === null ? undefined : parse(source);
  const read = Array.isArray(parsed) ? parsed.filter(
    row => row && typeof row === 'object',
  ).map(row => KeybindingIO.readUserKeybindingItem(row)) : [];
  const effective = read.filter(
    row => row.command === 'fixture.action' && row.keybinding,
  );
  assert.deepEqual(effective.map(row => row._sourceKey), matches, label);
  if (expectedArgs !== undefined) {
    assert.deepEqual(effective[0].commandArgs, expectedArgs, label);
  }
}
process.stdout.write('parity-cfg-10: ' + fixtures.length + '/' + fixtures.length +
  ' file inputs matched Code-OSS ' + revision + '\n');
