import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-14-text.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const load = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { NativeTextSearchManager } = await load('workbench/services/search/node/textSearchManager.js');
const { RipgrepTextSearchEngine } = await load('workbench/services/search/node/ripgrepTextSearchEngine.js');
const { DEFAULT_MAX_SEARCH_RESULTS, QueryType } = await load('workbench/services/search/common/search.js');
const { CancellationToken } = await load('base/common/cancellation.js');
const { URI } = await load('base/common/uri.js');

const cases = JSON.parse(await readFile(new URL('./fixtures/src-14/text-batches.json', import.meta.url), 'utf8'));
const folders = cases.files;
const queryText = cases.query;
const fixture = await mkdtemp(join(tmpdir(), 'alula-src14-ref-'));
try {
  for (const [id, files] of Object.entries(folders)) {
    await mkdir(join(fixture, id));
    for (const [name, {count, oneLine}] of Object.entries(files)) {
      await writeFile(join(fixture, id, name),
        Array(count).fill(queryText).join(oneLine ? ' ' : '\n') + '\n');
    }
  }
  for (const limit of [cases.pageSize, DEFAULT_MAX_SEARCH_RESULTS]) {
    const hits = new Map();
    const query = {
      type: QueryType.Text,
      contentPattern: { pattern: queryText },
      folderQueries: Object.keys(folders).map(root => ({ folder: URI.file(join(fixture, root)) })),
      maxResults: limit,
    };
    const manager = new NativeTextSearchManager(query, new RipgrepTextSearchEngine({ appendLine() {} }));
    const completed = await manager.search(batch => {
      for (const file of batch) {
        const path = basename(file.resource.fsPath);
        const items = hits.get(path) ?? [];
        items.push(...file.results.flatMap(entry => entry.rangeLocations?.map(range => range.source) ?? []));
        hits.set(path, items);
      }
    }, CancellationToken.None);
    const count = [...hits.values()].reduce((sum, entries) => sum + entries.length, 0);
    if (limit === cases.pageSize) {
      assert.equal(count, cases.pageSize);
      assert(completed.limitHit);
    } else {
      assert.equal(count, cases.total);
      assert(!completed.limitHit);
      const dense = hits.get('a-dense.txt');
      assert.equal(dense.length, 615);
      assert.deepEqual(dense.map(range => range.startColumn), Array.from({length:615},(_,i)=>i*4));
      assert.equal(hits.get('z-tail.txt').length, 20);
      assert.equal(hits.get('last.txt').at(-1).startLineNumber, 419);
    }
    console.log({ limit, count, limitHit: completed.limitHit });
  }
} finally {
  await rm(fixture, { recursive: true, force: true });
}