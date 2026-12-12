import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { posix, resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const [checkout] = process.argv.slice(2);
if (!checkout) {
  throw new Error('Usage: node tools/vscode-parity/parity-lng-02-grammar.mjs <built-fixed-checkout>');
}

const reference = resolve(checkout);
const repo = new URL('../../', import.meta.url);
const readJson = async (path) => JSON.parse(await readFile(new URL(path, repo), 'utf8'));
const inventory = await readJson('docs/plans/vscode-builtin-manifests.json');
const catalog = await readJson('app/assets/bundled_grammars/catalog.json');
const { sourceRef } = inventory;
assert.equal(catalog.sourceRef, sourceRef);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), sourceRef);

// Reuse #252's source, parser, SHA-256 and notice checks for every file.
execFileSync(process.execPath, [
  fileURLToPath(new URL('tools/vscode-parity/generate-bundled-grammars.mjs', repo)),
  reference, '--check',
]);

const requireReference = createRequire(resolve(reference, 'package.json'));
const textmate = requireReference('vscode-textmate');
const oniguruma = requireReference('vscode-oniguruma');
const wasm = await readFile(requireReference.resolve('vscode-oniguruma/release/onig.wasm'));
await oniguruma.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength));
const onigLib = Promise.resolve({
  createOnigScanner: oniguruma.createOnigScanner,
  createOnigString: oniguruma.createOnigString,
});
const load = (path) => import(pathToFileURL(resolve(reference, 'out', 'vs', path)));
const { URI } = await load('base/common/uri.js');
const { LanguagesRegistry } = await load('editor/common/services/languagesRegistry.js');
const { TMScopeRegistry } = await load('workbench/services/textMate/common/TMScopeRegistry.js');
const { TMGrammarFactory } = await load('workbench/services/textMate/common/TMGrammarFactory.js');

const languages = new LanguagesRegistry(false);
languages.setDynamicLanguages(inventory.manifests.flatMap(({ languages }) => languages ?? []));
const scopes = new TMScopeRegistry();
const byScope = new Map();
const rawByScope = new Map();
const injections = new Map();
const ordered = [...catalog.grammars].sort((a, b) => a.registrationIndex - b.registrationIndex);
const definitions = ordered.map((entry, i) => {
  const manifest = inventory.manifests.find(({ path }) => path === entry.manifestPath);
  const declaration = manifest.grammars[entry.declarationIndex];
  assert.equal(entry.registrationIndex, i);
  assert.equal(entry.extension, manifest.id);
  assert.equal(entry.scopeName, declaration.scopeName);
  assert.equal(entry.language, declaration.language ?? null);
  assert.equal(entry.sourcePath, posix.join(posix.dirname(entry.manifestPath), declaration.path));
  if (entry.language) assert.ok(languages.isRegisteredLanguageId(entry.language), entry.language);
  const definition = {
    location: URI.from({ scheme: 'bundle', path: '/' + entry.asset }),
    scopeName: entry.scopeName,
    language: entry.language ?? undefined,
    injectTo: entry.injectTo,
    embeddedLanguages: Object.fromEntries(Object.entries(entry.embeddedLanguages)
      .filter(([, id]) => languages.isRegisteredLanguageId(id))
      .map(([scope, id]) => [scope, languages.languageIdCodec.encodeLanguageId(id)])),
    tokenTypes: {},
    balancedBracketSelectors: entry.balancedBracketSelectors ?? ['*'],
    unbalancedBracketSelectors: entry.unbalancedBracketSelectors ?? [],
  };
  scopes.register(definition);
  const entries = byScope.get(entry.scopeName) ?? [];
  entries.push(entry);
  byScope.set(entry.scopeName, entries);
  for (const target of entry.injectTo) {
    const injectors = injections.get(target) ?? [];
    injectors.push(entry.scopeName);
    injections.set(target, injectors);
  }
  return definition;
});

let reads = 0;
const missingScopeLookups = new Set();
const registry = new textmate.Registry({
  onigLib,
  loadGrammar: async (scope) => {
    const definition = scopes.getGrammarDefinition(scope);
    if (!definition) {
      missingScopeLookups.add(scope);
      return null;
    }
    const { path } = definition.location;
    const raw = textmate.parseRawGrammar(await readFile(new URL('app' + path, repo), 'utf8'), path);
    rawByScope.set(scope, raw);
    reads++;
    return raw;
  },
  getInjections: (scope) => scope.split('.').flatMap((_, i, parts) =>
    injections.get(parts.slice(0, i + 1).join('.')) ?? []),
});
try {
  for (const scope of byScope.keys()) assert.ok(await registry.loadGrammar(scope), scope);
  assert.equal(reads, 84, 'Read each pinned file exactly once');
} finally {
  registry.dispose();
}

const errors = [];
const host = {
  logTrace: () => {},
  logError: (_, error) => errors.push(error.code),
  readFile: (uri) => readFile(new URL('app' + uri.path, repo), 'utf8'),
};
const factory = new TMGrammarFactory(host, definitions, textmate, onigLib);
const missing = catalog.unresolved.map(({ scopeName, kind, target }) => {
  const entries = byScope.get(scopeName).filter((entry) => {
    if (kind === 'localRule') return entry.unresolvedLocal.includes(target);
    if (kind === 'embeddedLanguage') return Object.values(entry.embeddedLanguages).includes(target);
    if (kind === 'injectionTarget') return entry.injectTo.includes(target);
    return entry.includes.includes(target);
  });
  assert.equal(entries.length, 1, 'Expected one contributing declaration for ' + scopeName + ' ' + target);
  const [entry] = entries;
  let referenceBehavior;
  switch (kind) {
    case 'includeScope':
    case 'injectionTarget':
      assert.equal(scopes.getGrammarDefinition(target.split('#')[0]), null, target);
      referenceBehavior = kind === 'includeScope' ? 'skip-missing-scope' : 'unavailable-injection-target';
      break;
    case 'includeRule': {
      const [scope, rule] = target.split('#');
      assert.ok(rawByScope.has(scope), scope);
      assert.equal(Object.hasOwn(rawByScope.get(scope).repository ?? {}, rule), false, target);
      referenceBehavior = 'skip-missing-external-rule';
      break;
    }
    case 'localRule':
      referenceBehavior = 'skip-unresolved-local-rule';
      break;
    case 'embeddedLanguage': {
      assert.equal(factory.has(target), false, target);
      const definition = definitions[entry.registrationIndex];
      const selectors = Object.entries(entry.embeddedLanguages)
        .filter(([, id]) => id === target).map(([selector]) => selector);
      const registered = languages.isRegisteredLanguageId(target);
      for (const selector of selectors) {
        assert.equal(Object.hasOwn(definition.embeddedLanguages, selector), registered, selector);
      }
      referenceBehavior = registered ? 'retain-embedded-id-without-grammar' : 'ignore-unregistered-id';
      break;
    }
    default:
      throw new Error('Unexpected reference kind: ' + kind);
  }
  return { manifestPath: entry.manifestPath, declarationIndex: entry.declarationIndex,
    scopeName, kind, target, referenceBehavior,
    ...(kind === 'includeScope' && { requestedByRegistry: missingScopeLookups.has(target.split('#')[0]) }) };
});

const winners = new Map(ordered.filter(({ language }) => language).map((entry) =>
  [entry.language, entry.scopeName]));
assert.equal(winners.get('cpp'), 'source.cpp');
assert.equal(winners.get('php'), 'text.html.php');
try {
  for (const [id, scope] of winners) {
    const result = await factory.createGrammar(id, languages.languageIdCodec.encodeLanguageId(id));
    assert.equal(result.grammar._rootScopeName, scope, id);
  }
  assert.deepEqual(errors, [], 'No read errors in the distributed grammars');
} finally {
  factory.dispose();
  languages.dispose();
}

const fallback = await replayFallback();
console.log(JSON.stringify({
  sourceRef,
  packages: new Set(ordered.map(({ extension }) => extension)).size,
  declarations: ordered.length,
  declarationsWithoutLanguage: ordered.filter(({ language }) => !language).length,
  files: reads,
  notices: catalog.notices.length,
  languages: winners.size,
  unresolved: missing.length,
  byBehavior: Object.fromEntries(Object.entries(Object.groupBy(missing, ({ referenceBehavior }) =>
    referenceBehavior)).map(([behavior, rows]) => [behavior, rows.length])),
  fallback,
  references: missing,
}, null, 2));

async function replayFallback() {
  const rootScope = 'source.alula-fixture';
  const loopScope = rootScope + '.loop';
  const missingScope = rootScope + '.missing-file';
  const raw = new Map([
    [rootScope, { scopeName: rootScope, patterns: [
      { include: '#absent' }, { include: loopScope + '#absent' },
      { include: 'source.alula-unregistered' }, { include: missingScope },
      { include: loopScope }, { match: 'x', name: 'fixture.surviving-rule' },
    ] }],
    [loopScope, { scopeName: loopScope, patterns: [
      { begin: '[(]', end: '[)]', name: 'fixture.cycle', patterns: [{ include: rootScope }] },
    ] }],
  ]);
  const fixtureDefinitions = [rootScope, loopScope, missingScope].map((scopeName) => ({
    scopeName, language: scopeName, location: URI.from({ scheme: 'fixture', path: '/' + scopeName + '.json' }),
    embeddedLanguages: {}, tokenTypes: {}, balancedBracketSelectors: [], unbalancedBracketSelectors: [],
  }));
  const opened = [];
  const unavailable = [];
  const fixture = new TMGrammarFactory({
    logTrace: () => {},
    logError: (_, error) => unavailable.push(error.message),
    readFile: async ({ path }) => {
      const scope = path.slice(1, -5);
      opened.push(scope);
      if (!raw.has(scope)) throw new Error(scope);
      return JSON.stringify(raw.get(scope));
    },
  }, fixtureDefinitions, textmate, onigLib);
  try {
    const { grammar, initialState } = await fixture.createGrammar(rootScope, 1);
    const tokens = grammar.tokenizeLine('(x)x', initialState).tokens;
    assert.ok(tokens.some(({ scopes }) => scopes.includes('fixture.cycle')));
    assert.equal(tokens.filter(({ scopes }) => scopes.includes('fixture.surviving-rule')).length, 2);
    await assert.rejects(fixture.createGrammar(missingScope, 2), /No TM Grammar registered/);
    assert.deepEqual(unavailable, [missingScope]);
    assert.deepEqual([...opened].sort(), [rootScope, loopScope, missingScope].sort());
    return { survivingMatches: 2, openedOnce: opened, unavailable };
  } finally {
    fixture.dispose();
  }
}
