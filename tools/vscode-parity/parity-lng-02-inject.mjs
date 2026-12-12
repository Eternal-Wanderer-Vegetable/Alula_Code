import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { basename, resolve } from 'node:path';

const [checkout] = process.argv.slice(2);
assert.ok(checkout, 'Pass the pinned Code-OSS checkout with its lockfile dependencies installed.');
const assets = resolve('app/assets/bundled_grammars');
const readJson = async (file) => JSON.parse(await readFile(file, 'utf8'));
const catalog = await readJson(resolve(assets, 'catalog.json'));
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), catalog.sourceRef);

const requireReference = createRequire(resolve(checkout, 'package.json'));
const textmate = requireReference('vscode-textmate');
const oniguruma = requireReference('vscode-oniguruma');
const wasm = await readFile(requireReference.resolve('vscode-oniguruma/release/onig.wasm'));
await oniguruma.loadWASM(wasm.buffer.slice(wasm.byteOffset, wasm.byteOffset + wasm.byteLength));

const declarations = [...catalog.grammars].sort((a, b) => a.registrationIndex - b.registrationIndex);
const byScope = new Map(declarations.map((entry) => [entry.scopeName, entry]));
const languages = new Map([['html', 1], ['markdown', 2]]);
for (const { embeddedLanguages } of declarations) {
  for (const id of Object.values(embeddedLanguages)) {
    if (!languages.has(id)) languages.set(id, languages.size + 1);
  }
}
const languageNames = new Map([...languages].map(([name, id]) => [id, name]));
const tokenTypes = { other: 0, comment: 1, string: 2, regex: 3 };
const typeNames = ['Other', 'Comment', 'String', 'RegEx'];

async function tokenize(language, missingScope, snapshots) {
  const root = declarations.findLast((entry) => entry.language === language);
  const embedded = { ...root.embeddedLanguages };
  for (const entry of declarations.filter((entry) => entry.injectTo.includes(root.scopeName))) {
    Object.assign(embedded, entry.embeddedLanguages);
  }
  const registry = new textmate.Registry({
    onigLib: Promise.resolve({
      createOnigScanner: oniguruma.createOnigScanner,
      createOnigString: oniguruma.createOnigString,
    }),
    loadGrammar: async (scope) => {
      if (scope === missingScope) return null;
      const entry = byScope.get(scope);
      if (!entry) return null;
      const file = resolve(assets, basename(entry.asset));
      return textmate.parseRawGrammar(await readFile(file, 'utf8'), file);
    },
    getInjections: (scope) => declarations
      .flatMap((entry) => entry.injectTo
        .filter((target) => scope === target || scope.startsWith(target + '.'))
        .map((target) => [target, entry.scopeName]))
      .sort(([a], [b]) => a.length - b.length)
      .map(([, injector]) => injector),
  });
  const grammar = await registry.loadGrammarWithConfiguration(root.scopeName, languages.get(language), {
    embeddedLanguages: Object.fromEntries(Object.entries(embedded).map(([scope, id]) => [scope, languages.get(id)])),
    tokenTypes: Object.fromEntries(Object.entries(root.tokenTypes).map(([scope, type]) => [scope, tokenTypes[type]])),
  });
  const cases = [];
  for (const [name, source] of snapshots) {
    let state = textmate.INITIAL;
    let offset = 0;
    const tokens = [];
    for (const raw of source.match(/[^\n]*\n|[^\n]+$/g) ?? []) {
      const line = raw.replace(/\r?\n$/, '');
      const scopes = grammar.tokenizeLine(line, state);
      const encoded = grammar.tokenizeLine2(line, state);
      assert.equal(scopes.stoppedEarly || encoded.stoppedEarly, false);
      state = scopes.ruleStack;
      let binaryIndex = 0;
      for (const { startIndex, endIndex, scopes: stack } of scopes.tokens) {
        const end = Math.min(endIndex, line.length);
        if (startIndex >= end) continue;
        while (encoded.tokens[binaryIndex + 2] <= startIndex) binaryIndex += 2;
        assert.ok(!(encoded.tokens[binaryIndex + 2] < end), name);
        const metadata = encoded.tokens[binaryIndex + 1];
        tokens.push([offset + startIndex, offset + end, stack,
          languageNames.get(metadata & 255), typeNames[(metadata >>> 8) & 3]]);
      }
      offset += raw.length;
    }
    cases.push({ name, source, tokens });
  }
  registry.dispose();
  return { language, scope: root.scopeName, missingScope, cases };
}

const html = '\ufeff<div data-x="🦀">\r\n<script>\r\n  const x = "ok";\r\n</script>\r\n<style>\r\n  div { color: red; }\r\n</style>\r\n<script></script><style></style>\r\n<p>after</p>\r\n<p>stable</p>\r\n';
const md = '# Start 🦀\r\n\r\nMath $x^2$ and `$code$`.\r\n\r\n$$\r\ny = 2\r\n$$\r\n\r\n```math\r\nz = 3\r\n```\r\n\r\n> ```js\r\n> const x = 1;\r\n> ```\r\n\r\n```html\r\n<style>div { color: red; }</style>\r\n```\r\n\r\n```js\r\n```\r\n\r\nAfter **bold**.\r\n\r\nStable.\r\n';
const groups = [
  await tokenize('html', null, [
    ['script-style-and-empty', html],
    ['script-opener-edit', html.replace('<script>\r\n', '<aside>\r\n')],
    ['unclosed-style', html.replace('</style>\r\n', '')],
    ['restored-html', html],
  ]),
  await tokenize('markdown', null, [
    ['math-and-nested-fences', md],
    ['math-close-edit', md.replace('\r\n$$\r\n\r\n```math', '\r\n$\r\n\r\n```math')],
    ['restored-math', md],
    ['unclosed-fence', '# Start\n```js\nconst x = 1;\nAfter **bold**.\n'],
    ['unknown-fence', '# Start\n```unknown\nconst x = 1;\n```\nAfter **bold**.\n'],
  ]),
  await tokenize('html', 'source.css', [['missing-css', html]]),
  await tokenize('markdown', 'text.html.markdown.math', [['missing-math', md]]),
];
const header = JSON.stringify({
  sourceRef: catalog.sourceRef,
  vscodeTextmate: requireReference('vscode-textmate/package.json').version,
  vscodeOniguruma: requireReference('vscode-oniguruma/package.json').version,
}, null, 2).slice(0, -2);
const renderedGroups = groups.map(({ language, scope, missingScope, cases }) => [
  '    {',
  `      "language": ${JSON.stringify(language)},`,
  `      "scope": ${JSON.stringify(scope)},`,
  `      "missingScope": ${JSON.stringify(missingScope)},`,
  '      "cases": [',
  cases.map(({ name, source, tokens }) => [
    '        {',
    `          "name": ${JSON.stringify(name)},`,
    `          "source": ${JSON.stringify(source)},`,
    '          "tokens": [',
    tokens.map((token) => `            ${JSON.stringify(token)}`).join(',\n'),
    '          ]',
    '        }',
  ].join('\n')).join(',\n'),
  '      ]',
  '    }',
].join('\n'));
console.log(`${header},\n  "groups": [\n${renderedGroups.join(',\n')}\n  ]\n}`);
