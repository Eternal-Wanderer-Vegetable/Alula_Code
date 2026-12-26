// Run the pinned provider with a deterministic repository and VS Code host.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const dir = path.join(checkout, 'extensions/git');
const settings = JSON.parse(fs.readFileSync(path.join(dir, 'package.json')))
  .contributes.configuration.properties;
const config = Object.fromEntries(Object.entries(settings)
  .map(([key, entry]) => [key.slice(4), entry.default]));
const uri = { fsPath: '/repo/中文 😀.txt' };
const listen = () => ({ dispose() {} });
const modules = {
  path,
  vscode: {
    TimelineItem: class { constructor(label, timestamp) { Object.assign(this, { label, timestamp }); } },
    ThemeIcon: class { constructor(id) { this.id = id; } },
    EventEmitter: class {},
    Disposable: { from: listen },
    Uri: { file: fsPath => ({ fsPath }) },
    l10n: { t: s => s },
    FileType: { Directory: 2 },
    workspace: {
      getConfiguration: () => ({ get: key => config[key] }),
      onDidChangeConfiguration: listen,
      fs: { stat: () => ({ type: 1 }) },
    },
  },
  './repository': { Resource: { getStatusText: () => 'Modified' } },
  './decorators': { debounce: () => () => {} },
  './emoji': { emojify: text => text, ensureEmojis() {} },
  './historyItemDetailsProvider': {
    provideSourceControlHistoryItemAvatar() {},
    provideSourceControlHistoryItemHoverCommands() {},
    provideSourceControlHistoryItemMessageLinks() {},
  },
  './hover': { getCommitHover() {}, getHoverCommitHashCommands() {}, processHoverRemoteCommands() {} },
  './uri': { toGitUri: (resource, ref) => ({ resource, ref }) },
};
const code = fs.readFileSync(path.join(dir, 'src/timelineProvider.ts'), 'utf8');
const out = ts.transpileModule(code, {
  compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS, experimentalDecorators: true },
}).outputText;
const api = {};
new Function('exports', 'require', out)(api, name => modules[name] ?? {});
const repo = {
  root: '/repo',
  onDidChangeRepository: listen, onDidRunGitStatus: listen, onDidRunOperation: listen,
  indexGroup: { resourceStates: [{ resourceUri: uri }] },
  workingTreeGroup: { resourceStates: [{ resourceUri: uri }] },
  getUnpublishedCommits: () => new Set(),
  getEmptyTree: () => 'empty',
  logFile: () => [{ hash: 'base', message: 'first', authorName: 'Alice',
    authorDate: new Date('2025-01-02Z'), commitDate: new Date('2025-02-03Z') }],
};
const provider = new api.GitTimelineProvider({
  repositories: [], getRepository: () => repo,
  onDidOpenRepository: listen, onDidCloseRepository: listen, onDidChangeRepository: listen,
}, { resolveTimelineOpenDiffCommand() {} });

async function page(cursor) {
  const { items } = await provider.provideTimeline(uri, { limit: 2, cursor }, {});
  console.log(items.map(i => [i.id, i.ref, i.previousRef, i.iconPath.id, i.description, i.timestamp]));
  return items;
}
(async () => {
  const initial = await page();
  assert.deepEqual(initial.map(i => i.id), ['index', 'base']);
  assert.equal(initial[1].description, 'Alice');
  assert.equal(initial[1].timestamp, Date.UTC(2025, 1, 3));
  config['timeline.showUncommitted'] = true;
  config['timeline.showAuthor'] = false;
  config['timeline.date'] = 'authored';
  const all = await page();
  assert.deepEqual(all.map(i => [i.id, i.previousRef, i.iconPath.id]), [
    ['working', '~', 'circle-outline'], ['index', 'HEAD', 'git-commit'], ['base', 'empty', 'git-commit'],
  ]);
  assert.equal(all[1].timestamp, initial[0].timestamp);
  assert.ok(all[0].timestamp >= all[1].timestamp);
  assert.equal(all[2].timestamp, Date.UTC(2025, 0, 2));
  assert.equal(all[2].description, undefined);
  assert.deepEqual((await page('cursor')).map(i => i.id), ['base']);
  repo.indexGroup.resourceStates = [];
  assert.equal((await page())[0].previousRef, 'HEAD');
})().catch(error => { console.error(error); process.exitCode = 1; });
