import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-04.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), revision);
const fromReference = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { SearchService } = await fromReference('workbench/services/search/common/searchService.js');
const { QueryType, SearchProviderType } = await fromReference('workbench/services/search/common/search.js');
const { NativeTextSearchManager } = await fromReference('workbench/services/search/node/textSearchManager.js');
const { RipgrepTextSearchEngine } = await fromReference('workbench/services/search/node/ripgrepTextSearchEngine.js');
const { createTextModel } = await fromReference('editor/test/common/testTextModel.js');
const { NullLogService } = await fromReference('platform/log/common/log.js');
const { CancellationToken } = await fromReference('base/common/cancellation.js');
const { extUri } = await fromReference('base/common/resources.js');
const { URI } = await fromReference('base/common/uri.js');
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-04/open-buffers.json', import.meta.url), 'utf8'));
const root = await mkdtemp(join(tmpdir(), 'alula-src04-ref-'));
const log = new NullLogService();
const models = new Map();
const editorService = {
  get editors() {
    return [...models.values()].flatMap(model => [
      { resource: model.uri }, { resource: model.uri },
    ]);
  },
};
const service = new SearchService(
  { getModels: () => [...models.values()] },
  editorService,
  { publicLog() {}, publicLog2() {} },
  log,
  { activateByEvent: async () => {}, whenInstalledExtensionsRegistered: async () => {} },
  { hasProvider: () => true, exists: async () => true },
  { extUri },
);
const provider = service.registerSearchResultProvider('file', SearchProviderType.text, {
  async textSearch(query, progress, token) {
    const engine = new RipgrepTextSearchEngine({ appendLine() {} });
    const manager = new NativeTextSearchManager(query, engine);
    const complete = await manager.search(items => items.forEach(progress), token ?? CancellationToken.None);
    return { results: [], messages: [], limitHit: complete.limitHit };
  },
});

async function observedHits(expected) {
  const hits = [];
  const query = {
    type: QueryType.Text,
    folderQueries: [{ folder: URI.file(root) }],
    contentPattern: { pattern: fixture.query, isCaseSensitive: true },
    maxResults: 500,
  };
  const result = service.textSearchSplitSyncAsync(query, CancellationToken.None, item => {
    for (const entry of item.results ?? []) {
      for (const { source } of entry.rangeLocations ?? []) {
        hits.push([basename(item.resource.fsPath), source.startLineNumber + 1,
          source.startColumn, source.endColumn].join(':'));
      }
    }
  });
  await result.asyncResults;
  assert.deepEqual(hits.sort(), expected);
}

try {
  for (const [path, text] of Object.entries(fixture.disk)) {
    await writeFile(join(root, path), text);
  }
  for (const [path, text] of Object.entries(fixture.firstBuffers)) {
    const model = createTextModel(text, null, undefined, URI.file(join(root, path)));
    models.set(path, model);
  }
  await observedHits(fixture.firstExpected);
  for (const [path, text] of Object.entries(fixture.editedBuffers)) {
    models.get(path).setValue(text);
  }
  await observedHits(fixture.editedExpected);
  for (const model of models.values()) model.dispose();
  models.clear();
  await observedHits(fixture.closedExpected);
  console.log('SRC-04: 3 fixed Code-OSS model and disk cases passed');
} finally {
  for (const model of models.values()) model.dispose();
  provider.dispose();
  service.dispose();
  await rm(root, { recursive: true, force: true });
}
