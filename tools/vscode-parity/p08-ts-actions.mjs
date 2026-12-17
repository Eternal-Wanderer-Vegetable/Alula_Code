// Control for two LNG-11 client decisions. No extension host, project writes or downloads.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join, resolve } from 'node:path';
const ref = resolve(process.argv[2]);
assert.equal(
  execFileSync('git', ['-C', ref, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(),
  '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e',
);
const require = createRequire(import.meta.url);
const ts = require(resolve('app/native/tsserver/typescript/lib/typescript.js'));
const source = 'export function twice(x: number) { return x * 2; }\n';
const target = 'export const other = 1;\n';
const jsx = 'const a = <Foo>\nconst b = <Foo>';
const files = new Map([
  ['/a.ts', source + 'export const answer = twice(21);\n'],
  ['/b.ts', target],
  ['/c.tsx', jsx],
]);
const service = ts.createLanguageService({
  getCompilationSettings: () => ({
    noLib: true,
    allowNonTsExtensions: true,
    jsx: ts.JsxEmit.Preserve,
    target: ts.ScriptTarget.ES2022,
    module: ts.ModuleKind.ESNext,
  }),
  getScriptFileNames: () => Array.from(files.keys()),
  getScriptVersion: () => '1',
  getScriptSnapshot: (path) => (files.has(path) ? ts.ScriptSnapshot.fromString(files.get(path)) : undefined),
  getCurrentDirectory: () => '/',
  getDefaultLibFileName: () => '/lib.d.ts',
  fileExists: (path) => files.has(path),
  readFile: (path) => files.get(path),
  useCaseSensitiveFileNames: () => true,
  getNewLine: () => '\n',
});
try {
  const range = { pos: 0, end: source.length - 1 };
  const move = 'Move to file';
  for (const [allowTextChangesInNewFiles, interactive] of [
    [false, true],
    [true, false],
    [true, true],
  ]) {
    const actions = service.getApplicableRefactors(
      '/a.ts',
      range,
      { allowTextChangesInNewFiles },
      'invoked',
      undefined,
      interactive,
    );
    const offered = actions.some((group) =>
      group.actions.some((item) => item.name === move && !item.notApplicableReason),
    );
    console.log(JSON.stringify({ ts: ts.version, allowTextChangesInNewFiles, interactive, offered }));
    assert.equal(offered, interactive && allowTextChangesInNewFiles);
  }
  const result = service.getEditsForRefactor(
    '/a.ts',
    { newLineCharacter: '\n' },
    range,
    move,
    move,
    { allowTextChangesInNewFiles: true },
    { targetFile: '/b.ts' },
  );
  const after = {};
  for (const { fileName, textChanges } of result.edits) {
    let text = files.get(fileName);
    assert.equal(typeof text, 'string');
    for (const { span, newText } of textChanges.toReversed()) {
      text = text.slice(0, span.start) + newText + text.slice(span.start + span.length);
    }
    after[fileName] = text;
  }
  console.log(JSON.stringify({ after }));
  assert.match(after['/a.ts'], /import.*twice.*from.*\.\/b/);
  assert.match(after['/b.ts'], /export function twice/);
  const offsets = [jsx.indexOf('>') + 1, jsx.length];
  const tag = service.getJsxClosingTagAtPosition('/c.tsx', offsets[1]);
  assert.equal(tag?.newText, '</Foo>');
  // Run the pinned extension's insertion selector with two synthetic carets.
  const body = readFileSync(
    join(ref, 'extensions/typescript-language-features/src/languageFeatures/tagClosing.ts'),
    'utf8',
  );
  const ast = ts.createSourceFile('tagClosing.ts', body, ts.ScriptTarget.Latest, true);
  const method = ast.statements
    .filter(ts.isClassDeclaration)
    .flatMap((c) => Array.from(c.members))
    .find((m) => m.name?.getText(ast) === 'getInsertionPositions');
  const text = 'class Selector { ' + method.getText(ast) + ' }';
  const compiled = ts.transpileModule(text, {
    compilerOptions: { target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const selector = Function(compiled + '\nreturn new Selector();')();
  const pos = (offset) => ({ offset, isEqual: (p) => p.offset === offset });
  const editor = { selections: offsets.map((i) => ({ active: pos(i) })) };
  const both = selector.getInsertionPositions(editor, pos(offsets[1])).map((p) => p.offset);
  const single = selector.getInsertionPositions(editor, pos(0)).offset;
  assert.deepEqual(both, offsets);
  assert.equal(single, 0);
  console.log(JSON.stringify({ tag: tag.newText, both, single }));
} finally {
  service.dispose();
}
