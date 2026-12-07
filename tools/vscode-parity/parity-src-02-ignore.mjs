import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { dirname, join, relative, resolve, sep } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-02-ignore.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), revision);

const fromReference = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { QueryBuilder } = await fromReference('workbench/services/search/common/queryBuilder.js');
const { NativeTextSearchManager } = await fromReference('workbench/services/search/node/textSearchManager.js');
const { RipgrepTextSearchEngine } = await fromReference('workbench/services/search/node/ripgrepTextSearchEngine.js');
const { ConfigurationModelParser } = await fromReference('platform/configuration/common/configurationModels.js');
const { NullLogService } = await fromReference('platform/log/common/log.js');
const { CancellationToken } = await fromReference('base/common/cancellation.js');
const { extUri } = await fromReference('base/common/resources.js');
const { URI } = await fromReference('base/common/uri.js');
const { WorkbenchState } = await fromReference('platform/workspace/common/workspace.js');
const fixture = JSON.parse(await readFile(new URL('./fixtures/src-02/ignore-rules.json', import.meta.url), 'utf8'));
const temp = await mkdtemp(join(tmpdir(), 'alula-src-02-ignore-'));
const log = new NullLogService();
const defaults = {
  'editor.wordSeparators': '',
  'search.useIgnoreFiles': true,
  'search.useParentIgnoreFiles': false,
  'search.useGlobalIgnoreFiles': false,
  'files.exclude': Object.fromEntries(
    ['.git', '.svn', '.hg', '.jj', '.DS_Store', 'Thumbs.db'].map(name => ['**/' + name, true]),
  ),
  'search.exclude': { '**/node_modules': true, '**/bower_components': true, '**/*.code-search': true },
};

function configuration(raw = {}) {
  const parser = new ConfigurationModelParser('SRC-02 fixture', log);
  parser.parseRaw(raw);
  return parser.configurationModel;
}

async function write(path, contents) {
  await mkdir(dirname(path), { recursive: true });
  await writeFile(path, contents);
}

try {
  process.env.HOME = temp;
  process.env.USERPROFILE = temp;
  process.env.XDG_CONFIG_HOME = join(temp, 'config');
  await write(join(process.env.XDG_CONFIG_HOME, 'git', 'ignore'), fixture.globalIgnore);
  for (const [id, files] of Object.entries(fixture.parents)) {
    for (const [path, text] of Object.entries(files)) {
      await write(join(temp, id, path), text);
    }
  }
  for (const [id, files] of Object.entries(fixture.roots)) {
    for (const [path, text] of Object.entries(files)) {
      await write(join(temp, id, 'workspace', path), typeof text === 'boolean'
        ? (text ? fixture.query + '\n' : 'no match\n')
        : text);
    }
  }
  for (const test of fixture.cases) {
    const folders = test.roots.map((name, index) => ({
      name, index, uri: URI.file(join(temp, name, 'workspace')),
    }));
    const settings = test.defaults ? {} : fixture.settings;
    const common = configuration(defaults).merge(
      configuration(settings.user),
      configuration(test.noWorkspaceSettings ? undefined : settings.workspace),
    );
    const folderSettings = new Map(folders.map(({ name, uri }) => [uri.fsPath, common.merge(
      configuration(settings[name]), configuration(test.overrides?.[name]),
    ).getValue()]));
    const builder = new QueryBuilder({
      getValue: ({ resource } = {}) => folderSettings.get(resource?.fsPath) ?? common.getValue(),
    }, {
      getWorkbenchState: () => folders.length === 1 ? WorkbenchState.FOLDER : WorkbenchState.WORKSPACE,
      getWorkspace: () => ({ folders }),
    }, {}, log, {}, { extUri });
    const plan = builder.text({ pattern: fixture.query }, folders.map(folder => folder.uri), {
      expandPatterns: true,
      includePattern: test.include,
      excludePattern: test.exclude ? [{ pattern: test.exclude }] : undefined,
      disregardExcludeSettings: test.bypass || undefined,
      disregardIgnoreFiles: test.bypass || undefined,
      ignoreGlobCase: process.platform !== 'linux',
    });
    const engine = new RipgrepTextSearchEngine({ appendLine() {} });
    const manager = new NativeTextSearchManager(plan, engine);
    const hits = [];
    await manager.search(batch => {
      for (const { resource } of batch) {
        const folder = folders.find(folder => extUri.isEqualOrParent(resource, folder.uri));
        assert(folder, resource.fsPath);
        hits.push(folder.name + '/' + relative(folder.uri.fsPath, resource.fsPath).split(sep).join('/'));
      }
    }, CancellationToken.None);
    const expected = test.expected ?? test.roots
      .flatMap(id => Object.keys(fixture.roots[id])
        .filter(path => fixture.roots[id][path] === true)
        .map(path => id + '/' + path))
      .filter(path => !test.omitted.includes(path));
    assert.deepEqual(hits.sort(), expected.sort(), test.id);
    console.log('PASS ' + test.id);
  }
  console.log('SRC-02 ignore rules: ' + fixture.cases.length + ' Code-OSS cases passed');
} finally {
  await rm(temp, { recursive: true, force: true });
}
