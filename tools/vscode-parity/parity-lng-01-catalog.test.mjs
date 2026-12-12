import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { test } from 'node:test';
import { buildLanguageCatalog, catalogDrift } from './parity-lng-01-catalog.mjs';

const load = async (path) => JSON.parse(await readFile(new URL('../../' + path, import.meta.url), 'utf8'));
const [index, runtime, ledger, { cases }] = await Promise.all([
  load('docs/plans/vscode-builtin-manifests.json'),
  load('docs/diagnostics/2026-10-27-p00/runtime-registry.json'),
  load('docs/diagnostics/2026-10-27-p00/atomic-contributions.json'),
  load('tools/vscode-parity/fixtures/lng-01/recognition.json'),
]);
const catalog = buildLanguageCatalog(index, runtime, ledger, cases);

test('every fixed declaration survives in one language entry with its original fields and P00 link', () => {
  assert.equal(catalog.manifestPaths.length, 90);
  assert.equal(Object.keys(catalog.languages).length, 74);
  assert.equal(Object.values(catalog.languages).flatMap((row) => row.contributions).length, 81);
  for (const manifest of index.manifests) {
    for (const [ordinal, fields] of manifest.languages.entries()) {
      const row = catalog.languages[fields.id];
      assert.deepEqual(row.fixture, cases[fields.id], fields.id);
      const contribution = row.contributions.find((item) => item.manifest === manifest.path &&
        item.pointer === '/contributes/languages/' + ordinal);
      assert.deepEqual(contribution.fields, fields, manifest.path);
      assert.equal(contribution.extensionId, manifest.id);
      assert.ok(contribution.p00RegistrationId, manifest.path + ' / ' + fields.id);
    }
  }
  assert.deepEqual(
    Object.entries(catalog.languages).filter(([, row]) => row.duplicateDeclarations).map(([id]) => id),
    ['ignore', 'json', 'jsonc', 'properties'],
  );
  assert.deepEqual(
    catalog.languages.ignore.contributions.map((item) => item.configurationSourcePath),
    [null, 'extensions/git-base/languages/ignore.language-configuration.json', null],
  );
  assert.equal(catalog.languages.ignore.configurationStatus, 'declared');
  assert.equal(catalog.languages.bibtex.configurationStatus, 'missing');
});

test('global runtime sightings, undiscovered owners, excluded manifests and unknown calls stay distinct', () => {
  assert.equal(catalog.languages.log.idObservedInP00, true);
  assert.equal(catalog.languages.log.contributions[0].ownerDiscoveryInP00, 'not-discovered');
  assert.equal(catalog.languages.json.idObservedInP00, false);
  assert.deepEqual(
    Object.entries(catalog.nonCatalogRuntime).filter(([, row]) => row.status === 'p00-runtime-only').map(([id]) => id),
    ['Log', 'code-text-binary', 'plaintext'],
  );
  assert.equal(catalog.nonCatalogRuntime.scminput.status, 'p00-source-match');
  assert.equal(Object.keys(catalog.unknownP00).length, 19);
  assert.ok(Object.values(catalog.unknownP00).some(({ id, rawFields }) =>
    id === 'Binary' && rawFields.id.expression === 'BINARY_TEXT_FILE_MODE'));
  assert.ok(Object.values(catalog.unknownP00).some(({ id }) => id === null));
  assert.deepEqual(Object.values(catalog.unmatchedP00Manifests).map(({ id, status }) => [id, status]), [
    ['ignore', 'outside-manifest-scope'],
    ['markdown', 'outside-manifest-scope'],
  ]);

  const observed = buildLanguageCatalog(index, {
    ...runtime,
    extensions: [...runtime.extensions, { id: 'VSCode.JSON' }],
  }, ledger, cases);
  assert.equal(observed.languages.json.idObservedInP00, false);
  assert.deepEqual(observed.languages.json.contributions.map((item) => item.ownerDiscoveryInP00),
    ['not-discovered', 'discovered', 'not-discovered']);
});

test('a same-count field or observation change identifies the affected language and declaration', () => {
  const changedIndex = structuredClone(index);
  const bat = changedIndex.manifests.find(({ id }) => id === 'vscode.bat');
  bat.languages[0].extensions.push('.different');
  const changed = buildLanguageCatalog(changedIndex, {
    ...runtime,
    languages: runtime.languages.map((id) => id === 'Log' ? 'new-runtime-id' : id),
  }, ledger, cases);
  assert.equal(changed.languages.bat.contributions[0].p00RegistrationId, null);
  assert.deepEqual(Object.values(changed.unmatchedP00Manifests).find((entry) => entry.id === 'bat').status,
    'declaration-mismatch');
  const diff = catalogDrift(catalog, changed);
  assert.ok(diff.includes('languages / bat: changed contributions'));
  assert.ok(diff.includes('nonCatalogRuntime / Log: removed'));
  assert.ok(diff.includes('nonCatalogRuntime / new-runtime-id: added'));
  assert.ok(diff.some((line) => line.startsWith('unmatchedP00Manifests / bat (')));
  assert.deepEqual(catalogDrift(catalog, structuredClone(catalog)), []);
});

test('fixture coverage identifies missing and stale IDs separately', () => {
  const { bat, ...remainingCases } = cases;
  assert.throws(() => buildLanguageCatalog(index, runtime, ledger, { ...remainingCases, stale: bat }),
    /Fixture ID drift \(missing: bat; extra: stale\)/);
});
