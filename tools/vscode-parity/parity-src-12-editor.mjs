import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { registerHooks } from 'node:module';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-12-editor.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
registerHooks({
  resolve(specifier, context, next) {
    if (specifier.endsWith('.css')) return { url: 'data:text/javascript,', shortCircuit: true };
    return next(specifier, context);
  },
});
globalThis.document = {
  createElement: () => ({ style: {}, classList: { add() {}, remove() {} }, appendChild() {} }),
  addEventListener() {}, removeEventListener() {}, querySelectorAll: () => [],
};
globalThis.window = Object.assign(new EventTarget(), {
  location: new URL('http://localhost'), document: globalThis.document,
});
globalThis.HTMLElement = class {};
globalThis.UIEvent = class extends globalThis.Event {};
globalThis.customElements = { get() {}, define() {} };
const load = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { Range } = await load('editor/common/core/range.js');
const { URI } = await load('base/common/uri.js');
const {
  parseSerializedSearchEditor, serializeSearchConfiguration, serializeSearchResultForEditor,
} = await load('workbench/contrib/searchEditor/browser/searchEditorSerialization.js');
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-12/search-editor.json', import.meta.url), 'utf8'));
const temp = await mkdtemp(join(tmpdir(), 'alula-src12-ref-'));
try {
  const source = join(temp, fixture.relative);
  await writeFile(source, fixture.source);
  const sourceLines = (await readFile(source, 'utf8')).split('\r\n');
  const file = {
    resource: URI.file(source),
    textMatches: () => [{
      range: () => new Range(2, 8, 3, 5),
      rangeInPreview: () => new Range(1, 8, 2, 5),
      fullPreviewLines: () => sourceLines.slice(1, 3),
    }],
    context: new Map([[1, sourceLines[0]], [4, sourceLines[3]]]),
  };
  const results = {
    query: {
      contentPattern: { pattern: fixture.query, isRegExp: true, isCaseSensitive: true },
      userDisabledExcludesAndIgnoreFiles: true,
    },
    count: () => 1,
    fileCount: () => 1,
    folderMatches: () => [{ allDownstreamFileMatches: () => [file] }],
  };
  const { text, config, matchRanges } = serializeSearchResultForEditor(
    results, fixture.include, fixture.exclude, fixture.contextLines, () => fixture.relative, 'default');
  assert.equal(text, fixture.body);
  assert.equal(matchRanges[0].startColumn, 13);
  const filename = join(temp, 'saved.code-search');
  await writeFile(filename, serializeSearchConfiguration(config) + '\n' + text);
  const reopened = parseSerializedSearchEditor(await readFile(filename, 'utf8'));
  assert.equal(reopened.text, fixture.body);
  assert.equal(reopened.config.query, fixture.query);
  assert.equal(reopened.config.filesToInclude, fixture.include);
  assert.equal(reopened.config.filesToExclude, fixture.exclude);
  assert.equal(reopened.config.contextLines, fixture.contextLines);
  assert.equal(reopened.config.useExcludeSettingsAndIgnoreFiles, false);
  assert.throws(() => parseSerializedSearchEditor('# Query: bad\\q\n\n'), /backslashes/);
  console.log({ query: reopened.config.query, utf16PreviewColumn: matchRanges[0].startColumn,
    contextLines: reopened.config.contextLines, invalidEscapeRejected: true });
} finally {
  await rm(temp, { recursive: true, force: true });
}
