import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, relative, resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-03.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const fromReference = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { QueryBuilder } = await fromReference('workbench/services/search/common/queryBuilder.js');
const { NativeTextSearchManager } = await fromReference('workbench/services/search/node/textSearchManager.js');
const { RipgrepTextSearchEngine } = await fromReference('workbench/services/search/node/ripgrepTextSearchEngine.js');
const { CancellationToken } = await fromReference('base/common/cancellation.js');
const { extUri } = await fromReference('base/common/resources.js');
const { URI } = await fromReference('base/common/uri.js');
const { WorkbenchState } = await fromReference('platform/workspace/common/workspace.js');
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-03/file-scope.json', import.meta.url), 'utf8'));
const root = await mkdtemp(join(tmpdir(), 'alula-src-03-ref-'));

async function search(test, directory = root) {
  const uri = URI.file(directory);
  const builder = new QueryBuilder({
    getValue: () => ({
      editor: {},
      files: { encoding: test.encoding ?? 'utf8', exclude: {} },
      search: { useIgnoreFiles: true, followSymlinks: test.follow ?? true, exclude: test.exclude },
    }),
  }, {
    getWorkbenchState: () => WorkbenchState.FOLDER,
    getWorkspace: () => ({ folders: [{ uri, name: 'fixture', index: 0 }] }),
  }, {}, { trace() {} }, {}, { extUri });
  const plan = builder.text({ pattern: fixture.query }, [uri], {
    expandPatterns: true,
    ignoreGlobCase: process.platform !== 'linux',
  });
  const engine = new RipgrepTextSearchEngine({ appendLine() {} });
  const manager = new NativeTextSearchManager(plan, engine);
  const hits = [];
  await manager.search(batch => {
    for (const { resource, results } of batch) {
      const path = relative(directory, resource.fsPath).split(sep).join('/');
      for (const result of results) {
        for (const { source } of result.rangeLocations ?? []) {
          hits.push([path, source.startLineNumber + 1, source.startColumn, source.endColumn].join(':'));
        }
      }
    }
  }, CancellationToken.None);
  assert.deepEqual(hits.sort(), test.expected, test.id);
  console.log('PASS ' + test.id);
}

try {
  for (const [path, { text, hex }] of Object.entries(fixture.files)) {
    await writeFile(join(root, path), text ?? Buffer.from(hex, 'hex'));
  }
  for (const test of fixture.cases) await search(test);
  const scope = join(root, 'links');
  const target = join(scope, 'target');
  await mkdir(target, { recursive: true });
  await writeFile(join(target, 'match.txt'), '😀 中文\n');
  await symlink(target, join(scope, 'alias'), 'junction');
  await symlink(scope, join(target, 'loop'), 'junction');
  await search({ id: 'follow and terminate link loop', expected: ['alias/match.txt:1:3:5', 'target/match.txt:1:3:5'] }, scope);
  await search({ id: 'skip links when disabled', follow: false, expected: ['target/match.txt:1:3:5'] }, scope);
} finally {
  await rm(root, { recursive: true, force: true });
}
