import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const reference = process.argv[2];
if (!reference) {
  throw new Error('Usage: node tools/vscode-parity/parity-cfg-09-context-keys.mjs <built Code-OSS checkout>');
}
const pin = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), pin);
const modulePath = join(resolve(reference), 'out/vs/platform/contextkey/common/contextkey.js');
const { ContextKeyExpr, validateWhenClauses } = await import(pathToFileURL(modulePath));
const fixtures = JSON.parse(readFileSync(new URL(
  '../../app/test/fixtures/parity-cfg-09-context-keys.json',
  import.meta.url,
), 'utf8'));
let verified = 0;
for (const { label, when, values, result, platform } of fixtures) {
  if (platform === 'windows' && process.platform !== 'win32') continue;
  const expression = ContextKeyExpr.deserialize(when);
  const actual = expression?.evaluate({ getValue: key => values[key] }) ?? null;
  assert.equal(actual, result, label);
  if (result === null) assert.ok(validateWhenClauses([when])[0].length, label);
  verified++;
}
process.stdout.write('parity-cfg-09: ' + verified + '/' + fixtures.length +
  ' cases matched Code-OSS ' + pin + ' (' + process.platform + ')\n');
