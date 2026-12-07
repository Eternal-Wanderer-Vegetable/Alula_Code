import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-09-replace.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const load = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { ReplacePattern } = await load('workbench/services/search/common/replace.js');
const cases = JSON.parse(await readFile(new URL('./fixtures/src-09/replace.json', import.meta.url), 'utf8'));

for (const test of cases) {
  const source = test.source.replaceAll('\r\n', '\n');
  const pattern = new ReplacePattern(test.replacement, {
    pattern: test.query,
    isRegExp: test.type === 'regex',
    isCaseSensitive: test.caseSensitive,
    isMultiline: true,
  });
  const finder = new RegExp(pattern.regExp.source, pattern.regExp.flags + 'g');
  const matches = [...source.matchAll(finder)];
  assert(matches.length > 1);
  const edits = matches.map(match => {
    const replacement = pattern.getReplaceString(match[0], test.preserveCase);
    assert.notEqual(replacement, null);
    return { start: match.index, end: match.index + match[0].length, replacement };
  });
  const apply = selected => selected.toReversed().reduce((text, edit) =>
    text.slice(0, edit.start) + edit.replacement + text.slice(edit.end), source);
  assert.equal(apply(edits.slice(0, 1)), test.single);
  assert.equal(apply(edits), test.all);
  console.log({ type: test.type, preserveCase: test.preserveCase, edits: edits.length,
    firstUtf16Offset: edits[0].start });
}
