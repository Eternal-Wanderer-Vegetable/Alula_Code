// Replay only the pinned fixtures. Assertions compare full documents after Alula edits.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import ts from '../../app/native/tsserver/typescript/lib/typescript.js';
import { executeEmmet } from '../../scripts/html-language-server/emmet_engine.mjs';

const cases = [];
const digests = {
  updateImageSize: '68b6a0ae9624505715f12207179ae421cb64104293ebdea1fdb0bbdf7cd0b0f6',
  evaluateMathExpression: '53af5233ef81a70cb5cb1bcba283c51b8deb6a54c84f19982cb8b8ca2b3e07c9',
  reflectCssValue: '88bfa35ff217e42c7b59535b6258ae2f48006911c49762c2992c5e9a42e63abb',
};
for (const [name, digest] of Object.entries(digests)) {
  const path = join(process.argv[2], 'extensions/emmet/src/test', name + '.test.ts');
  const code = readFileSync(path, 'utf8').replaceAll('\r\n', '\n');
  assert.equal(createHash('sha256').update(code).digest('hex'), digest);
  let perform;
  const api = {
    Position: class {
      constructor(line, character) { this.coords = [line, character]; }
    },
    Selection: class {
      constructor(...args) { this.coords = args.flatMap(arg => arg.coords ?? arg); }
    },
    [name]: () => perform(),
    withRandomFileEditor(source, extension, run) {
      let result = source;
      const document = { getText: () => result };
      const editor = { document, set selection(value) { this.selections = [value]; } };
      function offset(line, col) {
        return source.split('\n').slice(0, line).reduce((n, text) => n + text.length + 1, col);
      }
      perform = async () => {
        const selections = editor.selections.map(({ coords: [a, b, c, d] }) => ({
          start: offset(a, b), end: offset(c, d),
        }));
        const edits = await executeEmmet({
          source, language: extension.replace(/^\./, ''), selections,
          mode: name === 'reflectCssValue' ? 'reflectCSSValue' : name,
        });
        for (const { start, end, text } of edits.toReversed()) {
          result = result.slice(0, start) + text + result.slice(end);
        }
      };
      return run(editor, document);
    },
  };
  const js = ts.transpileModule(code, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  new Function('exports', 'require', 'suite', 'test', 'teardown', js)(
    {}, id => id === 'assert' ? assert : api, (_, fn) => fn(),
    (title, run) => cases.push({ title, run }), () => {});
}
assert.equal(cases.length, 13);
for (const { title, run } of cases) {
  await run();
  console.log('PASS', title);
}
