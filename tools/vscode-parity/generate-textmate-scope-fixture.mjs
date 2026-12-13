import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { createRequire } from 'node:module';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [reference, option, ...args] = process.argv.slice(2);
const colorize = option === '--colorize';
const validOptions = colorize
  ? args.length === 2
  : args.length === 0 && (option === undefined || option === '--check');
assert.ok(reference && validOptions,
  'Usage: node tools/vscode-parity/generate-textmate-scope-fixture.mjs <built Code-OSS checkout> [--check | --colorize <samples.json> <output.json>]');
const root = resolve(reference);
const fixture = new URL('../../app/test/fixtures/textmate_scope_themes.json', import.meta.url);
const inventory = new URL('../../docs/plans/vscode-builtin-manifests.json', import.meta.url);
const { sourceRef } = JSON.parse(await readFile(inventory, 'utf8'));
const git = (...args) => execFileSync('git', ['-C', root, ...args], { encoding: 'utf8' });
assert.equal(git('rev-parse', 'HEAD').trim(), sourceRef);
const source = path => git('show', `${sourceRef}:${path}`);
const load = path => import(pathToFileURL(join(root, 'out', path)));
const require = createRequire(join(root, 'package.json'));
const { Registry, parseRawGrammar } = require('vscode-textmate');
const onig = require('vscode-oniguruma');
const [{ ExtensionData }, { ColorThemeData }, { URI }, { Color }] = await Promise.all([
  load('vs/workbench/services/themes/common/workbenchThemeService.js'),
  load('vs/workbench/services/themes/common/colorThemeData.js'),
  load('vs/base/common/uri.js'),
  load('vs/base/common/color.js'),
]);

const extensionRoot = 'extensions/rust';
const manifest = JSON.parse(source(extensionRoot + '/package.json'));
const grammarEntry = manifest.contributes.grammars.find(grammar => grammar.language === 'rust');
const grammarPath = extensionRoot + '/' + grammarEntry.path.replace(/^\.\//, '');
await onig.loadWASM(await readFile(require.resolve('vscode-oniguruma/release/onig.wasm')));
const registry = new Registry({
  onigLib: Promise.resolve({
    createOnigScanner: onig.createOnigScanner,
    createOnigString: onig.createOnigString,
  }),
  loadGrammar: async scope => scope === grammarEntry.scopeName
    ? parseRawGrammar(source(grammarPath), grammarPath)
    : null,
});
const grammar = await registry.loadGrammar(grammarEntry.scopeName);
assert.ok(grammar);

async function loadTheme(folder, id) {
  const prefix = 'extensions/' + folder;
  const pkg = JSON.parse(source(prefix + '/package.json'));
  const item = pkg.contributes.themes.find(theme => theme.id === id);
  assert.ok(item, id);
  const theme = ColorThemeData.fromExtensionTheme(
    { ...item, label: id }, URI.file(join(root, prefix, item.path)),
    ExtensionData.fromName(pkg.publisher, pkg.name, true),
  );
  const rootUri = URI.file(root).path + '/';
  await theme.ensureLoaded({
    readExtensionResource: async location => {
      assert.ok(location.path.startsWith(rootUri + prefix + '/'));
      return source(location.path.slice(rootUri.length));
    },
  });
  return theme;
}

const themes = await Promise.all([
  loadTheme('theme-defaults', 'Dark+'),
  loadTheme('theme-monokai', 'Monokai'),
]);
if (colorize) {
  const { generateColorize } = await import('./generate-textmate-colorize.mjs');
  await generateColorize({
    samplesPath: args[0], outputPath: args[1], sourceRef, source, Registry, parseRawGrammar,
    onigLib: Promise.resolve({
      createOnigScanner: onig.createOnigScanner,
      createOnigString: onig.createOnigString,
    }),
    themes, themeResult: (theme, scopes) => result(theme, scopes).slice(0, 5),
  });
  process.exit(0);
}
const probe = ColorThemeData.createLoadedEmptyTheme('probe', 'probe');
const probeRules = [
  { scope: 'entity.name', settings: { foreground: '#110000' } },
  { scope: 'entity.name.function.rust', settings: { foreground: '#220000', fontStyle: 'italic' } },
  { scope: 'meta.function.definition.rust entity.name.function.rust', settings: { foreground: '#330000', fontStyle: 'bold underline strikethrough' } },
  { scope: 'entity.name.function.rust', settings: { foreground: '#440000' } },
  { scope: ['comment.block', 'meta.function.definition.rust entity.name.function.rust'], settings: { fontStyle: '' } },
  { scope: 'source.rust (constant.language.bool | string.quoted) -punctuation.definition', settings: { foreground: '#005500', fontStyle: 'italic underline' } },
  { scope: 'Rust source.never', settings: { foreground: '#660000' } },
  { scope: 'keyword.other.rust storage.type.rust, keyword.control.rust', settings: { foreground: '#770000' } },
  { scope: 'R:keyword.control.rust, L:constant.numeric.rust', settings: { fontStyle: 'strikethrough' } },
];
probe.themeTokenColors = probeRules;

function result(theme, scopes) {
  const definitions = {};
  const style = theme.resolveScopes([scopes], definitions);
  const ruleIndex = rule => rule ? theme.themeTokenColors.indexOf(rule) : null;
  return [
    style?.foreground ? Color.Format.CSS.formatHexA(style.foreground, true).toLowerCase() : null,
    style?.bold ?? null, style?.italic ?? null,
    style?.underline ?? null, style?.strikethrough ?? null,
    ruleIndex(definitions.foreground), ruleIndex(definitions.bold),
  ];
}

const lines = ['\uFEFF// 🦀 theme', 'fn demo() {', '    let s = "😀";', '    if true { return; }', '}', ''];
let state;
let base = 0;
const rows = [];
for (const line of lines) {
  const { tokens, ruleStack } = grammar.tokenizeLine(line, state);
  state = ruleStack;
  for (const { startIndex, endIndex, scopes } of tokens) {
    const end = Math.min(endIndex, line.length);
    if (startIndex >= end) continue;
    rows.push([
      base + startIndex, base + end, line.slice(startIndex, end), scopes,
      ...[...themes, probe].map(theme => result(theme, scopes)),
    ]);
  }
  base += line.length + 2;
}
const header = {
  sourceRef, grammarPath, source: lines.join('\r\n'),
  themes: themes.map(theme => theme.settingsId),
  probeRules,
};
const output = JSON.stringify(header, null, 2).slice(0, -2)
  + ',\n  "tokens": [\n' + rows.map(row => '    ' + JSON.stringify(row)).join(',\n')
  + '\n  ]\n}\n';
if (option === '--check') {
  const onDisk = (await readFile(fixture, 'utf8')).replaceAll('\r\n', '\n');
  assert.ok(onDisk === output, 'The pinned TextMate scope fixture is out of date.');
} else {
  await writeFile(fixture, output);
}
console.log(`Compared ${rows.length} grammar tokens with ${themes.length} bundled themes and selector probes.`);

const jsoncFixture = new URL('../../app/test/fixtures/editor_textmate_customizations.json', import.meta.url);
const jsoncGrammarPath = 'extensions/json/syntaxes/JSONC.tmLanguage.json';
const jsoncScope = 'source.json.comments';
const jsoncRegistry = new Registry({
  onigLib: Promise.resolve({
    createOnigScanner: onig.createOnigScanner,
    createOnigString: onig.createOnigString,
  }),
  loadGrammar: async scope => scope === jsoncScope
    ? parseRawGrammar(source(jsoncGrammarPath), jsoncGrammarPath)
    : null,
});
const jsoncGrammar = await jsoncRegistry.loadGrammar(jsoncScope);
assert.ok(jsoncGrammar);
const jsoncText = [
  '{',
  '  // 🦀 record',
  '  "outer": {',
  '    "label": "🌕a\\n",',
  '    /* nested */',
  '    "value": 42,',
  '    "flag": true',
  '  }',
  '}',
  '',
].join('\n');
const editedJsonc = jsoncText.replace('/* nested */', '/* nested ');
const nestedNumber = 'meta.structure.dictionary.value.json.comments constant.numeric.json.comments';
const tokenCustomizations = {
  comments: { foreground: '#217f78', fontStyle: 'italic' },
  strings: '#b64b5c',
  numbers: '#98a941',
  keywords: '#bea020',
  types: '#308bc8',
  functions: '#e25183',
  variables: '#9b78c4',
  textMateRules: [
    { scope: nestedNumber, settings: { foreground: '#219567', fontStyle: 'bold underline' } },
    { scope: ['constant.character.escape.json.comments'], settings: { foreground: '#ac41bc', fontStyle: 'italic' } },
  ],
  '[Mono*]': {
    textMateRules: [
      { scope: nestedNumber, settings: { foreground: '#df8444', fontStyle: 'strikethrough' } },
    ],
  },
  '[Monokai]': {
    comments: { foreground: '#ca943d', fontStyle: 'underline' },
    textMateRules: [
      { scope: nestedNumber, settings: { fontStyle: 'italic strikethrough' } },
    ],
  },
};

function jsoncState(theme, text, customizations) {
  theme.setCustomTokenColors(customizations);
  jsoncRegistry.setTheme({ settings: theme.tokenColors });
  const colorMap = jsoncRegistry.getColorMap();
  const probes = ['record', 'outer', 'label', '🌕a', '\\n', 'nested', '42', 'true']
    .map(marker => ({ marker, offset: text.indexOf(marker) }));
  let lineOffset = 0;
  let scopeState;
  let styleState;
  const rows = [];
  for (const line of text.split('\n')) {
    const scopes = jsoncGrammar.tokenizeLine(line, scopeState);
    const styles = jsoncGrammar.tokenizeLine2(line, styleState);
    scopeState = scopes.ruleStack;
    styleState = styles.ruleStack;
    for (const { marker, offset } of probes) {
      const column = offset - lineOffset;
      if (column < 0 || column >= line.length) continue;
      const token = scopes.tokens.find(item => item.startIndex <= column && item.endIndex > column);
      assert.ok(token, marker);
      let index = 0;
      while (index + 2 < styles.tokens.length && styles.tokens[index + 2] <= column) index += 2;
      const metadata = styles.tokens[index + 1];
      rows.push({
        marker, offset, scopes: token.scopes,
        foreground: colorMap[(metadata >>> 15) & 0x1ff].toLowerCase(),
        fontStyle: (metadata >>> 11) & 0xf,
      });
    }
    lineOffset += line.length + 1;
  }
  assert.equal(rows.length, probes.length);
  return rows;
}

const jsoncOutput = JSON.stringify({
  sourceRef,
  grammarPath: jsoncGrammarPath,
  text: jsoncText,
  edited: editedJsonc,
  customizations: tokenCustomizations,
  dark: jsoncState(themes[0], jsoncText, tokenCustomizations),
  monokai: jsoncState(themes[1], jsoncText, tokenCustomizations),
  editedMonokai: jsoncState(themes[1], editedJsonc, tokenCustomizations),
  clearedMonokai: jsoncState(themes[1], editedJsonc, {}),
}, null, 2) + '\n';
if (option === '--check') {
  assert.equal((await readFile(jsoncFixture, 'utf8')).replaceAll('\r\n', '\n'), jsoncOutput,
    'The pinned editor customization fixture is out of date.');
} else {
  await writeFile(jsoncFixture, jsoncOutput);
}
console.log('Compared rendered JSONC styles with global, theme-specific, edited, and cleared settings.');
