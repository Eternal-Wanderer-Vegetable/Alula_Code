import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [reference] = process.argv.slice(2);
assert.ok(reference, 'Usage: node tools/vscode-parity/parity-lng-03-lang.mjs <built-fixed-checkout>');
const read = async path => JSON.parse(await readFile(new URL(path, import.meta.url), 'utf8'));
const [{ sourceRef }, { associations, registered, cases }] = await Promise.all([
  read('../../docs/plans/vscode-builtin-manifests.json'),
  read('./fixtures/lng-03/associations.json'),
]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'],
  { encoding: 'utf8' }).trim(), sourceRef);
const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)));
const [{ URI }, languages] = await Promise.all([
  load('base/common/uri.js'),
  load('editor/common/services/languagesAssociations.js'),
]);
for (const [extension, id] of Object.entries(registered)) {
  languages.registerPlatformLanguageAssociation({ id, extension, mime: `text/x-${id}` });
}
for (const [filepattern, id] of Object.entries(associations)) {
  languages.registerConfiguredLanguageAssociation({ id, filepattern, mime: `text/x-${id}` });
}
for (const { path, configured } of cases) {
  assert.equal(languages.getLanguageIds(URI.file(path))[0], configured, path);
}
languages.clearConfiguredLanguageAssociations();
for (const { path, cleared } of cases) {
  assert.equal(languages.getLanguageIds(URI.file(path))[0], cleared, path);
}
console.log(`${cases.length} fixed Code-OSS resource paths matched before and after clearing associations`);
