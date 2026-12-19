// Control for two LNG-11 client decisions. No extension host, project writes or downloads.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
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
  ['/d.jsx', jsx.replace('b = <Foo>', 'b = <Bar>')],
  ['/e.jsx', 'export const element = /* 😀 */ <𐐀>'],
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
  const astral = service.getJsxClosingTagAtPosition('/e.jsx', files.get('/e.jsx').length);
  assert.equal(astral?.newText, '</𐐀>');
  console.log(JSON.stringify({ file: '/e.jsx', tag: astral.newText }));
  // The final entry in a real model change batch need not be the bottom
  // caret. Run the full pinned selector, including its choice of trigger.
  const load = file => import(pathToFileURL(join(ref, 'out/vs', file)));
  const { PieceTreeTextBufferBuilder } =
    await load('editor/common/model/pieceTreeTextBuffer/pieceTreeTextBufferBuilder.js');
  const { Range } = await load('editor/common/core/range.js');
  const { Range: EditorRange } = await load('workbench/api/common/extHostTypes/range.js');
  const { Position } = await load('workbench/api/common/extHostTypes/position.js');
  const { SnippetString } = await load('workbench/api/common/extHostTypes/snippetString.js');
  const { CancellationTokenSource } = await load('base/common/cancellation.js');
  const body = readFileSync(
    join(ref, 'extensions/typescript-language-features/src/languageFeatures/tagClosing.ts'),
    'utf8',
  );
  const ast = ts.createSourceFile('tagClosing.ts', body, ts.ScriptTarget.Latest, true);
  const tagClosing = ast.statements.find(s => ts.isClassDeclaration(s) && s.name?.text === 'TagClosing');
  const compiled = ts.transpileModule(tagClosing.getText(ast), {
    compilerOptions: { target: ts.ScriptTarget.ES2022 },
  }).outputText;
  for (const file of ['/c.tsx', '/d.jsx']) {
    const builder = new PieceTreeTextBufferBuilder();
    builder.acceptChunk(files.get(file).replaceAll('>', ''));
    const { textBuffer, disposable } = builder.finish().create(1);
    try {
      const { changes } = textBuffer.applyEdits([1, 2].map(line => ({
        range: new Range(line, 15, line, 15), text: '>',
      })), false, true);
      assert.equal([1, 2].map(n => textBuffer.getLineContent(n)).join('\n'), files.get(file));
      assert.deepEqual(changes.map(c => c.rangeOffset), [29, 14]);
      const contentChanges = changes.map(({ range, ...change }) => ({
        ...change,
        range: new EditorRange(range.startLineNumber - 1, range.startColumn - 1,
          range.endLineNumber - 1, range.endColumn - 1),
      }));
      const offset = p => textBuffer.getOffsetAt(p.line + 1, p.character + 1);
      const position = n => {
        const p = textBuffer.getPositionAt(n);
        return new Position(p.lineNumber - 1, p.column - 1);
      };
      for (const scenario of ['both', 'reversed', 'moved', 'stale']) {
        let listener, callback, trigger, inserted;
        const selections = offsets => offsets.map(n => ({ active: position(n) }));
        const document = {
          version: 1,
          getText: range => files.get(file).slice(offset(range.start), offset(range.end)),
        };
        const editor = {
          document, selections: selections(scenario === 'reversed' ? [31, 15] : [15, 31]),
          insertSnippet(snippet, positions) {
            inserted = { snippet: snippet.value, at: [positions].flat().map(offset) };
          },
        };
        const api = {
          workspace: { onDidChangeTextDocument: f => { listener = f; } },
          window: { activeTextEditor: editor }, TextDocumentChangeReason: { Undo: 1, Redo: 2 },
          CancellationTokenSource, Position, Range: EditorRange, SnippetString,
        };
        const TagClosing = Function('Disposable', 'vscode', 'typeConverters', 'setTimeout',
          compiled + '\nreturn TagClosing;')(
          class { dispose() {} }, api,
          { Position: { toFileLocationRequestArgs: (_, p) => offset(p) } },
          f => { callback = f; },
        );
        const client = new TagClosing({
          toOpenTsFilePath: () => file,
          async execute(method, at) {
            assert.equal(method, 'jsxClosingTag');
            trigger = at;
            if (scenario === 'moved') editor.selections = selections([31]);
            if (scenario === 'stale') document.version++;
            return { type: 'response', body: service.getJsxClosingTagAtPosition(file, at) };
          },
        });
        listener({ document, contentChanges });
        await callback();
        client.dispose();
        assert.equal(trigger, 15);
        const at = scenario === 'moved' ? [15] : scenario === 'reversed' ? [31, 15] : [15, 31];
        assert.deepEqual(inserted, scenario === 'stale' ? undefined : { snippet: '${0:}</Foo>', at });
        console.log(JSON.stringify({ file, scenario, changes: changes.map(c => c.rangeOffset), trigger, inserted }));
      }
    } finally {
      disposable.dispose();
    }
  }
} finally {
  service.dispose();
}
