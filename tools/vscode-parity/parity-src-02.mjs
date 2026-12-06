import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, relative, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-02.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), revision);

const fromReference = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { QueryBuilder } = await fromReference('workbench/services/search/common/queryBuilder.js');
const { NativeTextSearchManager } = await fromReference('workbench/services/search/node/textSearchManager.js');
const { RipgrepTextSearchEngine } = await fromReference('workbench/services/search/node/ripgrepTextSearchEngine.js');
const { CancellationToken } = await fromReference('base/common/cancellation.js');
const { extUri } = await fromReference('base/common/resources.js');
const { URI } = await fromReference('base/common/uri.js');
const { WorkbenchState } = await fromReference('platform/workspace/common/workspace.js');
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-02/path-filters.json', import.meta.url), 'utf8'));
const temp = await mkdtemp(join(tmpdir(), 'alula-src-02-'));

try {
  for (const [id, files] of Object.entries(fixture.roots)) {
    for (const [path, text] of Object.entries(files)) {
      const file = join(temp, id, 'shared-root', path);
      await mkdir(dirname(file), { recursive: true });
      await writeFile(file, text);
    }
  }
  for (const test of fixture.cases) {
    const ids = test.singleFolder ? ['left'] : Object.keys(fixture.roots);
    const folders = ids.map((id, index) => ({
      name: test.duplicateLabels ? 'Mirror' : id === 'left' ? 'Left' : 'Right',
      uri: URI.file(join(temp, id, 'shared-root')),
      index,
    }));
    const builder = new QueryBuilder({ getValue: () => ({ editor: {}, search: { useIgnoreFiles: true } }) }, {
      getWorkbenchState: () => test.singleFolder ? WorkbenchState.FOLDER : WorkbenchState.WORKSPACE,
      getWorkspace: () => ({ folders }),
    }, {}, { trace() {} }, {}, { extUri });
    const plan = () => builder.text({ pattern: fixture.query }, folders.map(folder => folder.uri), {
      expandPatterns: true,
      includePattern: test.include,
      excludePattern: test.exclude ? [{ pattern: test.exclude }] : undefined,
      ignoreGlobCase: process.platform !== 'linux',
    });
    if (test.error) {
      assert.throws(plan, /Workspace folder does not exist/, test.id);
      continue;
    }
    const results = [];
    const engine = new RipgrepTextSearchEngine({ appendLine() {} });
    const manager = new NativeTextSearchManager(plan(), engine);
    await manager.search(batch => {
      for (const match of batch) {
        const folder = folders.find(folder => extUri.isEqualOrParent(match.resource, folder.uri));
        assert(folder, match.resource.fsPath);
        const id = ids[folder.index];
        const path = relative(folder.uri.fsPath, match.resource.fsPath).split('\\').join('/');
        results.push(id + '/' + path);
      }
    }, CancellationToken.None);
    assert.deepEqual(results.sort(), test.expected, test.id);
  }
  console.log('SRC-02: ' + fixture.cases.length + ' Code-OSS cases passed');
} finally {
  await rm(temp, { recursive: true, force: true });
}
