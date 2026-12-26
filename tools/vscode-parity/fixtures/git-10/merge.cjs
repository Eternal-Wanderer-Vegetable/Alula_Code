// Execute both user-facing merge commands, the real reference picker, the
// repository operation wrapper and Git argument/error handling. Only Git
// process output, repository status and the host UI are simulated.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(),
  '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const root = path.join(checkout, 'extensions/git');
const json = file => JSON.parse(fs.readFileSync(path.join(root, file), 'utf8'));
const { commands, menus, configuration } = json('package.json').contributes;
const strings = json('package.nls.json');
const settings = Object.fromEntries(Object.entries(configuration.properties).map(([key, value]) => [key, value.default]));
const merge = 'git.merge', artifact = 'git.repositories.merge', abort = 'git.mergeAbort';
const visible = 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0';
for (const [id, title, when, enablement] of [
  [merge, 'Merge...', visible, '!operationInProgress'],
  [artifact, 'Merge', 'false', '!operationInProgress'],
  [abort, 'Abort Merge', visible + ' && gitMergeInProgress', 'gitMergeInProgress'],
]) {
  const entry = commands.find(c => c.command === id);
  assert.equal(strings[entry.title.slice(1, -1)], title);
  assert.equal(entry.enablement, enablement);
  assert.equal(menus.commandPalette.find(c => c.command === id).when, when);
}
for (const menu of ['scm/title', 'scm/repository']) {
  assert.equal(menus[menu].find(c => c.submenu === 'git.branch').when, 'scmProvider == git');
}
assert.equal(menus['git.branch'].find(c => c.command === merge).group, '1_merge@1');
assert.equal(menus['scm/artifact/context'].find(c => c.command === artifact).when, 'scmProvider == git && scmArtifactGroupId == branches');
assert(!commands.some(c => c.command === '_git.mergeBranch' || c.command === 'git.mergeContinue'));

function source(file) {
  return ts.createSourceFile(file, fs.readFileSync(path.join(root, 'src', file + '.ts'), 'utf8'), ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isTypeAliasDeclaration(n) && !ts.isInterfaceDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
const extract = (unit, name) => declaration(unit, name).getText().replace(/^export /, '');
function methods(unit, type, keys) {
  return keys.map(key => declaration(unit, type).members.find(n => n.name?.text === key && n.body).getText()).join('\n');
}
const center = source('commands'), operations = source('operation'), provider = source('artifactProvider');
const repo = source('repository'), cli = source('git'), constants = source('api/git.constants');
const code = [
  extract(constants, 'RefType'), extract(constants, 'GitErrorCodes'),
  extract(operations, 'OperationKind'), extract(operations, 'Operation'),
  ...['RefItemSeparator', 'RefItem', 'BranchItem', 'MergeItem', 'RefProcessor', 'RefItemsProcessor'].map(k => extract(center, k)),
  'class Center {', methods(center, 'CommandCenter', ['merge', 'pickRef', 'artifactMerge', 'abortMerge', 'mergeBranch',
    'createCommand', 'showErrorNotification']), '}',
  extract(provider, 'sortRefByName'), 'class Artifacts {', methods(provider, 'GitArtifactProvider', ['provideArtifacts']), '}',
  extract(repo, 'RepositoryState'), 'class Repo {',
  methods(repo, 'Repository', ['merge', 'mergeAbort', 'getRefs', 'run', 'retryRun']), '}',
  ...['GitError', 'getGitErrorCode', 'REFS_FORMAT', 'REFS_WITH_DETAILS_FORMAT', 'parseRefs'].map(k => extract(cli, k)),
  'class GitRepository {', methods(cli, 'Repository', ['merge', 'mergeAbort', 'getRefs']), '}',
].join('\n');
const compiled = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const registry = new Map(), picks = [], notifications = [], executed = [];
let choice, showChanges = false;
const window = {
  createQuickPick() {
    const pick = {
      show() { assert.equal(this.busy, true); },
      onDidHide(fn) { this.hide = fn; },
      onDidAccept(fn) {
        assert.equal(this.busy, false);
        this.activeItems = this.items.filter(i => i instanceof types.MergeItem && i.refId === choice);
        if (choice === undefined) this.hide();
        else { assert.equal(this.activeItems.length, 1); fn(); }
      },
      dispose() { this.disposed = true; },
    };
    picks.push(pick);
    return pick;
  },
  showWarningMessage(...args) { notifications.push(['warning', ...args]); return showChanges ? 'Show Changes' : undefined; },
  showErrorMessage(...args) { notifications.push(['error', ...args]); },
  showInformationMessage(...args) { notifications.push(['information', ...args]); },
};
const mocks = {
  window, Uri: { file: fsPath => ({ fsPath }) }, QuickPickItemKind: { Separator: -1 }, dispose() {},
  Icons: { head: 'head', branch: 'branch' }, coalesce: items => items.filter(Boolean), fromNow: () => 'now',
  workspace: { getConfiguration: section => ({ get: (key, fallback) => settings[section + '.' + key] ?? fallback }) },
  l10n: { t: (message, ...args) => message.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
  commands: { executeCommand: id => executed.push(id) },
  command: (id, options) => (_, key) => { registry.set(id, { key, options }); },
};
const types = new Function(...Object.keys(mocks), compiled +
  '\nreturn { Center, Artifacts, Repo, GitRepository, GitError, getGitErrorCode, RepositoryState, MergeItem };')(...Object.values(mocks));

const hash = 'a'.repeat(40), peeled = 'b'.repeat(40);
const refs = [
  'refs/heads/main', 'refs/tags/main', 'refs/remotes/origin/HEAD', 'refs/remotes/up/main',
  'refs/tags/v1', 'refs/heads/topic', 'refs/remotes/up/feature', 'refs/heads/dir/中文',
  'refs/remotes/up/HEAD', 'refs/tags/topic', 'refs/stash',
];
function rows(args) {
  const format = args[args.indexOf('--format') + 1];
  const withDetails = format.includes('%(authorname)');
  const pattern = args.find(a => a.startsWith('refs/'));
  return refs.filter(r => !pattern || r.startsWith(pattern + '/')).map(r => {
    const fields = [r, hash, r === 'refs/tags/v1' ? peeled : ''];
    if (withDetails) fields.push(peeled, '', '作者', '', '1700000000', '', 'title 😀', '', '[ahead 2, behind 1]');
    return fields.join('\0');
  }).join('\n');
}

let result = {}, mergeHead = false;
const calls = [], refresh = [], errors = [];
const git = Object.assign(new types.GitRepository(), {
  _git: { compareGitVersionTo: () => 1 },
  async exec(args) {
    calls.push(args);
    if (args[0] === 'for-each-ref') return { stdout: rows(args) };
    assert.equal(args[0], 'merge');
    if (result.mergeHead !== undefined) mergeHead = result.mergeHead;
    if (result.failed) {
      throw new types.GitError({ ...result, gitErrorCode: types.getGitErrorCode(result.stderr || '') });
    }
    return { stdout: result.stdout };
  },
});
const repository = Object.assign(new types.Repo(), {
  root: '/repo', sourceControl: {}, repository: git, state: types.RepositoryState.Idle,
  HEAD: { name: 'main', type: 0, upstream: { remote: 'up', name: 'main' } },
  _operations: { start() {}, end() {} }, _onRunOperation: { fire() {} },
  _onDidRunOperation: { fire({ error }) { if (error) errors.push(error.gitErrorCode); } },
  optimisticUpdateEnabled: () => false,
  updateModelState() {
    this.mergeInProgress = mergeHead;
    refresh.push(mergeHead);
  },
});
const artifacts = Object.assign(new types.Artifacts(), { repository, logger: { error(...args) { assert.fail(String(args)); } } });
const dispatcher = Object.assign(new types.Center(), {
  model: { getRepository: arg => arg === repository.sourceControl ? repository : undefined },
  telemetryReporter: { sendTelemetryEvent() {} },
});
const handlers = new Map();
for (const id of [merge, artifact, abort]) {
  const { key, options } = registry.get(id);
  assert.equal(options.repository, true);
  handlers.set(id, dispatcher.createCommand(id, key, dispatcher[key], options));
}
const run = (id, ...args) => handlers.get(id)(repository.sourceControl, ...args);

(async () => {
  await run(merge); // Cancel after the references arrive.
  const picker = picks.at(-1);
  assert.equal(picker.placeholder, 'Select a branch or tag to merge from');
  assert.equal(picker.sortByLabel, false);
  assert.equal(picker.disposed, true);
  assert.deepEqual(picker.items.map(item => item.label), [
    'branches', '$(git-branch) topic', '$(git-branch) dir/中文',
    'remote branches', '$(cloud) up/feature', '$(cloud) up/HEAD', 'tags', '$(tag) v1', '$(tag) topic',
  ]);
  assert.equal(picker.items[1].description, '1↓ 2↑$(circle-small-filled)now');
  assert.equal(picker.items[1].detail, '作者$(circle-small-filled)aaaaaaa$(circle-small-filled)title 😀');
  assert.equal(picker.items.find(x => x.refName === 'v1').ref.commit, peeled);
  assert.equal(calls.length, 1);
  assert.deepEqual(calls[0].slice(0, 4), ['for-each-ref', '--sort', '-committerdate', '--format']);
  assert(calls[0][4].includes('%(upstream:track)'));
  assert.deepEqual(refresh, []);

  // Short names, including the same-name tag and branch, are forwarded
  // without --squash, --no-ff, --autostash or --no-edit by the picker.
  settings['git.showReferenceDetails'] = false;
  settings['git.branchSortOrder'] = 'alphabetically';
  settings['git.commitShortHashLength'] = 9;
  for (const [ref, arg, stdout] of [
    ['refs/heads/topic', 'topic', 'Already up to date.'],
    ['refs/remotes/up/feature', 'up/feature', 'Fast-forward'],
    ['refs/tags/v1', 'v1', "Merge made by the 'ort' strategy."],
    ['refs/tags/topic', 'topic', 'Already up to date.'],
  ]) {
    choice = ref;
    result = { stdout };
    await run(merge);
    assert.deepEqual(calls.at(-2), ['for-each-ref', '--format', '%(refname)%00%(objectname)%00%(*objectname)']);
    assert.deepEqual(calls.at(-1), ['merge', arg]);
    assert.equal(picks.at(-1).items[1].description, 'aaaaaaaaa');
    assert.equal(picks.at(-1).items[1].detail, undefined);
  }
  assert.deepEqual(refresh, [false, false, false, false]);
  assert.deepEqual(notifications, []);

  const count = picks.length;
  const branches = await artifacts.provideArtifacts('branches');
  assert.deepEqual(branches.map(b => b.id), ['refs/heads/dir/中文', 'refs/heads/main', 'refs/heads/topic']);
  assert.equal(branches[1].icon, 'head');
  assert.equal(calls.at(-1).at(-1), 'refs/heads');
  await run(artifact);
  assert.equal(calls.at(-1)[0], 'for-each-ref');
  await run(artifact, branches[2]);
  assert.deepEqual(calls.at(-1), ['merge', 'refs/heads/topic']);
  assert.equal(picks.length, count);

  // The Git executable decides whether edits overlap. DirtyWorkTree uses
  // the extension's shared checkout wording even for a merge.
  result = { failed: true, stderr: 'Please commit your changes or stash them before you merge.' };
  await run(artifact, branches[0]);
  assert.equal(errors.at(-1), 'DirtyWorkTree');
  assert.deepEqual(notifications.at(-1).slice(0, 3), ['error', 'Please clean your repository working tree before checkout.', { modal: true }]);
  assert.equal(repository.mergeInProgress, false);

  result = { failed: true, mergeHead: true, stdout: 'Auto-merging x\nCONFLICT (content): Merge conflict in x\n' };
  showChanges = true;
  await run(merge);
  assert.equal(errors.at(-1), 'Conflict');
  assert.equal(repository.mergeInProgress, true);
  assert.deepEqual(notifications.at(-1), ['warning', 'There are merge conflicts. Please resolve them before committing your changes.',
    { modal: false }, 'Show Changes']);
  assert.deepEqual(executed, ['workbench.view.scm']);
  result = { failed: true, stderr: 'error: Entry x not uptodate. Cannot merge.' };
  await run(abort);
  assert.deepEqual(calls.at(-1), ['merge', '--abort']);
  assert.equal(repository.mergeInProgress, true);
  assert.equal(notifications.at(-1)[1], 'Git: Entry x not uptodate. Cannot merge.');
  result = { mergeHead: false };
  await run(abort);
  assert.deepEqual(calls.at(-1), ['merge', '--abort']);
  assert.deepEqual(refresh.slice(-3), [true, true, false]);
  assert.equal(repository.mergeInProgress, false);

  // This private API is not a picker option. Only this route adds --no-edit.
  types.GitRepository.prototype.exec = git.exec;
  dispatcher.git = { getRepositoryDotGit: async () => ({}) };
  result = { stdout: 'Already up to date.\n' };
  assert.equal(await dispatcher.mergeBranch('/repo', 'topic'), 'Already up to date.');
  assert.deepEqual(calls.at(-1), ['merge', 'topic', '--no-edit']);
  console.log('PASS git-10 merge: entries, picker groups and exclusions, ambiguity, artifacts, arguments, messages, refresh and abort retry');
})().catch(error => { console.error(error); process.exitCode = 1; });
