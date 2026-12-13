import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile, writeFile } from 'node:fs/promises';
import { posix, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [checkout, option] = process.argv.slice(2);
assert.ok(checkout && (option === undefined || option === '--check'),
  'Usage: node tools/vscode-parity/parity-lng-03-indent.mjs <built-fixed-checkout> [--check]');
const root = resolve(checkout);
const inventory = new URL('../../docs/plans/vscode-builtin-manifests.json', import.meta.url);
const fixture = new URL('./fixtures/lng-03/language-document-rules.json', import.meta.url);
const { sourceRef, manifests } = JSON.parse(await readFile(inventory, 'utf8'));
const git = (...args) => execFileSync('git', ['-C', root, ...args], { encoding: 'utf8' });
assert.equal(git('rev-parse', 'HEAD').trim(), sourceRef);
const load = path => import(pathToFileURL(resolve(root, 'out/vs', path)));
const [
  { parse },
  { LanguageConfigurationFileHandler },
  { LanguageConfigurationRegistry, ResolvedLanguageConfiguration },
  { getWordAtText },
  { computeRanges },
  { getReindentEditOperations },
  { LineTokens },
  { normalizeIndentation },
  { getInheritIndentForLine },
] = await Promise.all([
  load('base/common/json.js'),
  load('workbench/contrib/codeEditor/common/languageConfigurationExtensionPoint.js'),
  load('editor/common/languages/languageConfigurationRegistry.js'),
  load('editor/common/core/wordHelper.js'),
  load('editor/contrib/folding/browser/indentRangeProvider.js'),
  load('editor/contrib/indentation/common/indentation.js'),
  load('editor/common/tokens/lineTokens.js'),
  load('editor/common/core/misc/indentation.js'),
  load('editor/common/languages/autoIndent.js'),
]);

const registry = new LanguageConfigurationRegistry();
function configuration(language) {
  if (language === 'plaintext') return registry.getLanguageConfiguration(language);
  if (language === 'invalid') {
    const config = LanguageConfigurationFileHandler.extractValidConfig(language, {
      wordPattern: '[', indentationRules: { increaseIndentPattern: '(', decreaseIndentPattern: ')' },
    });
    return new ResolvedLanguageConfiguration(language, config);
  }
  for (const manifest of manifests) {
    const contribution = manifest.languages.find(row => row.id === language && row.configuration);
    if (!contribution) continue;
    const path = posix.join(posix.dirname(manifest.path), contribution.configuration);
    const config = LanguageConfigurationFileHandler.extractValidConfig(
      language, parse(git('show', `${sourceRef}:${path}`)),
    );
    return new ResolvedLanguageConfiguration(language, config);
  }
  return new ResolvedLanguageConfiguration(language, {});
}

const wordInputs = [
  ['html', 'data-cafe\u0301', 7], ['plaintext', 'data-cafe\u0301', 7],
  ['invalid', 'data-cafe\u0301', 7], ['bibtex', 'data-cafe\u0301', 7],
  ['css', '  .blue-green', 8], ['rust', '🦊a\u0301', 3],
];
const word = wordInputs.map(([language, text, caret]) => {
  const match = getWordAtText(caret + 1, configuration(language).getWordDefinition(), text, 0);
  return { language, text, caret, range: match ? [match.startColumn - 1, match.endColumn - 1] : null };
});

const enterInputs = [
  ['html', 4, '', '<main>', '</main>'],
  ['html', 3, '', '<main>', ''],
  ['html', 2, '', '<main>', '</main>'],
  ['rust', 4, '', 'fn main() {', '}'],
  ['rust', 4, '', '// left', 'ight'],
  ['plaintext', 4, '', '  text', ''],
  ['bibtex', 4, '', '  text', ''],
];
const enter = enterInputs.map(([language, strategy, previous, before, after]) => {
  const action = configuration(language).onEnter(strategy, previous, before, after) ?? null;
  const indent = before.match(/^\s*/)[0];
  const base = indent.slice(0, Math.max(0, indent.length - (action?.removeText ?? 0)));
  const append = action?.appendText ?? '';
  const needsTab = action?.indentAction === 1 || (action?.indentAction === 2 && !append);
  const inner = normalizeIndentation(base + (needsTab ? '\t' : '') + append, 2, true);
  const text = '\n' + inner + (action?.indentAction === 2 ? '\n' + base : '');
  return { language, strategy, previous, before, after, action, text, caret: inner.length + 1 };
});

function model(language, lines, tabSize = 2) {
  return {
    getLineCount: () => lines.length,
    getLineContent: line => lines[line - 1],
    getLineMaxColumn: line => lines[line - 1].length + 1,
    getLanguageId: () => language,
    getOptions: () => ({ tabSize, indentSize: tabSize, insertSpaces: true }),
    tokenization: {
      getLanguageId: () => language,
      getLanguageIdAtPosition: () => language,
      isCheapToTokenize: () => true,
      getLineTokens: line => LineTokens.createEmpty(lines[line - 1], {
        encodeLanguageId: () => 1, decodeLanguageId: () => language,
      }),
    },
  };
}

const foldingInputs = [
  ['html', ['<!-- #region card -->', 'body', '<!-- #endregion -->', 'next']],
  ['plaintext', ['block', '  entry', '', 'next']],
  ['python', ['if flag:', '  entry', '', 'next']],
];
const folding = foldingInputs.map(([language, lines]) => {
  const { offSide, markers } = configuration(language).foldingRules;
  const range = computeRanges(model(language, lines), !!offSide, markers);
  const ranges = Array.from({ length: range.length }, (_, i) =>
    [range.getStartLineNumber(i) - 1, range.getEndLineNumber(i) - 1]);
  return { language, lines, ranges };
});

const reindentInputs = [
  ['html', ['<main>', '<div>', 'cafe\u0301', '</div>', '</main>']],
  ['rust', ['fn main() {', 'if true {', 'go();', '}', '}']],
  ['plaintext', ['  sample', 'next']],
];
const reindent = reindentInputs.map(([language, lines]) => {
  const target = model(language, lines);
  const definitions = { getLanguageConfiguration: id => configuration(id) };
  const edits = getReindentEditOperations(target, definitions, 1, lines.length);
  const expectedLines = [...lines];
  for (const { range, text } of edits.reverse()) {
    const line = range.startLineNumber - 1;
    expectedLines[line] = expectedLines[line].slice(0, range.startColumn - 1) +
      text + expectedLines[line].slice(range.endColumn - 1);
  }
  return { language, lines, expectedLines };
});

const inheritedLanguage = 'rust';
const inheritedLines = ['fn main() {', '', '    '];
const inheritedResult = getInheritIndentForLine(
  4, model(inheritedLanguage, inheritedLines), inheritedLines.length + 1, true,
  { getLanguageConfiguration: id => configuration(id) },
);
assert.ok(inheritedResult);
const inherit = {
  language: inheritedLanguage,
  lines: inheritedLines,
  text: '\n' + normalizeIndentation(
    inheritedResult.indentation + (inheritedResult.action === 1 ? '\t' : ''), 2, true,
  ),
};

registry.dispose();
const generated = JSON.stringify({ sourceRef, word, enter, inherit, folding, reindent }, null, 2) + '\n';
if (option === '--check') {
  assert.equal((await readFile(fixture, 'utf8')).replaceAll('\r\n', '\n'), generated);
} else {
  await writeFile(fixture, generated);
}
console.log(`Verified ${word.length} word, ${enter.length + 1} Enter, ${folding.length} folding, and ${reindent.length} reindent cases.`);
