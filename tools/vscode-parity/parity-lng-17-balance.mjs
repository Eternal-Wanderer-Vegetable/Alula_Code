// Read the pinned tests as sequences of actions and expected directed selections.
// The editor stub only captures the fixture. Every navigation step runs on Alula.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import ts from '../../app/native/tsserver/typescript/lib/typescript.js';
import { executeEmmet } from '../../scripts/html-language-server/emmet_engine.mjs';

const file = join(process.argv[2], 'extensions/emmet/src/test/editPointSelectItemBalance.test.ts');
const code = readFileSync(file, 'utf8').replaceAll('\r\n', '\n');
assert.equal(createHash('sha256').update(code).digest('hex'),
  '827711a9dbf2820fa938e1a764d039009f815cc43731477e3107dbfea4144ec2');

const tests = [];
let steps;
const api = {
  Selection: class {
    constructor(line, col, endLine, endCol) { this.coords = [line, col, endLine, endCol]; }
  },
  withRandomFileEditor(source, language, run) {
    steps.push({ source, language: language.replace(/^\./, '') });
    return run({
      set selections([first]) { this.selection = first; },
      set selection(value) { steps.push({ reset: value.coords }); },
      get selection() { return {}; },
    });
  },
  fetchEditPoint: direction => steps.push({ mode: direction + 'EditPoint' }),
  fetchSelectItem: direction => steps.push({ mode: direction === 'next' ? 'selectNextItem' : 'selectPrevItem' }),
  balanceIn: () => steps.push({ mode: 'balanceIn' }),
  balanceOut: () => steps.push({ mode: 'balanceOut' }),
  expect: (_, col, line, endCol = col, endLine = line) => steps.push({ check: [line, col, endLine, endCol] }),
};
const js = ts.transpileModule(code.slice(0, code.indexOf('function testSelection(')), {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
}).outputText;
new Function('exports', 'require', 'suite', 'test', 'teardown', 'testSelection', js)(
  {}, () => api, (_, fn) => fn(), (name, run) => tests.push({ name, run }), () => {}, api.expect);

let checks = 0;
for (const { name, run } of tests) {
  steps = [];
  await run();
  const { source, language } = steps.shift();
  const lines = source.split('\n');
  const offset = (line, col) => lines.slice(0, line).reduce((n, text) => n + text.length + 1, 0) + col;
  function range([line, col, last, end]) {
    const a = offset(line, col);
    const b = offset(last, end);
    return { start: Math.min(a, b), end: Math.max(a, b), reversed: a > b };
  }
  let selection;
  const stack = [];
  for (const { reset, mode, check } of steps) {
    if (reset) {
      selection = range(reset);
      stack.length = 0;
    } else if (check) {
      assert.deepEqual(selection, range(check), name + ' step ' + checks + ' expected ' + check);
      checks++;
    } else if (mode === 'balanceIn' && stack.length) {
      selection = stack.pop();
    } else {
      const [next] = await executeEmmet({ mode, source, language, selections: [selection] });
      if (mode === 'balanceOut' && next && (next.start !== selection.start || next.end !== selection.end)) {
        stack.push(selection);
      }
      selection = next ?? selection;
    }
  }
}
assert.equal(tests.length, 10);
console.log({ tests: tests.length, checks });
