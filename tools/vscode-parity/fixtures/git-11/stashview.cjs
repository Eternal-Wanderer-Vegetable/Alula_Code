// Run the pinned stash picker, artifacts, copy actions, Git parsers and diff URI
// construction. Only the Git responses and editor services are in memory.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

const extension = path.join(checkout, 'extensions/git');
const { contributes } = JSON.parse(fs.readFileSync(path.join(extension, 'package.json'), 'utf8'));
function parse(file) {
  const src = fs.readFileSync(path.join(extension, 'src', file), 'utf8');
  return ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true);
}
function declarations(unit, ...names) {
  return names.map(key => unit.statements.find(n => n.name?.text === key ||
    (ts.isVariableStatement(n) && n.declarationList.declarations[0].name.text === key))
    .getText().replace(/^export /, '')).join('\n');
}
function methods(unit, type, names) {
  const cls = unit.statements.find(n => ts.isClassDeclaration(n) && n.name?.text === type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
function gitRegistration(node) {
  if (ts.isCallExpression(node) && node.expression.name?.text === 'registerFileSystemProvider' &&
      node.arguments[0].text === 'git') return node.arguments[2].getText();
  return ts.forEachChild(node, gitRegistration);
}
const git = parse('git.ts'), commands = parse('commands.ts');
const source = [
  declarations(git, 'STASH_FORMAT', 'stashRegex', 'parseGitStashes', 'parseGitChanges', 'parseLsTree'),
  declarations(parse('util.ts'), 'normalizePath', 'pathEquals', 'getStashDescription',
    'minute', 'hour', 'day', 'week', 'month', 'year', 'fromNow'),
  declarations(parse('uri.ts'), 'toGitUri', 'fromGitUri', 'toMultiFileDiffEditorUris'),
  declarations(commands, 'StashItem'),
  'const gitProvider = ' + gitRegistration(parse('fileSystemProvider.ts')) + ';',
  'class Center {', methods(commands, 'CommandCenter', ['stashView', 'pickStash', '_viewStash',
    'artifactStashView', 'artifactCopyStashName', 'artifactStashCopyBranchName']),
  '} class Artifacts {', methods(parse('artifactProvider.ts'), 'GitArtifactProvider', ['provideArtifacts']),
  '} class Repo {', methods(parse('repository.ts'), 'Repository', ['getStashes', 'showStash', 'getObjectFiles']),
  '} class Backend {', methods(git, 'Repository', ['getStashes', 'showStash', 'lstree']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const bindings = new Map(), views = [], clipboard = [], calls = [];
let choices, pick, afterPick;
const mocks = {
  command: (id, options) => (_, key) => { assert(options.repository); bindings.set(id, key); },
  l10n: { t: (s, value) => s.replace('{0}', value) },
  Date: class extends Date { constructor(ms = 1700000000000) { super(ms); } },
  path: path.posix, normalize: path.posix.normalize, isWindows: false, isMacintosh: false,
  Uri: { file: fsPath => ({ fsPath, path: fsPath, with(parts) { return { ...this, ...parts }; } }) },
  Status: new Proxy({}, { get: (_, name) => name }), Icons: { stash: 'stash' },
  Operation: { Stash: readOnly => { assert(readOnly); }, GetObjectFiles: 'tree' },
  workspace: { getConfiguration: () => ({ get: (_, fallback) => fallback }) },
  commands: { executeCommand(id, view) { assert.equal(id, '_workbench.openMultiDiffEditor'); views.push(view); } },
  env: { clipboard: { writeText: value => clipboard.push(value) } },
  window: { async showQuickPick(items, options) {
    assert.equal(options.placeHolder, 'Pick a stash to view');
    choices = await items;
    afterPick?.();
    return choices[pick];
  } },
};
const { Center, Artifacts, Repo, Backend, fromGitUri, gitProvider } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Artifacts,Repo,Backend,fromGitUri,gitProvider};')(...Object.values(mocks));
const center = new Center(), repo = new Repo(), provider = new Artifacts();
provider.repository = repo;
repo.root = '/repo';
repo.repository = new Backend();
repo.repository.repositoryRoot = repo.root;
repo.run = (_, fn) => fn();
const first = '1'.repeat(40), index = '2'.repeat(40), third = '3'.repeat(40);
const newest = 'a'.repeat(40), older = 'b'.repeat(40), wip = 'c'.repeat(40);
const entries = [[newest, 'On main: same'], [older, 'On topic/part: same'], [wip, 'WIP on main: abc base']];
let listing = [], changes = '', missing = false;
const list = ['stash', 'list', '--format=%H%n%P%n%gd%n%gs%n%at%n%ct', '-z'];
const show = n => ['stash', 'show', 'stash@{' + n + '}', '--name-status', '-z', '-u'];
repo.repository.exec = args => {
  calls.push(args);
  if (args[0] === 'ls-tree') {
    return { stdout: '100644 blob ' + wip + ' 9\tnew file.txt\n040000 tree ' + index + ' -\tdir\n' };
  }
  if (args[1] === 'list') {
    return { stdout: listing.map(([hash, subject], n) =>
      [hash, [first, index, ...(hash === older ? [third] : [])].join(' '),
        'stash@{' + n + '}', subject, '1699999999', '1700000000'].join('\n') + '\0').join('') };
  }
  assert.equal(args[1], 'show');
  if (missing) throw { stderr: 'No stash found' };
  const slot = Number(args[2].match(/\d+/)[0]);
  const selected = listing[slot][0];
  return { stdout: changes ?? ('M\0' + selected[0] + '.txt\0'), exitCode: 0 };
};
const view = 'git.stashView', open = 'git.repositories.stashView';
const copy = 'git.repositories.copyStashName', branch = 'git.repositories.stashCopyBranchName';
function invoke(id, artifact) { return center[bindings.get(id)](repo, artifact); }
function check(...expected) { assert.deepEqual(calls.splice(0), expected); }
function side(uri) {
  if (!uri) return null;
  assert.equal(uri.scheme, 'git');
  const { path, ref } = fromGitUri(uri);
  return [path, ref];
}
function resources(n) {
  assert.equal(views.length, 1);
  const { multiDiffSourceUri, title, resources } = views.pop();
  assert.equal(title, 'Git Stash #' + n + ': same');
  assert.equal(multiDiffSourceUri.scheme, 'git-stash');
  assert.deepEqual(fromGitUri(multiDiffSourceUri), { path: repo.root, ref: 'stash@{' + n + '}' });
  return resources.map(r => [side(r.originalUri), side(r.modifiedUri)]);
}
(async () => {
  assert.equal(gitProvider.isReadonly, true);
  for (const id of [view, open]) {
    assert.equal(contributes.commands.find(c => c.command === id).enablement, '!operationInProgress');
  }
  assert(contributes.menus['git.stash'].some(c => c.command === view));
  assert(contributes.menus.commandPalette.some(c => c.command === view && c.when !== 'false'));
  for (const id of [open, copy, branch]) {
    assert.match(contributes.menus['scm/artifact/context'].find(c => c.command === id).when, /stashes/);
  }
  pick = 0;
  await invoke(view);
  assert.match(choices[0].label, /no stashes/);
  assert.deepEqual(await provider.provideArtifacts('stashes'), []);
  check(list, list);
  listing = entries;
  pick = undefined;
  await invoke(view);
  assert.deepEqual(choices.map(c => [c.label, c.description]), [
    ['#0: same', 'now • main'], ['#1: same', 'now • topic/part'], ['#2: WIP (abc base)', 'now • main'],
  ]);
  const items = await provider.provideArtifacts('stashes');
  assert.deepEqual(items.map(a => [a.id, a.name, a.description]), [
    ['stash@{0}', 'same', 'main'], ['stash@{1}', 'same', 'topic/part'], ['stash@{2}', 'WIP (abc base)', 'main'],
  ]);
  const artifact = items[1];
  assert.equal(artifact.timestamp, 1700000000000);
  assert.equal(artifact.command.command, open);
  await invoke(copy, artifact);
  await invoke(branch, artifact);
  assert.deepEqual(clipboard, ['same', 'topic/part']);
  check(list, list, list);
  assert.equal(views.length, 0);

  changes = ['R100', 'old.txt', '中文 😀.txt', 'A', 'staged', 'M', 'both', 'D', 'gone',
    'A', 'new file.txt', 'A', 'dir/nested', ''].join('\0');
  pick = 1;
  for (const id of [view, open]) {
    await invoke(id, artifact);
    check(list, show(1), ['ls-tree', '-l', third]);
    assert.deepEqual(resources(1), [
      [['/repo/old.txt', first], ['/repo/中文 😀.txt', older]],
      [null, ['/repo/staged', older]],
      [['/repo/both', first], ['/repo/both', older]],
      [['/repo/gone', first], null],
      [null, ['/repo/new file.txt', third]],
      // The pinned non-recursive tree lookup misses nested untracked paths.
      [null, ['/repo/dir/nested', older]],
    ]);
  }

  // Record upstream positional behavior, not the desired Alula identity check.
  changes = undefined;
  listing = [['d'.repeat(40), 'On other: inserted'], ...entries];
  await invoke(open, artifact);
  check(list, show(1));
  assert.deepEqual(resources(1)[0][1], ['/repo/a.txt', newest]);
  listing = entries;
  afterPick = () => { listing = listing.slice(1); };
  await invoke(view);
  check(list, show(1), ['ls-tree', '-l', third]);
  assert.deepEqual(resources(1)[0][1], ['/repo/c.txt', older]);
  afterPick = undefined;
  listing = [];
  await invoke(open, artifact);
  await invoke(branch, artifact);
  check(list, list);
  assert.deepEqual(clipboard, ['same', 'topic/part']);
  listing = entries;
  changes = '';
  await invoke(open, artifact);
  missing = true;
  await invoke(open, artifact);
  check(list, show(1), list, show(1));
  assert.equal(views.length, 0);
  console.log('PASS stash picker, artifacts, copies, read-only rename/index/untracked URIs, positional drift, empty and missing rows');
})().catch(error => { console.error(error); process.exitCode = 1; });
