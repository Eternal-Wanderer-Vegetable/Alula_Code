import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, join, relative, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-14-files.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const load = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { SearchService } = await load('workbench/services/search/node/rawSearchService.js');
const { QueryType } = await load('workbench/services/search/common/search.js');
const { CancellationTokenSource } = await load('base/common/cancellation.js');
const { URI } = await load('base/common/uri.js');

const fixture = JSON.parse(await readFile(new URL('./fixtures/src-14/quick-open-files.json', import.meta.url), 'utf8'));
const temp = await mkdtemp(join(tmpdir(), 'alula-src14-files-'));
try {
  const [left, right] = fixture.roots.map(root => join(temp, root, 'workspace'));
  await mkdir(left, { recursive: true });
  await mkdir(join(right, fixture.excludedDirectory), { recursive: true });
  for (const [folder, count, start] of [[left, fixture.leftCount, 0], [right, fixture.rightCount, fixture.leftCount]]) {
    for (let i = 0; i < count; i++) {
      const name = fixture.prefix + String(start + i).padStart(5, '0') + '.txt';
      await writeFile(join(folder, name), 'candidate');
    }
  }
  await writeFile(join(left, fixture.target), 'left');
  await writeFile(join(right, fixture.target), 'right');
  await writeFile(join(right, fixture.excludedDirectory, fixture.excludedFile), 'hidden');
  await mkdir(join(right, '.git'));
  await writeFile(join(right, '.git', fixture.excludedFile), 'metadata');

  const service = new SearchService();
  async function search(filePattern, maxResults, token) {
    const matches = [];
    const result = await service.doFileSearch({
      type: QueryType.File,
      folderQueries: [left, right].map(folder => ({ folder: URI.file(folder) })),
      filePattern,
      maxResults,
      sortByScore: true,
      excludePattern: { '**/.git': true, ['**/' + fixture.excludedDirectory]: true },
    }, 1, progress => {
      if (Array.isArray(progress)) {
        matches.push(...progress.map(item => item.path));
      } else if ('path' in progress) {
        matches.push(progress.path);
      }
    }, token);
    return { ...result, matches };
  }
  const broad = await search(fixture.prefix, fixture.referenceLimit);
  assert.equal(broad.matches.length, fixture.referenceLimit);
  assert(broad.limitHit);
  const refined = await search(fixture.target, fixture.referenceLimit);
  assert.deepEqual(refined.matches.map(path => relative(temp, path)).sort(),
    [left, right].map(root => relative(temp, join(root, fixture.target))).sort());
  assert(refined.matches.every(path => basename(path) === fixture.target));
  assert.equal((await search(fixture.excludedFile, fixture.referenceLimit)).matches.length, 0);

  const source = new CancellationTokenSource();
  const cancelled = search(fixture.prefix, fixture.referenceLimit, source.token);
  source.cancel();
  await assert.rejects(cancelled, { name: 'Canceled' });
  source.dispose();
  console.log({ broad: broad.matches.length, limitHit: broad.limitHit, refined: refined.matches.length, excluded: 0, cancelled: true });
} finally {
  await rm(temp, { recursive: true, force: true });
}
