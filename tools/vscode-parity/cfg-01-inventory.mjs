import { readFileSync, writeFileSync } from 'node:fs';
import { isDeepStrictEqual } from 'node:util';

const evidence = new URL('../../docs/diagnostics/2026-12-07-p07/', import.meta.url);
const atomic = JSON.parse(readFileSync(
  new URL('../../docs/diagnostics/2026-10-27-p00/atomic-contributions.json', import.meta.url),
));
const cases = JSON.parse(readFileSync(new URL('cfg-01-cases.json', evidence)));
const output = new URL('cfg-01-inventory.ndjson', evidence);
const scopes = ['application', 'machine', 'application-machine', 'window', 'resource',
  'language-overridable', 'machine-overridable'];
const platforms = ['win32', 'linux', 'darwin'];
const observedPlatforms = new Set(Object.values(cases.snapshots));
const dispositions = { included: 0, excluded: 0, unresolved: 0 };
const errors = [];
const rows = new Map();
const seenNotes = new Set();
const rowsByKind = new Map();
const languageKey = /^(?:\[[^\[\]]+\])+$/u;

function sorted(items) {
  return [...items].sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0);
}

function group(kind, key) {
  const identity = `${kind}:${key}`;
  if (!rows.has(identity)) rows.set(identity, { kind, key, declarations: [], observed: {} });
  return rows.get(identity);
}

function repositorySource(item) {
  return { path: item.source.path, line: item.source.line ?? null, blob: item.source.blobSha };
}

for (const item of atomic.items) {
  if (!['configuration', 'configuration-default'].includes(item.kind)
      || !['typescript-ast', 'extension-manifest'].includes(item.source.kind)) continue;
  const manifest = item.source.kind === 'extension-manifest';
  // P00 records fields of core default-registration wrappers as candidates.
  // Their effective keys are enumerated by getConfigurationDefaultsOverrides().
  if (item.kind === 'configuration-default' && !manifest) continue;
  const row = group(item.kind === 'configuration' ? 'setting' : 'override', item.id);
  const { contributionPoint, menu, description, markdownDescription, ...metadata } = item.raw_fields;
  row.declarations.push({
    ...repositorySource(item), atomicId: item.registration_id, metadata,
  });
}

const external = new Map(atomic.items.filter(item => item.kind === 'external-built-in-extension')
  .map(item => [item.id, item]));
for (const [name, lane] of Object.entries(cases.snapshots)) {
  const records = readFileSync(new URL(name, evidence), 'utf8').trimEnd().split(/\r?\n/).map(JSON.parse);
  const [identity, ...registrations] = records;
  const { commit, tree, version } = atomic.reference;
  if (identity.kind !== 'reference' || identity.commit !== commit || identity.tree !== tree
      || identity.version !== version || identity.os !== lane || !platforms.includes(lane)
      || identity.lane !== 'desktop-with-pinned-manifests') {
    throw new Error(`${name}: inconsistent pinned reference or platform`);
  }
  for (const [index, record] of registrations.entries()) {
    const { kind, key, ...metadata } = record;
    if (!['setting', 'override'].includes(kind) || typeof key !== 'string' || !key) {
      throw new Error(`${name}:${index + 2}: invalid registration ${kind}:${key}`);
    }
    const row = group(kind, key);
    if (row.observed[lane]) errors.push(`${key}: duplicate ${kind} in ${name}`);
    row.observed[lane] = { name, line: index + 2, metadata };
  }
}

function noted(kind, key, issue) {
  const token = `${kind}:${key}:${issue}`;
  if (!cases.notes[token]) errors.push(`${key}: ${issue} (${kind})`);
  else seenNotes.add(token);
  return cases.notes[token];
}

function applicablePlatforms(key) {
  const terminalProfile = /^terminal\.integrated\.(?:profiles|defaultProfile|automationProfile)\.(windows|linux|osx)$/u.exec(key);
  if (terminalProfile) return [{ windows: 'win32', linux: 'linux', osx: 'darwin' }[terminalProfile[1]]];
  return cases.platformKeys[key]?.platforms ?? null;
}

function decide(row) {
  const { kind, key, declarations, observed } = row;
  const observedValues = Object.values(observed).map(value => value.metadata);
  if (cases.excludedKeys[key]) return ['excluded', cases.excludedKeys[key]];
  if (cases.aiPrefixes.some(prefix => key.startsWith(prefix))
      || declarations.some(source => source.path === 'extensions/copilot/package.json')
          && observedValues.every(value => !value.owner || value.owner.startsWith('github.copilot'))) {
    return ['excluded', 'external-ai-ex01'];
  }
  if (declarations.length && declarations.every(source => /^extensions\/vscode-(?:api-tests|test-resolver)\//u.test(source.path))) {
    return ['excluded', 'non-shipping-test-extension'];
  }
  if (kind === 'setting' && cases.platformKeys[key] && observedValues.length && !observedValues.some(value => value.visible)) {
    return ['included', 'source-gated-desktop-setting'];
  }
  if (kind === 'override' ? observedValues.length : observedValues.some(value => value.visible)) {
    return ['included', kind === 'override' ? 'effective-desktop-default' : 'registered-desktop-setting'];
  }
  if (kind === 'override' && declarations.length) return ['unresolved', 'manifest-default-not-effective-in-snapshot'];
  return ['unresolved', cases.unresolvedKeys[key] ?? (observedValues.length
    ? 'hidden-in-observed-registries' : 'static-candidate-without-desktop-registration')];
}

function normalize(row, { name, line, metadata }, os, notes) {
  const { kind, key } = row;
  const evidence = { file: name, line };
  if (kind === 'override') {
    if (!Object.hasOwn(metadata, 'value')) errors.push(`${key}: missing override default on ${os}`);
    if (languageKey.test(key) && (!metadata.value || typeof metadata.value !== 'object' || Array.isArray(metadata.value))) {
      errors.push(`${key}: language override must be a settings object on ${os}`);
    }
    if (languageKey.test(key)) {
      const schema = rows.get(`setting:${key}`)?.observed[os]?.metadata;
      if (!schema || !isDeepStrictEqual(schema.default, metadata.value)) {
        errors.push(`${key}: language override disagrees with the registered default on ${os}`);
      }
    }
    return { evidence, ...metadata };
  }

  const { scope, typeExpression, ...schema } = metadata;
  const type = schema.type ?? typeExpression ?? null;
  const language = languageKey.test(key);
  if (!type) notes.add(noted(kind, key, `missing-type@${os}`));
  if (!Object.hasOwn(schema, 'default')) notes.add(noted(kind, key, `missing-default@${os}`));
  if (language ? scope !== undefined : !scopes[scope - 1]) errors.push(`${key}: invalid scope on ${os}`);
  if (!language && typeof schema.restricted !== 'boolean') errors.push(`${key}: missing restriction on ${os}`);
  if (schema.tags !== undefined && (!Array.isArray(schema.tags) || schema.tags.some(tag => typeof tag !== 'string'))) {
    errors.push(`${key}: invalid tags on ${os}`);
  }
  const externalSource = external.get(schema.owner);
  return {
    evidence, ...schema, type, scope: language ? null : scopes[scope - 1],
    tags: schema.tags ?? [],
    restricted: schema.restricted ?? null,
    ...(externalSource ? { extensionAsset: {
      ...repositorySource(externalSource), id: externalSource.id,
      version: externalSource.raw_fields.version, sha256: externalSource.raw_fields.sha256,
      manifest: 'extension/package.json',
    } } : {}),
  };
}

const inventory = [];
const summary = { settings: 0, overrides: 0, dispositions, reasons: {}, platformDifferences: 0, restricted: 0, deprecated: 0 };
for (const [identity, row] of sorted(rows)) {
  const { kind, key, declarations, observed } = row;
  if (!key) errors.push(`${identity}: missing setting key`);
  const notes = new Set();
  if (kind === 'setting' && declarations.length > 1) notes.add(noted(kind, key, 'multiple-declarations'));
  const [decision, reason] = decide(row);
  if (declarations.some(source => source.path.startsWith('extensions/')) && decision === 'unresolved'
      && kind === 'setting') notes.add(noted(kind, key, 'manifest-setting-not-registered'));
  dispositions[decision] += 1;
  summary.reasons[reason] = (summary.reasons[reason] ?? 0) + 1;
  summary[kind === 'setting' ? 'settings' : 'overrides'] += 1;

  const applicable = applicablePlatforms(key);
  const host = Object.fromEntries(platforms.map(os => [os, observed[os]
    ? { state: 'observed', ...normalize(row, observed[os], os, notes) }
    : { state: observedPlatforms.has(os) ? 'not-registered' : 'unobserved' }]));
  const measured = Object.values(host).filter(value => value.state === 'observed');
  if (measured.some(value => value.restricted === true)) summary.restricted += 1;
  if (measured.some(value => value.deprecationMessage || value.markdownDeprecationMessage)) summary.deprecated += 1;
  const measuredSignatures = Object.values(host)
    .filter(value => value.state !== 'unobserved')
    .map(({ evidence, ...value }) => value);
  const platformDifference = measuredSignatures.some(value => !isDeepStrictEqual(value, measuredSignatures[0]));
  if (platformDifference || applicable) summary.platformDifferences += 1;

  const policyEvidence = cases.platformKeys[key]?.source ?? (applicable
    ? 'src/vs/platform/terminal/common/terminalPlatformConfiguration.ts'
    : null);
  const record = {
    kind, key, decision, reason, declarations,
    platform: { applicablePlatforms: applicable, policyEvidence, differsBetweenSnapshots: platformDifference, host },
    notes: [...notes].filter(Boolean),
  };
  rowsByKind.set(identity, record);
  inventory.push(record);
}
for (const token of Object.keys(cases.notes)) {
  if (!seenNotes.has(token)) errors.push(`${token}: stale explanation`);
}
for (const [key, gate] of Object.entries(cases.platformKeys)) {
  const row = rowsByKind.get(`setting:${key}`);
  if (row) {
    for (const os of observedPlatforms) {
      if ((row.platform.host[os].visible === true) !== gate.platforms.includes(os)) {
        errors.push(`${key}: source platform gate disagrees with registry visibility on ${os}`);
      }
    }
  }
  if (!rowsByKind.has(`setting:${key}`)) errors.push(`${key}: stale platform applicability rule`);
}
for (const [caseId, kind, key, property, expected] of cases.assertions) {
  const row = rowsByKind.get(`${kind}:${key}`);
  const actual = property.reduce((value, segment) => value?.[segment], row);
  if (!isDeepStrictEqual(actual, expected)) {
    errors.push(`${caseId}: ${key} ${property.join('.')} expected ${JSON.stringify(expected)}, got ${JSON.stringify(actual)}`);
  }
}

const header = { kind: 'inventory', schema: 1, reference: atomic.reference, summary };
const contents = [header, ...inventory].map(row => JSON.stringify(row)).join('\n') + '\n';
const action = process.argv[2] ?? '--check';
if (action === '--check') {
  const [oldHeader, ...oldRows] = readFileSync(output, 'utf8').trimEnd().split(/\r?\n/).map(JSON.parse);
  const previous = new Map();
  for (const row of oldRows) {
    const identity = `${row.kind}:${row.key}`;
    if (previous.has(identity)) errors.push(`${identity}: duplicate inventory row`);
    previous.set(identity, row);
  }
  for (const [identity, row] of rowsByKind) {
    if (!previous.has(identity)) errors.push(`${identity}: missing from checked-in inventory`);
    else if (!isDeepStrictEqual(previous.get(identity), row)) errors.push(`${identity}: inventory metadata or evidence differs`);
    previous.delete(identity);
  }
  for (const identity of previous.keys()) errors.push(`${identity}: no longer supported by the input evidence`);
  if (!isDeepStrictEqual(oldHeader, header)) errors.push('Inventory reference or summary differs');
} else if (action !== '--write') {
  throw new Error('Usage: node cfg-01-inventory.mjs [--check|--write]');
}
if (errors.length) {
  console.error(errors.join('\n'));
  process.exitCode = 1;
} else {
  if (action === '--write') writeFileSync(output, contents);
  console.log(JSON.stringify(summary, null, 2));
}
