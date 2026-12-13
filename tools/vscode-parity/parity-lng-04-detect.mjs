import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [reference, option] = process.argv.slice(2);
assert.ok(reference && (option === undefined || option === '--check'),
  'Usage: node tools/vscode-parity/parity-lng-04-detect.mjs <built-fixed-checkout> [--check]');
const readJson = async location => JSON.parse(await readFile(location, 'utf8'));
const inventory = await readJson(new URL('../../docs/plans/vscode-builtin-manifests.json', import.meta.url));
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'],
  { encoding: 'utf8' }).trim(), inventory.sourceRef);
const load = path => import(pathToFileURL(resolve(reference, 'out/vs', path)));
const [{ URI }, associations, { LanguageDetectionWorker }] = await Promise.all([
  load('base/common/uri.js'),
  load('editor/common/services/languagesAssociations.js'),
  load('workbench/services/languageDetection/browser/languageDetectionWebWorker.js'),
]);
const requireReference = createRequire(resolve(reference, 'package.json'));
const distribution = resolve(reference, 'node_modules/@vscode/vscode-languagedetection');
const { ModelOperations } = requireReference(distribution);
const { version } = await readJson(resolve(distribution, 'package.json'));
assert.equal(version, '1.0.23');
const assetRoot = new URL('../../app/assets/language_detection/', import.meta.url);
const hashes = {};
for (const [name, upstream] of [
  ['model.json', 'model/model.json'],
  ['group1-shard1of1.bin', 'model/group1-shard1of1.bin'],
  ['LICENSE', 'LICENSE'],
]) {
  const file = await readFile(resolve(distribution, upstream));
  assert.deepEqual(await readFile(new URL(name, assetRoot)), file, name);
  hashes[name] = createHash('sha256').update(file).digest('hex');
}

const registered = new Set(['plaintext']);
associations.registerPlatformLanguageAssociation({ id: 'plaintext', extension: '.txt', mime: 'text/plain' });
for (const language of inventory.manifests.flatMap(entry => entry.languages)) {
  registered.add(language.id);
  const mime = language.mimetypes?.[0] ?? 'text/x-' + language.id;
  for (const extension of language.extensions ?? []) {
    associations.registerPlatformLanguageAssociation({ id: language.id, mime, extension });
  }
  for (const filename of language.filenames ?? []) {
    associations.registerPlatformLanguageAssociation({ id: language.id, mime, filename });
  }
  for (const filepattern of language.filenamePatterns ?? []) {
    associations.registerPlatformLanguageAssociation({ id: language.id, mime, filepattern });
  }
}
const weights = await readFile(new URL('group1-shard1of1.bin', assetRoot));
const model = new ModelOperations({
  modelJsonLoaderFunc: () => readJson(new URL('model.json', assetRoot)),
  weightsLoaderFunc: async () => weights.buffer.slice(weights.byteOffset, weights.byteOffset + weights.byteLength),
});
let content = '';
const worker = Object.assign(Object.create(LanguageDetectionWorker.prototype), {
  _modelOperations: model,
  _regexpLoadFailed: true,
  modelIdToCoreId: new Map(),
  _workerTextModelSyncServer: {
    getModel: () => ({
      positionAt: offset => ({ lineNumber: 1, column: Math.min(offset, content.length) + 1 }),
      getValueInRange: range => content.slice(range.startColumn - 1, range.endColumn - 1),
    }),
  },
  _host: {
    $getLanguageId: async id => registered.has(id)
      ? id
      : associations.getLanguageIds(URI.file('file.' + id)).find(value => value !== 'unknown'),
    $sendTelemetryEvent: () => {},
  },
});
const python = 'from pathlib import Path\n\ndef walk(root: Path):\n    for child in root.iterdir():\n        if child.is_file():\n            yield child.read_text()\n';
const rust = 'use std::collections::HashMap;\nfn main() {\n    let mut map = HashMap::<String, usize>::new();\n    map.insert(String::from("answer"), 42);\n    println!("{:?}", map);\n}\n';
const javascript = 'const data = [1, 2, 3];\nexport function double(values) { return values.map(value => value * 2); }\nconsole.log(double(data));';
const cases = [
  ['javascript-low-confidence', javascript, 1],
  ['javascript', javascript, 5],
  ['python-close-to-typescript', python, 1],
  ['python', python, 4],
  ['rust', rust, 1],
  ['html-utf16', '\uFEFF<!DOCTYPE html>\r\n<html lang="en"><head><meta charset="UTF-8"><title>Example</title></head><body><main id="content">文 🦊</main></body></html>', 1],
  ['json', '{\n  "version": "1.0.0",\n  "description": "sample deployment",\n  "private": true,\n  "scripts": { "start": "node index.js" }\n}', 1],
  ['blank', ' '.repeat(100), 1],
  ['prose', 'This is a longer sentence describing an ordinary installation. Please read the instructions and contact the owner for more information.', 1],
  ['short', 'let x=1;', 1],
  ['ambiguous', 'test: one two; another: three four; output: plain text', 1],
  ['prefix-only', rust, 70, python],
  ['utf16-boundary', '🦊'.repeat(4999) + 'X', 1, '🦊' + rust],
];
const rows = [];
for (const [name, sample, repeat, suffix = ''] of cases) {
  content = sample.repeat(repeat) + suffix;
  const input = worker.getTextForDetection('fixture');
  const raw = await model.runModel(input);
  const candidates = [];
  for await (const candidate of worker.detectLanguagesImpl(input)) candidates.push(candidate.languageId);
  rows.push({
    name, sample, repeat, suffix,
    rawTop: raw.length ? { id: raw[0].languageId, confidence: Number(raw[0].confidence.toFixed(6)) } : null,
    candidates,
    expected: await worker.$detectLanguage('fixture', undefined, false) ?? null,
  });
}
model.dispose();
const json = JSON.stringify({ sourceRef: inventory.sourceRef, modelVersion: version, hashes, rows }, null, 2) + '\n';
const fixture = new URL('./fixtures/lng-04/detection.json', import.meta.url);
if (option === '--check') {
  assert.equal((await readFile(fixture, 'utf8')).replaceAll('\r\n', '\n'), json);
} else {
  await writeFile(fixture, json);
}
console.log('Verified ' + rows.length + ' fixed Code-OSS language detection cases.');
