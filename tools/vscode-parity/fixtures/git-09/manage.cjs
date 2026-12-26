// Execute pinned branch commands, both repository layers and the real ref picker
// processors. Git responses, matcher functions and editor UI are in memory.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

function parse(file) {
  const src = fs.readFileSync(path.join(checkout, 'extensions/git/src', file), 'utf8');
  return ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => (ts.isFunctionDeclaration(n) || ts.isClassDeclaration(n))
    && n.name?.text === name);
}
function methods(unit, type, names) {
  const cls = declaration(unit, type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
const commands = parse('commands.ts'), git = parse('git.ts');
const source = [
  ...['sanitizeBranchName', 'RefItemSeparator', 'RefItem', 'BranchItem', 'BranchDeleteItem',
    'RefProcessor', 'RefItemsProcessor'].map(name => declaration(commands, name).getText()),
  declaration(git, 'getGitErrorCode').getText(),
  'class Center {', methods(commands, 'CommandCenter', ['promptForBranchName', 'renameBranch',
    'deleteBranch', 'deleteBranch2', 'artifactDeleteBranch', '_deleteBranch']),
  '} class Repo {', methods(parse('repository.ts'), 'Repository',
    ['renameBranch', 'deleteBranch', 'isBranchProtected']),
  '} class Git {', methods(git, 'Repository', ['renameBranch', 'deleteBranch']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;
const config = { branchPrefix: 'dev/', branchWhitespaceChar: '-', branchValidationRegex: '^dev/',
  branchProtectionPrompt: 'alwaysPrompt', showReferenceDetails: true };
const events = [], answers = [];
let input, box, pick, stderr;
const mocks = {
  command: () => () => {}, dispose() {}, Uri: { file: value => value },
  l10n: { t: (s, value) => s.replace('{0}', value) },
  workspace: { getConfiguration: () => ({ get: (key, fallback) => config[key] ?? fallback }) },
  Operation: { RenameBranch: 'rename', DeleteBranch: 'delete' },
  RefType: { Head: 0, RemoteHead: 1, Tag: 2 },
  GitErrorCodes: new Proxy({}, { get: (_, name) => name }),
  InputBoxValidationSeverity: { Info: 1 },
  window: {
    createInputBox: () => box = {
      show() { this.initial = this.value; this.initialMessage = this.validationMessage; },
      dispose() {},
      onDidHide(fn) { this.cancel = fn; },
      onDidAccept(fn) { this.accept = fn; },
      onDidChangeValue(fn) {
        if (input === undefined) return this.cancel();
        this.value = input;
        fn(input);
        if (typeof this.validationMessage === 'string') this.cancel();
        else this.accept();
      },
      onDidTriggerButton() {},
    },
    showErrorMessage: message => events.push(['error', message]),
    showInformationMessage: message => events.push(['info', message]),
    showWarningMessage(message, options, button) {
      assert.deepEqual(options, { modal: true });
      assert.equal(button, 'Delete Branch');
      events.push(['warning', message]);
      return answers.shift() ? button : undefined;
    },
  },
};
const { Center, Repo, Git, getGitErrorCode } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Repo,Git,getGitErrorCode};')(...Object.values(mocks));
const center = new Center(), repo = new Repo();
repo.repository = new Git();
repo.run = (_, fn) => fn();
repo.repository.exec = args => {
  events.push(args);
  if (stderr) {
    const error = Object.assign(new Error(stderr), { gitErrorCode: getGitErrorCode(stderr) });
    stderr = undefined;
    throw error;
  }
};
repo.repository.config = (...args) => events.push(args);
const active = { id: 'refs/heads/dev/main', name: 'dev/main' };
const upstream = { id: 'refs/remotes/origin/main', name: 'origin/main' };
const topic = { id: 'refs/heads/topic/part', name: 'topic/part' };
const graph = { references: [active, upstream, topic] };
repo.HEAD = { name: active.name, upstream: { remote: 'origin', name: 'main' } };
repo.historyProvider = { currentHistoryItemRef: active, currentHistoryItemRemoteRef: upstream };
repo.branchProtection = new Map([['', [{ include: name => [active.name, topic.name].includes(name) }]]]);
repo.getRefs = query => {
  assert.equal(query.pattern, 'refs/heads');
  if ('includeCommitDetails' in query) assert.equal(query.includeCommitDetails, true);
  return [active.name, upstream.name, 'origin/HEAD', topic.name, 'dev/taken'].map(name => ({ name, type: 0 }));
};
center.pickRef = async (items, placeholder) => {
  assert.equal(placeholder, 'Select a branch to delete');
  const choices = (await items).filter(item => item.refName);
  assert.deepEqual(choices.map(item => item.refName), [topic.name, 'dev/taken']);
  return choices.find(item => item.refName === pick);
};
function check(...expected) {
  assert.deepEqual(events.splice(0), expected);
  assert.equal(answers.length, 0);
  assert.equal(stderr, undefined);
}
const remove = ['branch', '-d', topic.name], force = ['branch', '-D', topic.name];
const cleanup = ['unset', 'local', 'branch.topic/part.vscode-merge-base'];
const permanent = ['warning', 'Are you sure you want to delete branch "topic/part"? This action will permanently remove the branch reference from the repository.'];
const unmerged = ['warning', 'The branch "topic/part" is not fully merged. Delete anyway?'];
const notMerged = "error: the branch 'topic/part' is not fully merged";
(async () => {
  assert(repo.isBranchProtected());
  assert(repo.isBranchProtected(topic));
  assert(!repo.isBranchProtected({ name: 'dev/taken' }));
  await center.renameBranch(repo);
  assert.equal(box.initial, active.name);
  assert.deepEqual(box.valueSelection, [4, 8]);
  assert.match(box.initialMessage, /already exists/);
  check();
  input = 'dev/taken';
  await center.renameBranch(repo);
  assert.equal(box.validationMessage, 'Branch "dev/taken" already exists');
  check();
  input = 'dev/new name';
  await center.renameBranch(repo);
  assert.equal(box.validationMessage.severity, 1);
  const rename = ['branch', '-m', 'dev/new-name'];
  check(rename);
  stderr = "fatal: A branch named 'dev/new-name' already exists";
  await center.renameBranch(repo);
  check(rename, ['error', 'A branch named "dev/new-name" already exists']);
  stderr = "fatal: 'dev/new-name' is not a valid branch name";
  await center.renameBranch(repo);
  check(rename, ['error', 'Invalid branch name']);

  await center.deleteBranch(repo);
  check();
  pick = topic.name;
  await center.deleteBranch(repo);
  check(remove, cleanup);
  await center.deleteBranch2(repo, graph, 'refs/heads/missing');
  check();
  await center.deleteBranch2(repo, graph, active.id);
  check(['info', 'The active branch cannot be deleted.']);
  await center.deleteBranch2(repo, graph, upstream.id);
  check(['info', 'The remote branch of the active branch cannot be deleted.']);
  await center.deleteBranch2(repo, graph, topic.id);
  check(remove, cleanup);
  stderr = notMerged;
  await center.deleteBranch2(repo, graph, topic.id);
  check(remove, unmerged);
  await center.artifactDeleteBranch(repo, topic);
  check(permanent);
  answers.push(true);
  await center.artifactDeleteBranch(repo, topic);
  check(permanent, remove, cleanup);
  for (const agree of [false, true]) {
    answers.push(true, agree);
    stderr = notMerged;
    await center.artifactDeleteBranch(repo, topic);
    check(permanent, remove, unmerged, ...(agree ? [force, cleanup] : []));
  }
  await center.deleteBranch(repo, topic.name, true);
  check(force, cleanup);
  for (const name of [active.name, topic.name]) {
    stderr = "error: cannot delete branch '" + name + "' used by worktree at '/fixture'";
    await assert.rejects(center.deleteBranch(repo, name), /used by worktree/);
    check(['branch', '-d', name]);
  }
  console.log('PASS current rename, protected names, filtered picker, graph guards, repository prompts, force retry, worktree refusal and config cleanup');
})().catch(error => { console.error(error); process.exitCode = 1; });
