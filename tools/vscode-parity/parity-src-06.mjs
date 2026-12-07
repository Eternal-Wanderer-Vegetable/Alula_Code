import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { registerHooks } from 'node:module';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-06.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

// Search data classes import browser modules transitively. No styles are used here.
globalThis.document = {
  head: { appendChild() {} },
  createElement: () => ({ append() {}, appendChild() {} }),
};
globalThis.window = {
  location: new URL('http://localhost'),
  document: globalThis.document,
};
globalThis.HTMLElement = class {};
globalThis.UIEvent = class extends globalThis.Event {};
globalThis.customElements = { get() {}, define() {} };
registerHooks({
  load(url, context, next) {
    if (url.endsWith('.css')) return { format: 'module', source: '', shortCircuit: true };
    return next(url, context);
  },
});
const load = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const browser = 'workbench/contrib/search/browser';
const { SearchResultImpl } = await load(`${browser}/searchTreeModel/searchResult.js`);
const { searchMatchComparer } = await load(`${browser}/searchCompare.js`);
const { getElementToFocusAfterRemoved } = await load(`${browser}/searchActionsRemoveReplace.js`);
const { IReplaceService } = await load(`${browser}/replace.js`);
const { QueryType, TextSearchMatch } = await load('workbench/services/search/common/search.js');
const { INotebookEditorService } = await load('workbench/contrib/notebook/browser/services/notebookEditorService.js');
const { IModelService } = await load('editor/common/services/model.js');
const { ILabelService } = await load('platform/label/common/label.js');
const { IUriIdentityService } = await load('platform/uriIdentity/common/uriIdentity.js');
const { InstantiationService } = await load('platform/instantiation/common/instantiationService.js');
const { ServiceCollection } = await load('platform/instantiation/common/serviceCollection.js');
const { Event } = await load('base/common/event.js');
const { CancellationToken } = await load('base/common/cancellation.js');
const { extUri } = await load('base/common/resources.js');
const { URI } = await load('base/common/uri.js');
const { NativeTextSearchManager } = await load('workbench/services/search/node/textSearchManager.js');
const { RipgrepTextSearchEngine } = await load('workbench/services/search/node/ripgrepTextSearchEngine.js');
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-06/result-view.json', import.meta.url), 'utf8'));
const roots = new Map(fixture.roots.map(label => [label, URI.file(resolve(label))]));

const services = new InstantiationService(new ServiceCollection(
  [IModelService, { getModels: () => [], getModel: () => null, onModelAdded: Event.None }],
  [INotebookEditorService, {
    onDidAddNotebookEditor: Event.None,
    onDidRemoveNotebookEditor: Event.None,
    listNotebookEditors: () => [],
    retrieveExistingWidgetFromURI: () => undefined,
  }],
  [ILabelService, { getUriBasenameLabel: uri => basename(uri.fsPath) }],
  [IUriIdentityService, { extUri }],
  [IReplaceService, {}],
));
const result = services.createInstance(SearchResultImpl, {});
result.query = {
  type: QueryType.Text,
  contentPattern: { pattern: 'needle' },
  folderQueries: [...roots.values()].map(folder => ({ folder })),
};

function add(batch) {
  result.add(batch.map(({ root, path, lines }) => ({
    resource: URI.joinPath(roots.get(root), path),
    results: lines.map(line => new TextSearchMatch('needle', {
      startLineNumber: line - 1, startColumn: 0,
      endLineNumber: line - 1, endColumn: 6,
    })),
  })), 'src-06', false);
}
const counts = () => [result.count(), result.fileCount()];
const folders = () => result.plainTextSearchResult.folderMatches().filter(folder => !folder.isEmpty());
try {
  add(fixture.batches[0]);
  assert.deepEqual(counts(), fixture.afterFirst);
  assert.deepEqual(folders().map(folder => basename(folder.resource.fsPath)), fixture.roots);
  const same = root => result.matches().find(file => extUri.isEqual(
    file.resource, URI.joinPath(roots.get(root), 'pkg/same.txt')));
  assert.notEqual(same('Left').id(), same('Right').id());
  const left = same('Left');
  add(fixture.batches[1]);
  assert.equal(same('Left'), left);
  assert.deepEqual(counts(), fixture.afterSecond);
  const leftRoot = folders()[0];
  assert.deepEqual(leftRoot.matches().map(node => basename(node.resource.fsPath)).sort(), ['beta', 'pkg']);
  const files = leftRoot.allDownstreamFileMatches();
  const expectedOrder = order => [...files]
    .sort((a, b) => searchMatchComparer(a, b, order))
    .map(node => extUri.relativePath(leftRoot.resource, node.resource));
  assert.deepEqual(expectedOrder('default'), fixture.pathOrder);
  assert.deepEqual(expectedOrder('fileNames'), fixture.nameOrder);
  assert.deepEqual(expectedOrder('type'), fixture.typeOrder);
  assert.deepEqual(expectedOrder('countDescending'), fixture.countOrder);

  const selected = left.matches().find(match => match.range().startLineNumber === fixture.dismiss.line);
  const flattened = [left, ...left.matches(), same('Right'), ...same('Right').matches()];
  const tree = {
    navigate(node) {
      let index = flattened.indexOf(node);
      return {
        next: () => flattened[++index] ?? null,
        current: () => flattened[index] ?? null,
      };
    },
    expand: async () => {},
  };
  const next = await getElementToFocusAfterRemoved(tree, selected, [selected]);
  assert.equal(next.range().startLineNumber, fixture.dismiss.nextLine);
  result.batchRemove([selected]);
  assert.deepEqual(counts(), fixture.afterDismiss);
  result.batchRemove(result.matches());
  assert.deepEqual(counts(), [0, 0]);
  console.log('SRC-06: fixed Code-OSS batches, grouping, sorting, removal and next focus passed');
} finally {
  result.dispose();
  services.dispose();
}

const directory = await mkdtemp(join(tmpdir(), 'alula-src06-ref-'));
try {
  const below = Array(499).fill('below').join(' ');
  const exact = Array(500).fill('exact').join(' ');
  const extra = Array(501).fill('extra').join(' ');
  await writeFile(join(directory, 'limits.txt'), `${below}\n${exact}\n${extra}`);
  async function search(pattern, isRegExp = false) {
    let matches = 0;
    const engine = new RipgrepTextSearchEngine({ appendLine() {} });
    const manager = new NativeTextSearchManager({
      type: QueryType.Text,
      contentPattern: { pattern, isRegExp },
      folderQueries: [{ folder: URI.file(directory) }],
      maxResults: 500,
    }, engine);
    const complete = await manager.search(batch => {
      for (const file of batch) {
        for (const entry of file.results ?? []) matches += entry.rangeLocations?.length ?? 0;
      }
    }, CancellationToken.None);
    return { matches, truncated: complete.limitHit };
  }
  assert.deepEqual(await search('missing'), { matches: 0, truncated: false });
  assert.deepEqual(await search('below'), { matches: 499, truncated: false });
  assert.deepEqual(await search('exact'), { matches: 500, truncated: true });
  assert.deepEqual(await search('extra'), { matches: 500, truncated: true });
  await assert.rejects(search('(', true));
  console.log('SRC-06: fixed Code-OSS empty, exact limit, truncation and failure passed');
} finally {
  await rm(directory, { recursive: true, force: true });
}
