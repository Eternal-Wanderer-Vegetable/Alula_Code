// Collect the first edit's expected text from the pinned extension tests.
// This adapter reads their fixtures; it does not emulate a VS Code window.
import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import ts from '../../app/native/tsserver/typescript/lib/typescript.js';
import { executeEmmet } from '../../scripts/html-language-server/emmet_engine.mjs';

const hashes = {
  tagActions: 'ada8cb330770b1c4d7d50127820b15638b9ea7436bba1476047d4369dcf7c60b',
  toggleComment: '69521f1eaa943e293ba8f107f0742abb9bb2a40dda74f72956da6dfd4521f89f',
  wrapWithAbbreviation: '637137b50a1780bc0a633d56bde4946d1cef4af4348cae5ae53180acd06f10a1',
};
const tests = [];
let fixture, editor, settings, commands;

class Selection {
  constructor(line, character, endLine, endCharacter) {
    this.points = [[line, character], [endLine, endCharacter]];
  }
}

const api = {
  Selection,
  ConfigurationTarget: { Global: 1 },
  workspace: {
    getConfiguration: () => ({
      inspect: () => undefined,
      async update(key, value) { settings[key] = value; },
    }),
  },
  withRandomFileEditor(source, language, callback) {
    editor = { document: { getText: () => source }, selections: [] };
    fixture = { source, language, settings: { ...settings } };
    return callback(editor, editor.document);
  },
  ok: assert.ok,
  strictEqual(actual, expected) {
    if (commands === 1 && typeof expected === 'string') fixture.expected = expected;
  },
};

for (const mode of ['wrapWithAbbreviation', 'removeTag', 'splitJoinTag', 'updateTag', 'toggleComment', 'mergeLines']) {
  api[mode] = async arg => {
    if (++commands > 1) return true;
    const lines = fixture.source.split('\n');
    function offset([line, col]) {
      return lines.slice(0, line).reduce((n, s) => n + s.length + 1, 0) + Math.min(col, lines[line].length);
    }
    const selections = editor.selections.map(({ points }) => {
      const [start, end] = points.map(offset).sort((a, b) => a - b);
      return { start, end };
    });
    Object.assign(fixture, { mode, input: arg?.abbreviation ?? arg, selections });
    return true;
  };
}

for (const [file, hash] of Object.entries(hashes)) {
  const path = join(process.argv[2], 'extensions/emmet/src/test', file + '.test.ts');
  const source = readFileSync(path, 'utf8').replaceAll('\r\n', '\n');
  assert.equal(createHash('sha256').update(source).digest('hex'), hash, path);
  const js = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const collect = new Function('exports', 'require', 'suite', 'test', 'teardown', js);
  collect({}, () => api, (_, fn) => fn(), (name, run) => {
    if (!name.startsWith('match tag')) tests.push({ name, run });
  }, () => {});
}

assert.equal(tests.length, 65);
const totals = {};
for (const { name, run } of tests) {
  settings = {};
  commands = 0;
  fixture = undefined;
  await run();
  assert.equal(typeof fixture?.expected, 'string', name);
  const { expected, ...request } = fixture;
  const rows = await executeEmmet(request);
  let result = request.source;
  let limit = result.length;
  for (const { start, end, text, template } of rows.toReversed()) {
    assert(0 <= start && start <= end && end <= limit, name);
    // These fixtures only use empty numbered fields and literal dollar signs.
    const value = text ?? template.replace(/(?<!\\)\$\{\d+\}/g, '').replace(/\\\$/g, '$');
    result = result.slice(0, start) + value + result.slice(end);
    limit = start;
  }
  assert.equal(result, expected, name);
  totals[request.mode] = (totals[request.mode] ?? 0) + 1;
}
console.log(JSON.stringify({ matched: tests.length, totals }));
