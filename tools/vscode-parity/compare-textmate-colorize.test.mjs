import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';

import { compareColorize, readColorizeCatalog } from './compare-textmate-colorize.mjs';

const catalog = await readColorizeCatalog();
const fixture = JSON.parse(await readFile(new URL(
  '../../app/test/fixtures/parity_lng_02_colors.json', import.meta.url), 'utf8'));
const ini = 'extensions/ini/package.json#/contributes/grammars/0';
const properties = 'extensions/ini/package.json#/contributes/grammars/1';
const collected = Object.values(fixture.cases).filter(sample => sample !== null).length;
const remaining = 89 - collected;

function observed() {
  return {
    sourceRef: fixture.sourceRef,
    platform: 'windows',
    cases: Object.fromEntries(Object.entries(structuredClone(fixture.cases))
      .filter(([, sample]) => sample !== null)),
  };
}

test('enumerates 89 declarations and counts shared source cases independently', () => {
  const report = compareColorize(catalog, fixture, observed());
  assert.deepEqual(report.counts, { passed: collected, failed: 0, 'not-collected': remaining });
  const rows = new Map(report.cases.map(row => [row.id, row]));
  assert.equal(rows.get(ini).sourcePath, rows.get(properties).sourcePath);
  assert.equal(rows.get(ini).scopeName, rows.get(properties).scopeName);
  assert.equal(rows.get(ini).status, 'passed');
  assert.equal(rows.get(properties).status, 'passed');
  assert.deepEqual(report.desktopDevices,
    { windows: 'not-tested', linux: 'not-tested', macos: 'not-tested' });
});

test('reports the first changed token and locates an omitted declaration', () => {
  const actual = observed();
  const [token] = actual.cases[ini].tokens;
  token.scopes.push('bad.scope');
  actual.cases[ini].tokens[1].start += 1;
  delete actual.cases[properties];
  const report = compareColorize(catalog, fixture, actual);
  assert.deepEqual(report.counts, { passed: collected - 2, failed: 2, 'not-collected': remaining });
  const failed = report.cases.filter(row => row.status === 'failed');
  assert.deepEqual(failed.map(row => [row.id, row.sourcePath]), [
    [ini, 'extensions/ini/syntaxes/ini.tmLanguage.json'],
    [properties, 'extensions/ini/syntaxes/ini.tmLanguage.json'],
  ]);
  assert.deepEqual(failed[0].difference, {
    index: 0, start: token.start, field: 'scopes',
    expected: fixture.cases[ini].tokens[0].scopes, actual: token.scopes,
  });
  assert.deepEqual(failed[1].difference, { field: 'Alula declaration' });
  const reference = structuredClone(fixture);
  delete reference.cases[properties];
  const missingReference = compareColorize(catalog, reference, observed()).cases
    .find(row => row.id === properties);
  assert.deepEqual(missingReference.difference, { field: 'reference declaration' });
});
