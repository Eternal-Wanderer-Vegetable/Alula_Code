import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { mkdir, readFile, readdir, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../..', import.meta.url));
const assetDir = path.join(root, 'app/assets/bundled_grammars');
const inventory = JSON.parse(await readFile(
  path.join(root, 'docs/plans/vscode-builtin-manifests.json'), 'utf8',
));
const [referencePath, ...options] = process.argv.slice(2);
const check = options.includes('--check');
if (!referencePath) {
  throw new Error('Usage: node tools/vscode-parity/generate-bundled-grammars.mjs <built-reference> [--check]');
}
const reference = path.resolve(referencePath);
const { parseRawGrammar } = createRequire(path.join(reference, 'package.json'))('vscode-textmate');
const outputs = new Map();
const readPinned = (sourcePath) => execFileSync('git', [
  '-C', reference, 'show', `${inventory.sourceRef}:${sourcePath}`,
], { maxBuffer: 16 * 1024 * 1024 });
const sha256 = (bytes) => createHash('sha256').update(bytes).digest('hex');
const assetPath = (name) => `assets/bundled_grammars/${name}`;
const byId = (a, b) => a < b ? -1 : a > b ? 1 : 0;

function normalizeRelative(input) {
  const relative = path.posix.normalize(input);
  if (relative === '..' || relative.startsWith('../') || path.posix.isAbsolute(relative)) {
    throw new Error(`Expected a path within the fixed extension: ${input}`);
  }
  return relative;
}

function addOutput(name, content) {
  const previous = outputs.get(name);
  if (previous && !previous.equals(content)) throw new Error(`Grammar asset collision: ${name}`);
  outputs.set(name, content);
}

const notices = new Map();
async function addNotice(sourcePath, name) {
  const key = assetPath(name);
  if (!notices.has(key)) {
    const bytes = readPinned(sourcePath);
    addOutput(name, bytes);
    notices.set(key, { sourcePath, asset: key, sha256: sha256(bytes) });
  }
  return key;
}

const commonNotices = [
  await addNotice('LICENSE.txt', 'VSCode-LICENSE.txt'),
  await addNotice('ThirdPartyNotices.txt', 'VSCode-ThirdPartyNotices.txt'),
];
const noticeFolders = new Map();
async function extensionNotices(extension, folder) {
  if (!noticeFolders.has(folder)) {
    const files = execFileSync('git', [
      '-C', reference, 'ls-tree', '--name-only', `${inventory.sourceRef}:${folder}`,
    ], { encoding: 'utf8' }).trimEnd().split('\n');
    const results = [];
    for (const name of files.sort(byId)) {
      if (!/^(?:[^/]*[-_])?(?:license|notices?|copying|authors)(?:\.(?:txt|md))?$/i.test(name)) continue;
      const sourcePath = path.posix.join(folder, name);
      const relative = path.posix.relative(`extensions/${extension}`, sourcePath);
      results.push(await addNotice(sourcePath, `${extension}--${relative.replaceAll('/', '--')}`));
    }
    noticeFolders.set(folder, results);
  }
  return noticeFolders.get(folder);
}

function collectIncludes(grammar) {
  const includes = new Set();
  const outsideCaptures = new Set();
  const unresolvedLocal = new Set();
  const captureKeys = new Set(['captures', 'beginCaptures', 'endCaptures', 'whileCaptures']);
  function visit(node, parents, inCapture) {
    if (!node || typeof node !== 'object') return;
    const local = node.repository;
    const rules = local && typeof local === 'object'
      ? [...parents, local]
      : parents;
    if (typeof node.include === 'string') {
      const include = node.include;
      if (include.startsWith('#')) {
        const name = include.slice(1);
        if (!rules.some((repository) => Object.hasOwn(repository, name))) {
          unresolvedLocal.add(include);
        }
      } else if (include !== '$self' && include !== '$base') {
        includes.add(include);
        if (!inCapture) outsideCaptures.add(include);
      }
    }
    const capturesPatterns = typeof node.match === 'string' || typeof node.begin === 'string';
    for (const [key, value] of Object.entries(node)) {
      visit(value, rules, inCapture || (capturesPatterns && captureKeys.has(key)));
    }
  }
  visit(grammar, [], false);
  return {
    includes: [...includes].sort(byId),
    captureOnlyIncludes: [...includes].filter((scope) => !outsideCaptures.has(scope)).sort(byId),
    unresolvedLocal: [...unresolvedLocal].sort(byId),
  };
}

const grammars = [];
const parsedByScope = new Map();
for (const manifest of inventory.manifests) {
  const folder = path.posix.dirname(manifest.path);
  const extension = path.posix.basename(folder);
  const raw = JSON.parse(readPinned(manifest.path).toString('utf8'));
  const declarations = raw.contributes?.grammars ?? [];
  const expected = manifest.grammars ?? [];
  const keys = (entries) => entries.map((entry) =>
    [entry.scopeName, normalizeRelative(entry.path), entry.language ?? null],
  ).sort((a, b) => byId(JSON.stringify(a), JSON.stringify(b)));
  if (JSON.stringify(keys(declarations)) !== JSON.stringify(keys(expected))) {
    throw new Error(`Pinned manifest grammar inventory differs: ${manifest.path}`);
  }

  for (const [declarationIndex, declaration] of declarations.entries()) {
    const relative = normalizeRelative(declaration.path);
    const sourcePath = path.posix.join(folder, relative);
    const bytes = readPinned(sourcePath);
    const grammar = parseRawGrammar(bytes.toString('utf8'), sourcePath);
    const scope = declaration.scopeName;
    if (grammar.scopeName !== scope) {
      throw new Error(`Unexpected grammar scope in ${sourcePath}: ${grammar.scopeName}`);
    }
    const prior = parsedByScope.get(scope);
    if (prior && prior.sourcePath !== sourcePath) {
      throw new Error(`Conflicting grammar assets for ${scope}: ${prior.sourcePath}, ${sourcePath}`);
    }
    parsedByScope.set(scope, { sourcePath, grammar });
    const fileName = `${extension}--${relative.replaceAll('/', '--')}`;
    addOutput(fileName, bytes);
    const { includes, captureOnlyIncludes, unresolvedLocal } = collectIncludes(grammar);
    grammars.push({
      scopeName: scope,
      language: declaration.language ?? null,
      extension: manifest.id,
      manifestPath: manifest.path,
      declarationIndex,
      registrationIndex: grammars.length,
      sourcePath,
      asset: assetPath(fileName),
      sha256: sha256(bytes),
      bytes: bytes.length,
      embeddedLanguages: declaration.embeddedLanguages ?? {},
      injectTo: declaration.injectTo ?? [],
      tokenTypes: declaration.tokenTypes ?? {},
      balancedBracketSelectors: declaration.balancedBracketSelectors ?? null,
      unbalancedBracketSelectors: declaration.unbalancedBracketSelectors ?? null,
      includes,
      ...(captureOnlyIncludes.length && { captureOnlyIncludes }),
      unresolvedLocal,
      notices: [...new Set([
        ...commonNotices,
        ...await extensionNotices(extension, folder),
        ...await extensionNotices(extension, path.posix.dirname(sourcePath)),
      ])],
    });
  }
}

if (grammars.length !== inventory.grammarEntryCount) {
  throw new Error(`Expected ${inventory.grammarEntryCount} grammars, found ${grammars.length}`);
}
grammars.sort((a, b) => byId(a.scopeName, b.scopeName));
const languages = new Set(grammars.map((grammar) => grammar.language).filter(Boolean));
const unresolved = [];
for (const grammar of grammars) {
  const { scopeName } = grammar;
  function missing(kind, target) {
    unresolved.push({ scopeName, kind, target });
  }
  for (const include of grammar.includes) {
    const [scope, rule] = include.split('#');
    const target = parsedByScope.get(scope)?.grammar;
    if (!target) missing('includeScope', include);
    else if (rule && !Object.hasOwn(target.repository ?? {}, rule)) {
      missing('includeRule', include);
    }
  }
  for (const include of grammar.unresolvedLocal) missing('localRule', include);
  for (const scope of grammar.injectTo) if (!parsedByScope.has(scope)) missing('injectionTarget', scope);
  for (const language of new Set(Object.values(grammar.embeddedLanguages))) {
    if (!languages.has(language)) missing('embeddedLanguage', language);
  }
}

const catalog = {
  sourceRef: inventory.sourceRef,
  grammars,
  notices: [...notices.values()].sort((a, b) => byId(a.sourcePath, b.sourcePath)),
  unresolved,
};
addOutput('catalog.json', Buffer.from(JSON.stringify(catalog, null, 2) + '\n'));

if (!check) await mkdir(assetDir, { recursive: true });
for (const [name, bytes] of outputs) {
  const destination = path.join(assetDir, name);
  if (check) {
    const actual = await readFile(destination);
    if (!actual.equals(bytes)) throw new Error(`Grammar asset differs: ${name}`);
  } else {
    await writeFile(destination, bytes);
  }
}
const local = await readdir(assetDir);
if (local.some((name) => !outputs.has(name))) throw new Error('Unexpected asset in the grammar bundle');

console.log(JSON.stringify({
  grammars: grammars.length,
  notices: notices.size,
  bytes: grammars.reduce((sum, grammar) => sum + grammar.bytes, 0),
  embeddedDeclarations: grammars.filter((item) => Object.keys(item.embeddedLanguages).length).length,
  injectionDeclarations: grammars.filter((item) => item.injectTo.length).length,
  unresolved,
}, null, 2));
