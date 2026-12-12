import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { resolve } from 'node:path';

const [checkout] = process.argv.slice(2);
assert.ok(checkout, 'Pass the pinned Code-OSS checkout with its lockfile dependencies installed.');
const repo = new URL('../../', import.meta.url);
const assets = new URL('app/assets/bundled_grammars/', repo);
const readJson = async (url) => JSON.parse(await readFile(url, 'utf8'));
const catalog = await readJson(new URL('catalog.json', assets));
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), catalog.sourceRef);

const requireReference = createRequire(resolve(checkout, 'package.json'));
const textmate = requireReference('vscode-textmate');
const oniguruma = requireReference('vscode-oniguruma');
const wasm = await readFile(requireReference.resolve('vscode-oniguruma/release/onig.wasm'));
await oniguruma.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength));
const byScope = new Map([...catalog.grammars].sort((a, b) => a.registrationIndex - b.registrationIndex)
  .map(({ scopeName, asset }) => [scopeName, asset.split('/').at(-1)]));
const external = {
  'source.fixture': {
    scopeName: 'source.fixture',
    patterns: [{ begin: '<', end: '>', name: 'meta.block.fixture', patterns: [
      { include: 'source.fixture.external#word' },
    ] }],
  },
  'source.fixture.external': {
    scopeName: 'source.fixture.external',
    patterns: [],
    repository: { word: {
      match: '(tag)(:)', name: 'meta.tag.fixture',
      captures: { 1: { name: 'entity.name.tag.fixture' }, 2: { name: 'punctuation.separator.fixture' } },
    } },
  },
};
const registry = new textmate.Registry({
  onigLib: Promise.resolve({
    createOnigScanner: oniguruma.createOnigScanner,
    createOnigString: oniguruma.createOnigString,
  }),
  loadGrammar: async (scope) => {
    if (external[scope]) return external[scope];
    const filename = byScope.get(scope);
    if (!filename) return null;
    return textmate.parseRawGrammar(await readFile(new URL(filename, assets), 'utf8'), filename);
  },
});

const cases = [];
for (const [scope, source] of [
  ['source.rust', '\ufeff/* 🦀\r\n  /* nested */\r\n*/\r\nfn demo() {\r\n    let s = r##"👩‍💻\r\nsecond "# line"##;\r\n    let t = "é\\n";\r\n}\r\n'],
  ['source.json.comments', '\ufeff{\r\n  /* 🦀\r\n     comment */\r\n  "nested": [true, {"key": "👩‍💻é\\n"}],\r\n  // tail\r\n  "n": -12.5e2\r\n}\r\n'],
  ['source.fixture', '😀 <tag:\r\n  tag:>\r\nend\n'],
]) {
  const grammar = await registry.loadGrammar(scope);
  assert.ok(grammar, scope);
  let state = textmate.INITIAL;
  let offset = 0;
  const tokens = [];
  for (const raw of source.match(/[^\n]*\n|[^\n]+$/g) ?? []) {
    const line = raw.replace(/\r?\n$/, '');
    const result = grammar.tokenizeLine(line, state);
    assert.equal(result.stoppedEarly, false);
    state = result.ruleStack;
    for (const { startIndex, endIndex, scopes } of result.tokens) {
      const end = Math.min(endIndex, line.length);
      if (startIndex < end) tokens.push([offset + startIndex, offset + end, scopes]);
    }
    offset += raw.length;
  }
  cases.push({ scope, source, tokens });
}
const metadata = JSON.stringify({
  sourceRef: catalog.sourceRef,
  vscodeTextmate: requireReference('vscode-textmate/package.json').version,
  vscodeOniguruma: requireReference('vscode-oniguruma/package.json').version,
  external,
}, null, 2).slice(0, -2);
const renderedCases = cases.map(({ scope, source, tokens }) => [
  '    {',
  `      "scope": ${JSON.stringify(scope)},`,
  `      "source": ${JSON.stringify(source)},`,
  '      "tokens": [',
  tokens.map((token) => `        ${JSON.stringify(token)}`).join(',\n'),
  '      ]',
  '    }',
].join('\n'));
console.log(`${metadata},\n  "cases": [\n${renderedCases.join(',\n')}\n  ]\n}`);
registry.dispose();
