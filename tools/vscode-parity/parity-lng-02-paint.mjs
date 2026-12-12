import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';

const [checkout] = process.argv.slice(2);
assert.ok(checkout, 'Pass the pinned Code-OSS checkout with lockfile dependencies installed.');
const sourceRef = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {encoding: 'utf8'}).trim(), sourceRef);
const requireReference = createRequire(resolve(checkout, 'package.json'));
const textmate = requireReference('vscode-textmate');
const oniguruma = requireReference('vscode-oniguruma');
await oniguruma.loadWASM(await readFile(requireReference.resolve('vscode-oniguruma/release/onig.wasm')));
const scope = 'source.json.comments';
const grammarPath = 'extensions/json/syntaxes/JSONC.tmLanguage.json';
const path = resolve(checkout, grammarPath);
const registry = new textmate.Registry({
  onigLib: Promise.resolve({
    createOnigScanner: oniguruma.createOnigScanner,
    createOnigString: oniguruma.createOnigString,
  }),
  loadGrammar: async (requested) => requested === scope
    ? textmate.parseRawGrammar(await readFile(path, 'utf8'), path)
    : null,
});

const grammar = await registry.loadGrammar(scope);
const heading = '\uFEFF/* 🦀👩‍💻 e\u0301\r\n';
const padding = 'long comment continuation line\r\n'.repeat(2500);
const body = 'comment body\r\n*/\r\n{"answer": true}\r\n';
const start = heading.length + padding.length;
const tokens = [];
let state = textmate.INITIAL;
let offset = 0;
for (const raw of (heading + padding + body).match(/[^\n]*\n/g)) {
  const line = raw.slice(0, -2);
  const result = grammar.tokenizeLine(line, state);
  assert.equal(result.stoppedEarly, false);
  state = result.ruleStack;
  if (offset >= start) {
    for (const { startIndex, endIndex, scopes } of result.tokens) {
      const end = Math.min(endIndex, line.length);
      if (startIndex < end) tokens.push([offset + startIndex, offset + end, scopes]);
    }
  }
  offset += raw.length;
}
console.log(JSON.stringify({ sourceRef, grammarPath, start, end: start + body.length, tokens }, null, 2));
registry.dispose();
