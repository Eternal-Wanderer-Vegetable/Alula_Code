import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, relative, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-01.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), revision);

const fromReference = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { RipgrepTextSearchEngine } = await fromReference(
  'workbench/services/search/node/ripgrepTextSearchEngine.js',
);
const { isMultilineRegexSource } = await fromReference('editor/common/model/textModelSearch.js');
const { CancellationToken } = await fromReference('base/common/cancellation.js');
const { URI } = await fromReference('base/common/uri.js');
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-01/search.json', import.meta.url), 'utf8'));
const root = await mkdtemp(join(tmpdir(), 'alula-src-01-'));


try {
  for (const [file, text] of Object.entries(fixture.files)) {
    await writeFile(join(root, file), text);
  }

  for (const test of fixture.cases) {
    const result = { matches: {}, context: {} };
    const engine = new RipgrepTextSearchEngine({ appendLine() {} });
    const pattern = test.query;
    const isRegExp = test.isRegExp ?? false;
    try {
      // The workbench validates JavaScript regex syntax before calling the provider.
      if (isRegExp) new RegExp(pattern, 'u');
      await engine.provideTextSearchResultsWithRgOptions({
        pattern,
        isRegExp,
        isCaseSensitive: test.caseSensitive ?? false,
        isWordMatch: test.wholeWord ?? false,
        isMultiline: pattern.includes('\n') || (isRegExp && isMultilineRegexSource(pattern)),
      }, {
        folderOptions: {
          folder: URI.file(root),
          includes: [],
          excludes: [],
          useIgnoreFiles: { local: true, parent: false, global: false },
        },
        previewOptions: { matchLines: 100, charsPerLine: 1000 },
        surroundingContext: test.contextLines ?? 0,
      }, {
        report(event) {
          const path = relative(root, event.uri.fsPath).replaceAll('\\', '/');
          if (event.ranges) {
            const ranges = result.matches[path] ??= [];
            for (const { sourceRange: { start, end } } of event.ranges) {
              ranges.push([start.line + 1, start.character, end.line + 1, end.character]);
            }
          } else {
            (result.context[path] ??= []).push([event.lineNumber, event.text]);
          }
        },
      }, CancellationToken.None);
    } catch (error) {
      if (!test.expected.error) throw error;
      assert(error instanceof SyntaxError, test.id);
      result.error = true;
    }
    assert.deepEqual(result, test.expected, test.id);
  }
  console.log(`SRC-01: ${fixture.cases.length} Code-OSS cases passed`);
} finally {
  await rm(root, { recursive: true, force: true });
}
