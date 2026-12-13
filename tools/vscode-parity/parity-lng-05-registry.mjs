import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [checkout, output] = process.argv.slice(2);
const sourceRef = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.ok(checkout && output, 'Usage: parity-lng-05-registry.mjs <built-checkout> <output>');
assert.equal(execFileSync('git', ['rev-parse', 'HEAD'], { cwd: checkout, encoding: 'utf8' }).trim(), sourceRef);

const load = (path) => import(pathToFileURL(resolve(checkout, 'out/vs', path)).href);
const [{ URI }, { score }, { LanguageFeatureRegistry }] = await Promise.all([
  load('base/common/uri.js'),
  load('editor/common/languageSelector.js'),
  load('editor/common/languageFeatureRegistry.js'),
]);
const alpha = 'file:///alpha/src/demo.ts';
const beta = 'file:///beta/src/demo.ts';
const untitled = 'untitled:Untitled-1';
const alphaPattern = { base: '/alpha', pattern: '**/*.ts' };
const scoreInputs = [
  { selector: 'typescript', resource: alpha },
  { selector: '*', resource: alpha },
  { selector: { language: '*', scheme: 'file' }, resource: alpha },
  { selector: { language: 'typescript', scheme: 'file' }, resource: untitled },
  { selector: { language: 'typescript', scheme: 'untitled' }, resource: untitled },
  { selector: { language: 'typescript', pattern: alphaPattern }, resource: alpha },
  { selector: { language: 'typescript', pattern: alphaPattern }, resource: beta },
  { selector: { pattern: '**/space name.ts' }, resource: 'file:///alpha/space%20name.ts' },
  { selector: { pattern: '**/space%20name.ts' }, resource: 'file:///alpha/space%20name.ts' },
  { selector: ['*', { language: 'typescript', scheme: 'file' }], resource: beta },
  { selector: { language: 'typescript', hasAccessToAllModels: true }, resource: beta, synchronized: false },
  { selector: 'typescript', resource: beta, synchronized: false },
  { selector: { scheme: 'file', notebookType: 'jupyter-notebook' }, resource: 'vscode-notebook-cell:/alpha/cell', notebookResource: 'file:///alpha/example.ipynb', notebookType: 'jupyter-notebook' },
  { selector: { scheme: 'file', notebookType: 'jupyter-notebook' }, resource: alpha },
];
const scores = scoreInputs.map((entry) => ({
  ...entry,
  score: score(
    entry.selector, URI.parse(entry.resource), 'typescript', entry.synchronized ?? true,
    entry.notebookResource && URI.parse(entry.notebookResource), entry.notebookType,
  ),
}));

const buildSelector = (entry) => typeof entry.selector === 'string'
  ? entry.selector
  : { ...entry.selector, isBuiltin: entry.builtIn };
const registrations = [
  { id: 'wildcard', selector: '*' },
  { id: 'bundled', builtIn: true, selector: { scheme: 'file', language: 'typescript' } },
  { id: 'older', selector: { scheme: 'file', language: 'typescript' } },
  { id: 'root', selector: { scheme: 'file', language: 'typescript', pattern: alphaPattern } },
  { id: 'newer', selector: { scheme: 'file', language: 'typescript' } },
  { id: 'newer', selector: { scheme: 'file', language: 'typescript' } },
  { id: 'exclusive', selector: { scheme: 'untitled', language: 'typescript', exclusive: true } },
];
const registry = new LanguageFeatureRegistry();
const handles = registrations.map((entry) => registry.register(buildSelector(entry), entry.id));
const orders = [];
function capture(resource, language, { recursive = false, disposed } = {}) {
  if (disposed !== undefined) handles[disposed].dispose();
  const model = {
    uri: URI.parse(resource), getLanguageId: () => language,
    isTooLargeForSyncing: () => false, isForSimpleWidget: false,
  };
  orders.push({ resource, language, recursive, disposed, result: registry.ordered(model, recursive) });
}
capture(alpha, 'typescript');
capture(beta, 'typescript');
capture(untitled, 'typescript');
capture(untitled, 'typescript', { recursive: true });
capture(alpha, 'typescript', { disposed: 5 });
capture(alpha, 'plaintext');
capture(untitled, 'typescript', { disposed: 6 });

await writeFile(output, JSON.stringify({ sourceRef, scores, registrations, orders }, null, 2) + '\n');
