import { execFileSync } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { join, posix, resolve } from 'node:path';
import process from 'node:process';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { isDeepStrictEqual, parseArgs } from 'node:util';

const repo = new URL('../../', import.meta.url);
const p00Directory = 'docs/diagnostics/2026-10-27-p00';
const output = new URL('docs/diagnostics/2026-12-12-p08/parity-lng-01-catalog.json', repo);
const readJson = async (file) => JSON.parse(await readFile(file, 'utf8'));
const ordered = (map) => Object.fromEntries([...map.keys()].sort().map((key) => [key, map.get(key)]));
const manifestKey = (path, id) => JSON.stringify([path, id]);

function p00Source(item) {
  return {
    id: item.id,
    path: item.source.path,
    line: item.source.line,
    evidence: item.reachability,
  };
}

export function buildLanguageCatalog(inventory, runtime, ledger, cases) {
  const runtimeIds = new Set(runtime.languages);
  const visibleOwners = new Set(runtime.extensions
    .map(({ id }) => id.toLowerCase())
    .filter((id) => id !== runtime.instrumentation?.extensionId?.toLowerCase()));
  const p00Languages = ledger.items.filter(({ kind }) => kind === 'language');
  const p00Manifests = p00Languages.filter(({ source }) => source.kind === 'extension-manifest');
  const byManifestAndId = Map.groupBy(p00Manifests, (item) => manifestKey(item.source.path, item.id));
  const matched = new Set();
  const groups = new Map();
  for (const manifest of inventory.manifests) {
    for (const [index, fields] of manifest.languages.entries()) {
      const { id, configuration } = fields;
      if (typeof id !== 'string' || !id) {
        throw new Error('Missing language ID in ' + manifest.path + ' at contributes.languages[' + index + ']');
      }
      const candidates = byManifestAndId.get(manifestKey(manifest.path, id)) ?? [];
      const record = candidates.find(({ registration_id, raw_fields }) => {
        const { contributionPoint, menu, ...declaration } = raw_fields;
        return !matched.has(registration_id) && isDeepStrictEqual(declaration, fields);
      });
      if (record) matched.add(record.registration_id);
      if (!groups.has(id)) groups.set(id, []);
      groups.get(id).push({
        manifest: manifest.path,
        extensionId: manifest.id,
        pointer: '/contributes/languages/' + index,
        fields,
        configurationSourcePath: configuration ? posix.join(posix.dirname(manifest.path), configuration) : null,
        ownerDiscoveryInP00: visibleOwners.has(manifest.id.toLowerCase()) ? 'discovered' : 'not-discovered',
        p00RegistrationId: record?.registration_id ?? null,
      });
    }
  }

  const missingFixtures = [...groups.keys()].filter((id) => !Object.hasOwn(cases, id)).sort();
  const extraFixtures = Object.keys(cases).filter((id) => !groups.has(id)).sort();
  if (missingFixtures.length || extraFixtures.length) {
    throw new Error('Fixture ID drift (missing: ' + missingFixtures.join(', ') + '; extra: ' + extraFixtures.join(', ') + ')');
  }
  const languages = new Map();
  for (const [id, contributions] of groups) {
    const fixture = cases[id];
    if (!(fixture?.registeredId === true && Object.keys(fixture).length === 1) &&
        !(typeof fixture?.path === 'string' && fixture.path &&
          Object.keys(fixture).every((key) => key === 'path' || key === 'firstLine') &&
          (!Object.hasOwn(fixture, 'firstLine') || typeof fixture.firstLine === 'string'))) {
      throw new Error('Invalid recognition fixture for ' + id);
    }
    languages.set(id, {
      fixture,
      duplicateDeclarations: contributions.length > 1,
      configurationStatus: contributions.some((item) => item.configurationSourcePath !== null) ? 'declared' : 'missing',
      idObservedInP00: runtimeIds.has(id),
      contributions,
    });
  }

  const manifestPaths = inventory.manifests.map(({ path }) => path);
  const manifestSet = new Set(manifestPaths);
  const staticIds = new Set(p00Manifests.map(({ id }) => id));
  const unknown = new Map();
  const runtimeOnlyRecords = new Map();
  for (const item of p00Languages) {
    if (item.source.kind === 'runtime-registry') {
      runtimeOnlyRecords.set(item.id, item.registration_id);
    } else if (item.source.kind === 'typescript-ast') {
      // P00's inferred label can be non-null even when a call passed an expression.
      if (typeof item.id === 'string' && item.id === item.raw_fields.id) {
        staticIds.add(item.id);
      } else {
        unknown.set(item.registration_id, { ...p00Source(item), rawFields: item.raw_fields });
      }
    }
  }

  const nonCatalogRuntime = new Map();
  for (const id of runtimeIds) {
    if (groups.has(id)) continue;
    nonCatalogRuntime.set(id, {
      status: staticIds.has(id) ? 'p00-source-match' : 'p00-runtime-only',
      p00RuntimeOnlyRegistrationId: runtimeOnlyRecords.get(id) ?? null,
    });
  }

  const unmatched = new Map(p00Manifests.filter(({ registration_id }) => !matched.has(registration_id))
    .map((item) => [item.registration_id, {
      ...p00Source(item),
      status: manifestSet.has(item.source.path) ? 'declaration-mismatch' : 'outside-manifest-scope',
    }]));
  return {
    schemaVersion: 1,
    caseId: 'parity-lng-01-catalog',
    source: { repository: inventory.repository, commit: inventory.sourceRef, version: inventory.sourcePackageVersion },
    manifestPaths,
    runtime: {
      capturedAt: runtime.capturedAt,
      observedLanguageIds: [...runtimeIds].sort(),
      discoveredProductExtensionIds: [...visibleOwners].sort(),
    },
    languages: ordered(languages),
    nonCatalogRuntime: ordered(nonCatalogRuntime),
    unknownP00: ordered(unknown),
    unmatchedP00Manifests: ordered(unmatched),
  };
}

export function catalogDrift(expected, actual) {
  const sections = new Set(['languages', 'nonCatalogRuntime', 'unknownP00', 'unmatchedP00Manifests']);
  const keys = (before, after) => [...new Set([...Object.keys(before), ...Object.keys(after)])].sort();
  const changedFields = (before, after) => keys(before, after)
    .filter((field) => !isDeepStrictEqual(before[field], after[field]));
  const changes = [];
  for (const section of sections) {
    const before = expected[section] ?? {};
    const after = actual[section] ?? {};
    for (const key of changedFields(before, after)) {
      const record = after[key] ?? before[key];
      const label = record.id && record.id !== key ? record.id + ' (' + key + ')' : key;
      if (!Object.hasOwn(before, key)) changes.push(section + ' / ' + label + ': added');
      else if (!Object.hasOwn(after, key)) changes.push(section + ' / ' + label + ': removed');
      else changes.push(section + ' / ' + label + ': changed ' + changedFields(before[key], after[key]).join(', '));
    }
  }
  for (const field of changedFields(expected, actual)) {
    if (!sections.has(field)) changes.push(field + ': changed');
  }
  return changes;
}

function verifyPinnedManifests(source, inventory, expectedTree) {
  const git = (...args) => execFileSync('git', ['-C', source, ...args], { encoding: 'utf8' });
  const ref = inventory.sourceRef;
  if (git('rev-parse', ref + '^{tree}').trim() !== expectedTree) {
    throw new Error('Fixed source tree mismatch for ' + ref);
  }
  const paths = new Set(git('ls-tree', '-r', '--name-only', ref, '--', 'extensions').trimEnd().split('\n'));
  return inventory.manifests.map((manifest) => {
    const { publisher, name, contributes } = JSON.parse(git('show', ref + ':' + manifest.path));
    const languages = contributes?.languages ?? [];
    const byId = (declarations) => Map.groupBy(declarations, ({ id }) => id);
    const indexed = byId(manifest.languages);
    const pinned = byId(languages);
    const changedIds = [...new Set([...indexed.keys(), ...pinned.keys()])]
      .filter((id) => !isDeepStrictEqual(pinned.get(id), indexed.get(id)));
    if (publisher + '.' + name !== manifest.id || !isDeepStrictEqual(languages, manifest.languages)) {
      throw new Error('Pinned manifest drift in ' + manifest.path + ': ' +
        (changedIds.join(', ') || 'extension ID or declaration order changed'));
    }
    for (const { id, configuration } of languages) {
      if (configuration && !paths.has(posix.join(posix.dirname(manifest.path), configuration))) {
        throw new Error('Missing configuration file for ' + id + ' in ' + manifest.path + ': ' + configuration);
      }
    }
    return { ...manifest, languages };
  });
}

async function replayRecognition(source, inventory, cases) {
  const head = execFileSync('git', ['-C', source, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
  if (head !== inventory.sourceRef) throw new Error('Replay needs a built checkout of ' + inventory.sourceRef);

  const load = (path) => import(pathToFileURL(join(source, 'out', 'vs', path)).href);
  const { URI } = await load('base/common/uri.js');
  const { LanguagesRegistry } = await load('editor/common/services/languagesRegistry.js');
  const registry = new LanguagesRegistry(false);
  try {
    registry.setDynamicLanguages(inventory.manifests.flatMap(({ languages }) => languages));
    const failures = [];
    for (const [expectedId, fixture] of Object.entries(cases)) {
      const actualId = fixture.registeredId
        ? (registry.isRegisteredLanguageId(expectedId) ? expectedId : undefined)
        : registry.guessLanguageIdByFilepathOrFirstLine(
          URI.from({ scheme: 'inmemory', path: '/' + fixture.path }), fixture.firstLine,
        )[0];
      if (actualId !== expectedId) failures.push(expectedId + ': got ' + (actualId ?? '<unregistered>'));
    }
    if (failures.length) throw new Error('Recognition drift:\n' + failures.join('\n'));
    const count = Object.keys(cases).length;
    const registryOnly = Object.values(cases).filter(({ registeredId }) => registeredId).length;
    console.log('Code-OSS recognition: ' + count + '/' + count + ' passed (' +
      (count - registryOnly) + ' file/first-line, ' + registryOnly + ' registry-only).');
  } finally {
    registry.dispose();
  }
}

async function main() {
  const { values } = parseArgs({ options: {
    check: { type: 'boolean' },
    source: { type: 'string' },
    replay: { type: 'boolean' },
  } });
  if (values.replay && !values.source) throw new Error('--replay requires --source=<built fixed checkout>');
  const [index, runtime, ledger, { cases }] = await Promise.all([
    readJson(new URL('docs/plans/vscode-builtin-manifests.json', repo)),
    readJson(new URL(p00Directory + '/runtime-registry.json', repo)),
    readJson(new URL(p00Directory + '/atomic-contributions.json', repo)),
    readJson(new URL('tools/vscode-parity/fixtures/lng-01/recognition.json', repo)),
  ]);
  if (index.sourceRef !== ledger.reference.commit || index.sourcePackageVersion !== runtime.reference.version ||
      runtime.capturedAt !== ledger.inputs.runtimeCapturedAt) {
    throw new Error('Manifest index, P00 ledger and runtime capture must use the same fixed reference');
  }
  const source = values.source && resolve(values.source);
  const inventory = source ? { ...index, manifests: verifyPinnedManifests(source, index, ledger.reference.tree) } : index;
  const catalog = buildLanguageCatalog(inventory, runtime, ledger, cases);
  const count = Object.keys(catalog.languages).length;
  if (inventory.manifests.length !== index.sourceExtensionManifestCount || count !== index.uniqueLanguageIdCount ||
      new Set(catalog.manifestPaths).size !== inventory.manifests.length) {
    throw new Error('Manifest or language count drift against the fixed index');
  }
  if (values.replay) await replayRecognition(source, inventory, cases);
  if (values.check) {
    const changes = catalogDrift(await readJson(output), catalog);
    if (changes.length) throw new Error('Language catalog drift:\n' + changes.join('\n'));
  } else {
    await writeFile(output, JSON.stringify(catalog, null, 2) + '\n');
  }
  console.log('Language catalog: ' + inventory.manifests.length + ' manifests, ' + count + ' IDs' +
    (source ? ' (verified against fixed Git objects).' : ' (offline manifest index).'));
}

if (process.argv[1] && resolve(process.argv[1]) === fileURLToPath(import.meta.url)) {
  main().catch((error) => {
    console.error(error.message);
    process.exitCode = 1;
  });
}
