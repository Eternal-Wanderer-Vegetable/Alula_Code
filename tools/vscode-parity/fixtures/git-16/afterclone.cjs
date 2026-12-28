const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
assert.equal(fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const ext = path.join(ref, 'extensions/git');
const { configuration, commands, menus } = JSON.parse(fs.readFileSync(path.join(ext, 'package.json'), 'utf8')).contributes;
const props = configuration.properties;
function source(file) {
  const text = fs.readFileSync(path.join(ext, 'src', file + '.ts'), 'utf8');
  return ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isInterfaceDeclaration(n) && !ts.isTypeAliasDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
function extract(unit, ...names) {
  return names.map(name => declaration(unit, name).getText().replace(/^export /, '')).join('\n');
}
function methods(unit, type, ...names) {
  const { members } = declaration(unit, type);
  return names.map(name => members.find(n => n.name?.text === name && n.body).getText()).join('\n');
}

const id = 'git.continueInLocalClone';
assert(commands.some(c => c.command === id));
assert.equal(menus.commandPalette.find(c => c.command === id).when, 'false');
const gate = JSON.parse(fs.readFileSync(path.join(ext, 'package.json'), 'utf8'))
  .contributes.continueEditSession.find(c => c.command === id).when;
assert.equal(gate, 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0 && remoteName');
const setting = props['git.openAfterClone'];
assert.deepEqual(setting.enum, ['always', 'alwaysNewWindow', 'whenNoFolderOpen', 'prompt']);
assert.equal(setting.default, 'prompt');
const unit = source('cloneManager');
const body = [
  extract(unit, 'PostCloneAction'),
  'class Manager {', methods(unit, 'CloneManager', 'doPostCloneAction'), '}',
  'class Center {', methods(source('commands'), 'CommandCenter', 'continueInLocalClone')
    .replace(/^@command[^\n]*\n/, ''), '}', '({Manager, Center})'
].join('\n');
let policy, pick;
const calls = [], env = { uriScheme: 'vscode', uiKind: 1 };
const workspace = {
  getConfiguration: () => ({ get: name => name === 'openAfterClone' && policy }),
  updateWorkspaceFolders: (at, count, item) => calls.push(['add', at, count, item.uri])
};
const { Manager, Center } = vm.runInNewContext(ts.transpileModule(body, {
  compilerOptions: { target: ts.ScriptTarget.ES2022 }
}).outputText, {
  workspace, env, UIKind: { Web: 2 }, Uri: { file: s => s, parse: s => s },
  l10n: { t: s => s },
  commands: { executeCommand: (cmd, path, flags) => calls.push([cmd, path, { ...flags }]) },
  window: { showInformationMessage: (_, options, ...choices) => {
    assert.equal(options.modal, true);
    calls.push([...choices]);
    return pick;
  }}
});
async function run() {
  const manager = new Manager();
  manager.telemetryReporter = { sendTelemetryEvent() {} };
  const open = ['vscode.openFolder', '/repo', { forceReuseWindow: true }];
  const separate = ['vscode.openFolder', '/repo', { forceNewWindow: true }];
  const empty = ['Open', 'Open in New Window'];
  const full = [...empty, 'Add to Workspace'];
  const rows = [
    ['prompt', undefined, 'Open', [empty, open]],
    ['prompt', 1, 'Open in New Window', [full, separate]],
    ['prompt', 2, 'Add to Workspace', [full, ['add', 2, 0, '/repo']]],
    ['prompt', 2, undefined, [full]],
    ['always', 2, undefined, [open]],
    ['alwaysNewWindow', 1, undefined, [separate]],
    ['whenNoFolderOpen', undefined, undefined, [open]],
    ['whenNoFolderOpen', 1, 'Add to Workspace', [full, ['add', 1, 0, '/repo']]],
    ['whenNoFolderOpen', 0, undefined, [full]],
    ['always', 1, undefined, [], 'none']
  ];
  for (const [value, roots, choice, expected, api] of rows) {
    policy = value;
    workspace.workspaceFolders = roots === undefined ? undefined : Array(roots);
    pick = choice;
    calls.length = 0;
    await manager.doPostCloneAction('/repo', api);
    assert.deepEqual(calls, expected);
  }
  const center = new Center();
  const repo = { HEAD: { upstream: { name: 'team/main' } } };
  const label = 'https://example.invalid/team/repo.git';
  center.model = { repositories: [] };
  assert.equal(await center.continueInLocalClone(), undefined);
  center.model.repositories.push(repo);
  center.getRepositoriesWithRemote = () => [{ label, repository: repo }];
  center.clone = (url, _, options) => calls.push([url, options.ref]);
  env.remoteName = 'ssh-remote';
  const link = 'vscode://vscode.git/clone?url=' + encodeURIComponent(label) + '&ref=team%2Fmain';
  assert.equal(await center.continueInLocalClone(), link + '&windowId=_blank');
  env.uiKind = 2;
  assert.equal(await center.continueInLocalClone(), link);
  env.uiKind = 1;
  delete env.remoteName;
  await center.continueInLocalClone();
  assert.deepEqual(calls, [[label, 'team/main']]);
  console.log('afterclone: 10 post-clone cases, local palette and remote gate, 4 continuation branches passed');
}
run().catch(e => { console.error(e); process.exitCode = 1; });
