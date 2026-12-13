import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { basename, resolve } from 'node:path';

const [checkout, option] = process.argv.slice(2);
assert.ok(checkout && (option === undefined || option === '--check'),
  'Usage: node tools/vscode-parity/parity-lng-03-snip.mjs <fixed-checkout> [--check]');
const root = resolve(checkout);
const assets = new URL('../../app/assets/bundled_grammars/', import.meta.url);
const output = new URL('./fixtures/lng-03/snippet-languages.json', import.meta.url);
const manifest = new URL('../../docs/plans/vscode-builtin-manifests.json', import.meta.url);
const catalog = JSON.parse(await readFile(new URL('catalog.json', assets), 'utf8'));
assert.equal(execFileSync('git', ['-C', root, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), catalog.sourceRef);

const requireReference = createRequire(resolve(root, 'package.json'));
const textmate = requireReference('vscode-textmate');
const oniguruma = requireReference('vscode-oniguruma');
const wasm = await readFile(requireReference.resolve('vscode-oniguruma/release/onig.wasm'));
await oniguruma.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength));

const declarations = [...catalog.grammars].sort((a, b) => a.registrationIndex - b.registrationIndex);
const byScope = new Map(declarations.map(row => [row.scopeName, row]));
const languages = new Map();
for (const row of declarations) {
  for (const id of [row.language, ...Object.values(row.embeddedLanguages)]) {
    if (id && !languages.has(id)) languages.set(id, languages.size + 1);
  }
}
assert.ok(languages.size < 256);
const languageName = new Map([...languages].map(([id, encoded]) => [encoded, id]));
const inventory = JSON.parse(await readFile(manifest, 'utf8'));
const namedLanguages = new Set(inventory.manifests.flatMap(entry => entry.languages)
  .filter(language => !Array.isArray(language.aliases) || language.aliases.length)
  .map(language => language.id));
const fence = String.fromCharCode(96).repeat(3);
const cases = [
  ['html', ['<div>🦀</div>', '<script>', 'const jsCode = 1;', '', '</script>', '<style>', '  p { color: red; }', '</style>', '<p>end</p>'],
    [[0, 1], [2, 7], [2, 17], [3, 0], [4, 1], [6, 9], [8, 3]]],
  ['markdown', ['# Outside 🦀', fence + 'js', 'const markdownCode = 1;', '', fence, 'Back to **Markdown**', fence + 'unknown', 'unknown language', fence],
    [[0, 3], [2, 8], [3, 0], [4, 0], [5, 4], [7, 4]]],
  ['typescriptreact', ['const jsx = <div>{renderContent()}</div>;'],
    [[0, 3], [0, 21], [0, 38]]],
];

const rows = [];
for (const [language, lines, carets] of cases) {
  const primary = declarations.findLast(row => row.language === language);
  const embedded = { ...primary.embeddedLanguages };
  for (const row of declarations.filter(row => row.injectTo.includes(primary.scopeName))) {
    Object.assign(embedded, row.embeddedLanguages);
  }
  const registry = new textmate.Registry({
    onigLib: Promise.resolve({
      createOnigScanner: oniguruma.createOnigScanner,
      createOnigString: oniguruma.createOnigString,
    }),
    loadGrammar: async scope => {
      const row = byScope.get(scope);
      if (!row) return null;
      const file = basename(row.asset);
      return textmate.parseRawGrammar(await readFile(new URL(file, assets), 'utf8'), file);
    },
    getInjections: scope => declarations.flatMap(row => row.injectTo
      .filter(target => scope === target || scope.startsWith(target + '.'))
      .map(target => [target, row.scopeName]))
      .sort(([a], [b]) => a.length - b.length)
      .map(([, injector]) => injector),
  });
  const grammar = await registry.loadGrammarWithConfiguration(
    primary.scopeName, languages.get(language),
    { embeddedLanguages: Object.fromEntries(Object.entries(embedded)
      .map(([scope, id]) => [scope, languages.get(id)])) },
  );
  let stack = textmate.INITIAL;
  let offset = 0;
  const positions = [];
  for (const [lineIndex, line] of lines.entries()) {
    const result = grammar.tokenizeLine2(line, stack);
    assert.equal(result.stoppedEarly, false);
    stack = result.ruleStack;
    for (const [, column] of carets.filter(([index]) => index === lineIndex)) {
      assert.ok(column <= line.length);
      let token = 0;
      while (result.tokens[token + 2] <= column) token += 2;
      const tokenLanguage = languageName.get(result.tokens[token + 1] & 255);
      positions.push({
        offset: offset + column,
        expected: namedLanguages.has(tokenLanguage) ? tokenLanguage : language,
      });
    }
    offset += line.length + 2;
  }
  registry.dispose();
  rows.push({ language, source: lines.join('\r\n'), positions });
}
const generated = JSON.stringify({ sourceRef: catalog.sourceRef, rows }, null, 2) + '\n';
if (option === '--check') {
  assert.equal((await readFile(output, 'utf8')).replaceAll('\r\n', '\n'), generated);
} else {
  await writeFile(output, generated);
}
console.log(`Verified ${rows.flatMap(row => row.positions).length} cursor language cases.`);
