import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, relative, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-08-folders.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const load = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { QueryBuilder, resolveResourcesForSearchIncludes } = await load('workbench/services/search/common/queryBuilder.js');
const { NativeTextSearchManager } = await load('workbench/services/search/node/textSearchManager.js');
const { RipgrepTextSearchEngine } = await load('workbench/services/search/node/ripgrepTextSearchEngine.js');
const { CancellationToken } = await load('base/common/cancellation.js');
const { extUri } = await load('base/common/resources.js');
const { URI } = await load('base/common/uri.js');
const { WorkbenchState } = await load('platform/workspace/common/workspace.js');
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-08/explorer-folders.json', import.meta.url), 'utf8'));
const temp = await mkdtemp(join(tmpdir(), 'alula-src08-folders-'));
const rootPath = id => join(temp, id, 'mirror');
const selectedPath = value => {
  const [id, ...rest] = value.split('/');
  return join(rootPath(id), ...rest);
};
const slashes = value => value.replaceAll('\\', '/');
const fileUri = path => URI.file(URI.file(path).fsPath);
try {
  for (const [id, files] of Object.entries(fixture.roots)) {
    for (const [path, text] of Object.entries(files)) {
      const file = join(rootPath(id), path);
      await mkdir(dirname(file), { recursive: true });
      await writeFile(file, text);
    }
  }
  for (const scenario of fixture.cases) {
    const ids = scenario.single ? ['left'] : Object.keys(fixture.roots);
    const folders = ids.map((id, index) => ({
      name: scenario.duplicates ? 'Mirror' : (id === 'left' ? 'Left' : 'Right'),
      uri: fileUri(rootPath(id)),
      index,
    }));
    const context = {
      getWorkbenchState: () => scenario.single ? WorkbenchState.FOLDER : WorkbenchState.WORKSPACE,
      getWorkspace: () => ({ folders }),
      getWorkspaceFolder: resource => folders.find(folder => extUri.isEqualOrParent(resource, folder.uri)),
    };
    const includes = resolveResourcesForSearchIncludes(
      scenario.selected.map(value => fileUri(selectedPath(value))), context);
    assert.deepEqual(includes.map(slashes), scenario.absolute
      ? scenario.selected.map(value => slashes(URI.file(selectedPath(value)).fsPath))
      : scenario.relative, scenario.id);
    const builder = new QueryBuilder({ getValue: () => ({ editor: {}, search: { useIgnoreFiles: true } }) },
      context, {}, { trace() {} }, {}, { extUri });
    const query = builder.text({ pattern: fixture.query }, folders.map(folder => folder.uri), {
      includePattern: includes.join(', '),
      expandPatterns: true,
    });
    const hits = [];
    const manager = new NativeTextSearchManager(query, new RipgrepTextSearchEngine({ appendLine() {} }));
    await manager.search(batch => {
      for (const item of batch) {
        const folder = context.getWorkspaceFolder(item.resource);
        assert(folder, item.resource.fsPath);
        hits.push(ids[folder.index] + '/' + slashes(relative(folder.uri.fsPath, item.resource.fsPath)));
      }
    }, CancellationToken.None);
    assert.deepEqual(hits.sort(), [...scenario.expected].sort(), scenario.id);
  }
  console.log(`SRC-08 folders: ${fixture.cases.length} fixed Code-OSS cases passed`);
} finally {
  await rm(temp, { recursive: true, force: true });
}
