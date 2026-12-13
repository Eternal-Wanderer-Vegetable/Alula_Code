import assert from 'node:assert/strict';
import { readFile, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { isDeepStrictEqual } from 'node:util';

export const caseId = ({ manifestPath, declarationIndex }) =>
  `${manifestPath}#/contributes/grammars/${declarationIndex}`;

export async function readColorizeCatalog() {
  return JSON.parse(await readFile(
    new URL('../../app/assets/bundled_grammars/catalog.json', import.meta.url), 'utf8'));
}

export function compareColorize(catalog, reference, actual) {
  assert.equal(reference.sourceRef, catalog.sourceRef, 'Reference revision');
  assert.equal(actual.sourceRef, catalog.sourceRef, 'Alula revision of bundled grammar assets');
  const ids = new Set(catalog.grammars.map(caseId));
  assert.equal(ids.size, catalog.grammars.length, 'Duplicate declaration IDs');
  for (const result of [reference, actual]) {
    for (const id of Object.keys(result.cases)) {
      assert.ok(ids.has(id), `Unknown declaration: ${id}`);
    }
  }
  const cases = [...catalog.grammars].sort((a, b) => a.registrationIndex - b.registrationIndex)
    .map(declaration => {
      const id = caseId(declaration);
      const { sourcePath, scopeName } = declaration;
      const expected = reference.cases[id];
      const observed = actual.cases[id];
      const row = { id, sourcePath, scopeName };
      const fail = (difference) => ({ ...row, status: 'failed', difference });
      if (!Object.hasOwn(reference.cases, id)) return fail({ field: 'reference declaration' });
      if (expected === null && !observed) return { ...row, status: 'not-collected' };
      if (expected === null) return fail({ field: 'unexpected Alula case' });
      if (!observed) return fail({ field: 'Alula declaration' });
      if (observed.error) return fail({ field: 'Alula collector', actual: observed.error });
      const { tokens } = expected;
      if (tokens.length === 0) return fail({ field: 'reference tokens', actual: [] });
      for (let index = 0; index < Math.max(tokens.length, observed.tokens.length); index++) {
        const wanted = tokens[index];
        const found = observed.tokens[index];
        if (wanted === undefined || found === undefined) {
          return fail({ index, field: 'token', expected: wanted ?? null, actual: found ?? null });
        }
        for (const field of ['start', 'end', 'scopes', 'language', 'themes']) {
          if (!isDeepStrictEqual(wanted[field], found[field])) {
            return fail({ index, start: wanted.start, field,
              expected: wanted[field] ?? null, actual: found[field] ?? null });
          }
        }
      }
      return { ...row, status: 'passed', tokens: tokens.length };
    });
  const counts = Object.fromEntries(['passed', 'failed', 'not-collected'].map(status =>
    [status, cases.filter(row => row.status === status).length]));
  return {
    sourceRef: catalog.sourceRef,
    collectorPlatform: actual.platform,
    desktopDevices: { windows: 'not-tested', linux: 'not-tested', macos: 'not-tested' },
    counts,
    cases,
  };
}

if (process.argv[1] && import.meta.url === pathToFileURL(resolve(process.argv[1])).href) {
  const [expected, observed, output] = process.argv.slice(2);
  assert.ok(expected && observed && output,
    'Usage: node tools/vscode-parity/compare-textmate-colorize.mjs <reference.json> <alula.json> <report.json>');
  const [catalog, reference, actual] = await Promise.all([
    readColorizeCatalog(),
    readFile(expected, 'utf8').then(JSON.parse),
    readFile(observed, 'utf8').then(JSON.parse),
  ]);
  const report = compareColorize(catalog, reference, actual);
  await writeFile(output, JSON.stringify(report, null, 2) + '\n');
  for (const row of report.cases.filter(({ status }) => status === 'failed')) {
    console.error(`${row.id} (${row.sourcePath}, ${row.scopeName}) ${JSON.stringify(row.difference)}`);
  }
  console.log(JSON.stringify(report.counts));
  if (report.counts.failed) process.exitCode = 1;
}
