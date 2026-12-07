import assert from 'node:assert/strict';
import cp from 'node:child_process';
import { once } from 'node:events';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { syncBuiltinESMExports } from 'node:module';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-05.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(cp.execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const fromReference = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { NativeTextSearchManager } = await fromReference('workbench/services/search/node/textSearchManager.js');
const { RipgrepTextSearchEngine } = await fromReference('workbench/services/search/node/ripgrepTextSearchEngine.js');
const { QueryType } = await fromReference('workbench/services/search/common/search.js');
const { CancellationTokenSource } = await fromReference('base/common/cancellation.js');
const { URI } = await fromReference('base/common/uri.js');
const { rgDiskPath } = await fromReference('base/node/ripgrep.js');
const rg = await rgDiskPath();
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-05/search-lifecycle.json', import.meta.url), 'utf8'));
const worker = fileURLToPath(new URL('./fixtures/src-05/search-worker.mjs', import.meta.url));
const temp = await mkdtemp(join(tmpdir(), 'alula-src05-ref-'));
const nativeSpawn = cp.spawn;
const running = new Set();
let invocation;
cp.spawn = function (file, args, options) {
  if (file !== rg) return nativeSpawn.call(this, file, args, options);
  assert(invocation);
  const child = nativeSpawn(process.execPath, [worker, invocation.query, invocation.gate], options);
  running.add(child);
  invocation.child = child;
  invocation.exit = once(child, 'close').finally(() => running.delete(child));
  invocation = undefined;
  return child;
};
syncBuiltinESMExports();

function start(directory, query, gate = '') {
  const state = { query, gate, hits: [], cancellation: new CancellationTokenSource() };
  assert.equal(invocation, undefined);
  invocation = state;
  const manager = new NativeTextSearchManager({
    type: QueryType.Text,
    folderQueries: [{ folder: URI.file(directory) }],
    contentPattern: { pattern: query },
    maxResults: 500,
  }, new RipgrepTextSearchEngine({ appendLine() {} }));
  state.done = manager.search(items => {
    for (const item of items) state.hits.push(basename(item.resource.fsPath));
  }, state.cancellation.token);
  return state;
}

async function waitForFirst(state) {
  for (let i = 0; i < 200 && state.hits.length === 0; i++) await delay(20);
  assert.deepEqual(state.hits, ['early.txt']);
  assert(state.child.pid > 0);
  assert.equal(state.child.exitCode, null);
  assert.equal(state.child.signalCode, null);
}

try {
  for (const id of ['first', 'second']) {
    const root = join(temp, id);
    await mkdir(root);
    for (const [file, text] of Object.entries(fixture[id])) await writeFile(join(root, file), text);
  }
  const first = join(temp, 'first');
  const slow = start(first, fixture.slowQuery, join(temp, 'gate-a'));
  await waitForFirst(slow);
  slow.cancellation.cancel();
  const fresh = start(first, fixture.freshQuery);
  await Promise.all([slow.done, slow.exit, fresh.done]);
  await fresh.exit;
  assert(!slow.hits.includes('tail.txt'));
  assert.deepEqual(fresh.hits, ['fresh.txt']);

  const replaced = start(first, fixture.slowQuery, join(temp, 'gate-b'));
  await waitForFirst(replaced);
  replaced.cancellation.cancel();
  const next = start(join(temp, 'second'), fixture.freshQuery);
  await Promise.all([replaced.done, replaced.exit, next.done]);
  await next.exit;
  assert(!replaced.hits.includes('tail.txt'));
  assert.deepEqual(next.hits, ['next-root.txt']);
  assert.equal(running.size, 0);
  console.log('SRC-05: incremental display, cancellation, requery and root switch passed');
} finally {
  await Promise.allSettled([...running].map(child => {
    const closed = once(child, 'close');
    child.kill();
    return closed;
  }));
  cp.spawn = nativeSpawn;
  syncBuiltinESMExports();
  await rm(temp, { recursive: true, force: true, maxRetries: 5 });
}
