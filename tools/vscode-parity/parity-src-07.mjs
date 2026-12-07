import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { registerHooks } from 'node:module';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-07.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

// Evaluate the workbench modules without mounting their DOM or applying CSS.
globalThis.document = {
  head: { appendChild() {} },
  createElement: () => ({ append() {}, appendChild() {} }),
};
globalThis.window = Object.assign(new EventTarget(), {
  location: new URL('http://localhost'), document: globalThis.document,
});
globalThis.HTMLElement = class {};
globalThis.UIEvent = class extends globalThis.Event {};
globalThis.KeyboardEvent = class extends globalThis.Event {};
globalThis.customElements = { get() {}, define() {} };
registerHooks({
  load(url, context, next) {
    if (url.endsWith('.css')) return { format: 'module', source: '', shortCircuit: true };
    return next(url, context);
  },
});
const load = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const browser = 'workbench/contrib/search/browser';
const { SearchView } = await load(`${browser}/searchView.js`);
await load(`${browser}/searchActionsCopy.js`);
const { textSearchResultToMatches } = await load(`${browser}/searchTreeModel/match.js`);
const { FILE_MATCH_PREFIX } = await load(`${browser}/searchTreeModel/searchTreeCommon.js`);
const { NativeTextSearchManager } = await load('workbench/services/search/node/textSearchManager.js');
const { RipgrepTextSearchEngine } = await load('workbench/services/search/node/ripgrepTextSearchEngine.js');
const { QueryType } = await load('workbench/services/search/common/search.js');
const { SIDE_GROUP } = await load('workbench/services/editor/common/editorService.js');
const { CommandsRegistry } = await load('platform/commands/common/commands.js');
const { IClipboardService } = await load('platform/clipboard/common/clipboardService.js');
const { ILabelService } = await load('platform/label/common/label.js');
const { CancellationToken } = await load('base/common/cancellation.js');
const { URI } = await load('base/common/uri.js');
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-07/result-navigation.json', import.meta.url), 'utf8'));
const root = await mkdtemp(join(tmpdir(), 'alula-src07-ref-'));
const resource = URI.file(join(root, fixture.unicodeFile));
try {
  for (const [path, text] of Object.entries(fixture.files)) {
    await writeFile(join(root, path), text);
  }
  const engine = new RipgrepTextSearchEngine({ appendLine() {} });
  const manager = new NativeTextSearchManager({
    type: QueryType.Text,
    contentPattern: { pattern: fixture.query, isRegExp: true, isMultiline: true },
    folderQueries: [{ folder: URI.file(root) }],
    maxResults: 500,
  }, engine);
  const matches = [];
  const parent = { resource, id: () => FILE_MATCH_PREFIX + resource, matches: () => matches };
  let count = 0;
  await manager.search(batch => {
    for (const file of batch) {
      for (const entry of file.results ?? []) {
        count += entry.rangeLocations?.length ?? 0;
        if (file.resource.toString() === resource.toString() && entry.rangeLocations) {
          matches.push(...textSearchResultToMatches(entry, parent, false));
        }
      }
    }
  }, CancellationToken.None);
  assert.equal(count, 4);
  const rangeArray = range =>
    [range.startLineNumber, range.startColumn, range.endLineNumber, range.endColumn];
  assert.deepEqual(matches.map(match => rangeArray(match.range())), fixture.positions);
  assert.equal(matches[0].fullMatchText().replaceAll('\r\n', '\n'), fixture.selected);

  let clipboard;
  const clipboardAccessor = {
    get(service) {
      if (service === IClipboardService) return { writeText: value => { clipboard = value; } };
      if (service === ILabelService) return { getUriLabel: value => value.fsPath };
      throw new Error('Unexpected clipboard service');
    },
  };
  await CommandsRegistry.getCommand('search.action.copyMatch').handler(clipboardAccessor, matches[0]);
  assert.equal(clipboard.replaceAll('\r\n', '\n').replace(/\r$/, ''), fixture.clipboard);
  await CommandsRegistry.getCommand('search.action.copyPath').handler(clipboardAccessor, parent);
  assert.equal(clipboard, resource.fsPath);

  let selected = matches[0];
  const view = Object.create(SearchView.prototype);
  view.hasSearchResults = () => true;
  view.tree = {
    getSelection: () => [selected],
    navigate(item) {
      let index = matches.indexOf(item);
      return {
        first: () => matches[0],
        last: () => matches.at(-1),
        next: () => matches[++index],
        previous: () => matches[--index],
      };
    },
    setFocus() {},
    reveal() {},
    setSelection(items, event) {
      assert.equal(event.preserveFocus, false);
      [selected] = items;
    },
  };
  view.treeAccessibilityProvider = { getAriaLabel: () => undefined };
  await view.selectNextMatch();
  assert.equal(selected, matches[1]);
  await view.selectPreviousMatch();
  assert.equal(selected, matches[0]);

  view.viewModel = {
    isReplaceActive: () => false,
    searchResult: {
      getRangeHighlightDecorations: () => ({ removeHighlightRange() {} }),
    },
  };
  let openRequest;
  view.editorService = { async openEditor(input, group) { openRequest = { input, group }; } };
  await view.open(matches[0], false, true, true);
  assert.equal(openRequest.group, SIDE_GROUP);
  assert.equal(openRequest.input.resource, resource);
  assert.equal(openRequest.input.options.preserveFocus, false);
  assert.deepEqual(rangeArray(openRequest.input.options.selection), fixture.positions[0]);
  console.log('SRC-07: fixed Code-OSS UTF-16 selections, navigation, side opening and clipboard passed');
} finally {
  await rm(root, { recursive: true, force: true });
}
