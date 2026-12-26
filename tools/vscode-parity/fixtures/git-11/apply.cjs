// Execute the pinned commands, write lifecycle, error handler and artifact refresh
// with an in-memory editor host and simulated Git responses. No stash is mutated.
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
function declaration(unit, name) {
  return unit.statements.find(n => (!ts.isTypeAliasDeclaration(n) && n.name?.text === name) ||
    (ts.isVariableStatement(n) && n.declarationList.declarations[0].name.text === name));
}
function methods(unit, type, names) {
  const cls = declaration(unit, type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
const commands = parse('commands.ts'), git = parse('git.ts');
const operations = declaration(parse('operation.ts'), 'Operation').declarationList.declarations[0].initializer;
const source = [
  'const Operation = { ' + operations.properties.find(p => p.name.text === 'Stash').getText() + ' };',
  declaration(parse('uri.ts'), 'fromGitUri').getText().replace(/^export /, ''),
  declaration(parse('util.ts'), 'filterEvent').getText().replace(/^export /, ''),
  declaration(parse('artifactProvider.ts'), 'GitArtifactProvider').getText().replace(/^export /, ''),
  declaration(commands, 'StashItem').getText(),
  ...['STASH_FORMAT', 'stashRegex', 'parseGitStashes'].map(key => declaration(git, key).getText()),
  'class Center {', methods(commands, 'CommandCenter', ['createCommand', 'showErrorNotification',
    'pickStash', 'getStashFromUri', 'stashApply', 'stashPop', 'stashApplyLatest', 'stashPopLatest',
    'stashApplyEditor', 'stashPopEditor', 'artifactStashApply', 'artifactStashPop']),
  '} class Repo {', methods(parse('repository.ts'), 'Repository',
    ['run', 'retryRun', 'getStashes', 'applyStash', 'popStash']),
  '} class Backend {', methods(git, 'Repository', ['getStashes', 'applyStash', 'popStash', 'popOrApplyStash']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const bindings = new Map(), events = [];
let pick, listing, failure, afterPick, target;
const mocks = {
  command: (id, options = {}) => (_, key) => { bindings.set(id, { key, options }); },
  l10n: { t: (s, value) => s.replace('{0}', value) },
  GitError: class extends Error {}, GitErrorCodes: new Proxy({}, { get: (_, key) => key }),
  OperationKind: { Stash: 'stash' }, RepositoryState: { Idle: 'idle' },
  Icons: {}, workspace: {}, EventEmitter: class { fire(groups) { events.push(groups); } },
  commands: { executeCommand: id => events.push(id) },
  window: {
    async showQuickPick(items, { placeHolder }) {
      const rows = await items;
      events.push([placeHolder, ...rows.map(item => item.label)]);
      afterPick?.();
      return rows[pick];
    },
    showInformationMessage(message) { events.push(message); },
    showErrorMessage(text, options, ...buttons) { events.push(['error', text, options.modal, ...buttons]); },
    showWarningMessage(text, options, ...buttons) {
      events.push(['warning', text, options.modal, ...buttons]);
      return buttons[0];
    },
  },
};
const { Center, Repo, Backend, GitArtifactProvider } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Repo,Backend,GitArtifactProvider};')(...Object.values(mocks));
const center = new Center(), repo = new Repo();
center.telemetryReporter = { sendTelemetryEvent() {} };
center.model = { getRepository: arg => arg === repo || arg === '/repo' ? repo : undefined };
const invoke = new Map();
for (const [id, { key, options }] of bindings) {
  invoke.set(id, center.createCommand(id, key, center[key], options));
  assert.equal(contributes.commands.find(c => c.command === id).enablement, '!operationInProgress');
}
assert.equal(invoke.size, 8);
repo.state = 'idle';
repo._operations = { start() {}, end() {} };
repo._onRunOperation = { fire() {} };
repo.historyProvider = { onDidChangeHistoryItemRefs() {} };
repo.onDidRunOperation = fn => { repo._onDidRunOperation = { fire: fn }; };
new GitArtifactProvider(repo, {});
repo.optimisticUpdateEnabled = () => false;
repo.updateModelState = () => events.push('refresh');
repo.repository = new Backend();
const a = 'a'.repeat(40), b = 'b'.repeat(40), c = 'c'.repeat(40);
const list = ['stash', 'list', '--format=%H%n%P%n%gd%n%gs%n%at%n%ct', '-z'];
repo.repository.exec = args => {
  events.push(args);
  if (args[1] === 'list') {
    return { stdout: listing.map((oid, n) =>
      [oid, a + ' ' + c, 'stash@{' + n + '}', 'On main: same', '1', '2'].join('\n') + '\0').join('') };
  }
  target = listing[args.length === 2 ? 0 : Number(args[2].match(/\d+/)[0])];
  if (failure) throw failure;
};
const close = 'workbench.action.closeActiveEditor';
const uri = (ref, path = '/repo') => ({ scheme: 'git-stash', query: JSON.stringify({ path, ref }) });
const finished = ['refresh', ['stashes']];
function check(...expected) { assert.deepEqual(events.splice(0), expected); }
(async () => {
  const menus = contributes.menus;
  for (const menu of ['editor/title', 'scm/artifact/context']) {
    const entry = menus[menu].find(e => e.alt?.includes('stashPop'));
    assert.equal(entry.command.replace('Apply', 'Pop'), entry.alt);
    assert.match(entry.when, /git-stash|stashes/);
  }
  for (const verb of ['Apply', 'Pop']) {
    const id = 'git.stash' + verb, latest = id + 'Latest', editor = id + 'Editor';
    const row = 'git.repositories.stash' + verb;
    const action = verb.toLowerCase(), cmd = ['stash', action];
    const placeholder = 'Pick a stash to ' + action;
    const picker = [placeholder, '#0: same', '#1: same'];
    for (const command of [id, latest]) {
      assert(menus['git.stash'].some(e => e.command === command));
      assert.match(menus.commandPalette.find(e => e.command === command).when, /gitOpenRepositoryCount/);
    }
    assert(menus['scm/artifact/context'].some(e => e.command === row && e.group.startsWith('2_apply')));
    listing = [];
    pick = 0;
    await invoke.get(id)(repo);
    check(list, [placeholder, '$(info) This repository has no stashes.']);
    await invoke.get(latest)(repo);
    check(list, 'There are no stashes in the repository.');
    await invoke.get(editor)(uri('stash@{1}'));
    check(list);
    listing = [a, b];
    pick = undefined;
    await invoke.get(id)(repo);
    check(list, picker);
    await invoke.get(latest)(repo);
    check(list, cmd, ...finished);
    assert.equal(target, a);
    for (pick of [0, 1]) {
      const ref = 'stash@{' + pick + '}', selected = [...cmd, ref];
      await invoke.get(id)(repo);
      check(list, picker, selected, ...finished);
      assert.equal(target, listing[pick]);
      await invoke.get(row)(repo, { id: ref });
      check(selected, ...finished);
      await invoke.get(editor)(uri(ref));
      check(list, close, selected, ...finished);
    }
    await invoke.get(row)(repo, { id: 'invalid' });
    await invoke.get(editor)(uri('invalid'));
    await invoke.get(editor)(uri('stash@{1}', '/other'));
    await invoke.get(editor)({ scheme: 'file' });
    check();

    // A new stash inserted while the picker is open redirects the upstream
    // command to a different object. This records the reference's limitation.
    pick = 1;
    afterPick = () => { listing = [c, a, b]; };
    const selected = [...cmd, 'stash@{1}'];
    await invoke.get(id)(repo);
    check(list, picker, selected, ...finished);
    assert.equal(target, a);
    afterPick = undefined;
    listing = [a, b];

    failure = { stdout: 'Auto-merging both.txt\nCONFLICT (content): Merge conflict in both.txt' };
    await invoke.get(editor)(uri('stash@{1}'));
    assert.equal(failure.gitErrorCode, 'StashConflict');
    check(list, close, selected, ...finished,
      ['warning', 'There are merge conflicts while applying the stash. Please resolve them before committing your changes.',
        false, 'Show Changes'], 'workbench.view.scm');
    for (const [stderr, errorCode] of [
      ['No stash found.', 'NoStashFound'],
      ['error: Your local changes to the following files would be overwritten by merge:', 'LocalChangesOverwritten'],
      ['new.txt already exists, no checkout\nerror: could not restore untracked files from stash', undefined],
    ]) {
      failure = { stderr };
      await invoke.get(row)(repo, { id: 'stash@{1}' });
      assert.equal(failure.gitErrorCode, errorCode);
      check(selected, ...finished, ['error', 'Git: ' + stderr.replace(/^error: /, '').split('\n')[0],
        true, 'Open Git Log', 'Show Command Output']);
    }
    failure = undefined;
  }
  console.log('PASS eight stash Apply/Pop commands, picker drift, latest, artifact, editor close, refresh on success and failure, conflicts and no extra drop');
})().catch(error => { console.error(error); process.exitCode = 1; });
