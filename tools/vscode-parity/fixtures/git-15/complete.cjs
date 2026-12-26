// Run the pinned workbench, editor group and Git command against in-memory
// file and index services. No actual save, stage, timer or dialog is invoked.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { api, ts } = require('./markers.cjs');
const git = path.join(process.argv[2], 'extensions/git');
const browser = path.join(api, '../../contrib/mergeEditor/browser');
const json = name => JSON.parse(fs.readFileSync(path.join(git, name), 'utf8'));
const { commands, menus, configuration, keybindings } = json('package.json').contributes;
const gitId = 'git.acceptMerge', editorId = 'mergeEditor.acceptMerge';
const entry = commands.find(c => c.command === gitId);
assert.equal(json('package.nls.json')[entry.title.slice(1, -1)], 'Complete Merge');
assert.equal(entry.enablement, 'isMergeEditor && mergeEditorResultUri in git.mergeChanges');
assert.equal(menus['editor/content'].find(c => c.command === gitId).when,
  'isMergeResultEditor && mergeEditorBaseUri =~ /^(git|file):/ && mergeEditorResultUri in git.mergeChanges');
assert(!keybindings.some(k => k.command === gitId));
assert(!menus.commandPalette.some(c => c.command === gitId && c.when === 'false'));

function source(file, root = browser) {
  return ts.createSourceFile(file, fs.readFileSync(path.join(root, file + '.ts'), 'utf8'), ts.ScriptTarget.Latest, true);
}
const extension = file => source(file, path.join(git, 'src'));
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isTypeAliasDeclaration(n) && !ts.isInterfaceDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
const extract = (unit, name) => declaration(unit, name).getText().replace(/^export /, '');
function methods(unit, cls, keys) {
  const members = declaration(unit, cls).members;
  return keys.map(k => members.find(m => m.body && m.name?.text === k).getText()).join('\n');
}
function statement(unit, prefix) {
  function find(node) {
    if (ts.isStatement(node) && node.getText().startsWith(prefix)) return node;
    return ts.forEachChild(node, find);
  }
  return find(unit).getText();
}
const action = source('commands/commands'), input = source('mergeEditorInput'), model = source('model/mergeEditorModel');
const repository = extension('repository'), cli = extension('git'), operations = extension('operation');
const code = [
  extract(action, 'MergeEditorAction2'), extract(action, 'AcceptMerge'),
  statement(source('mergeEditor.contribution'), 'registerAction2(AcceptMerge)'),
  extract(model, 'ModifiedBaseRangeData'), extract(model, 'MarkAsHandledUndoRedoElement'),
  'class MergeEditorModel { initialize(resultCodeEditorView) {',
  statement(model, 'this.unhandledConflictsCount ='), statement(model, 'this.hasUnhandledConflicts ='),
  statement(source('view/viewModel'), 'this._register(resultCodeEditorView.editor.onDidChangeModelContent('), '}',
  methods(model, 'MergeEditorModel', ['setState', 'isHandled', 'setHandled']), '}',
  'class WorkspaceInput {', methods(source('mergeEditorInputModel'), 'WorkspaceMergeEditorInputModel',
    ['reportClose', 'accept', 'save', 'revert', 'resultUri', 'shouldConfirmClose', 'confirmClose']), '}',
  extract(source('../common/mergeEditor'), 'StorageCloseWithConflicts'),
  'class MergeEditorInput { constructor() {', statement(input, 'this.closeHandler ='), '}',
  methods(input, 'MergeEditorInput', ['save', 'revert', 'isDirty']), '}',
  'class TextFile {', methods(source('../../../services/textfile/common/textFileEditorModel'), 'TextFileEditorModel', ['save']), '}',
  'class Group {', methods(source('../../../browser/parts/editor/editorGroupView'), 'EditorGroupView',
    ['closeEditor', 'doCloseEditorWithConfirmationHandling', 'handleCloseConfirmation', 'doHandleCloseConfirmation', 'shouldConfirmClose']), '}',
  'class Editors {', methods(source('../../../services/editor/browser/editorService'), 'EditorService', ['closeEditor']), '}',
  'class Center {', methods(extension('commands'), 'CommandCenter', ['acceptMerge']), '}',
  extract(extension('api/git.constants'), 'GitErrorCodes'), extract(operations, 'OperationKind'), extract(operations, 'Operation'),
  extract(repository, 'RepositoryState'), extract(repository, 'ResourceGroupType'),
  'class Repo {', methods(repository, 'Repository', ['add', 'run', 'retryRun', 'updateModelState',
    '_updateModelState', '_updateResourceGroupsState']), '}',
  extract(cli, 'GitError'), extract(cli, 'getGitErrorCode'), extract(cli, 'MAX_CLI_LENGTH'), extract(extension('util'), 'splitInChunks'),
  'class Git {', methods(cli, 'Repository', ['add']), '}',
  'function updateContext() {', statement(extension('model'), 'const updateMergeChanges ='), 'updateMergeChanges(); }',
].join('\n');
const js = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const result = { fsPath: '/repo/结果 😀.txt' }, other = { fsPath: '/repo/other.txt' };
class TabInputTextMerge { constructor(uri) { this.result = uri; } }
class MergeEditor {}
function observableValue(_, value) {
  return { get: () => value, read: () => value, set: v => { value = v; } };
}
function derived(_, get) {
  return { get, read: get, map: fn => derived(null, () => fn(get())) };
}
function fixture({ locks = 0, fail, answers = [], choice = 'cancel', external = false } = {}) {
  const state = { text: 'manual 😀\r\n', disk: 'old', index: undefined, closed: false, log: [], prompts: [], waits: [] };
  const log = msg => state.log.push(msg);
  const dirty = derived(null, () => state.text !== state.disk);
  const dialogs = {
    confirm(prompt) {
      state.prompts.push(prompt);
      log(prompt.primaryButton);
      assert(answers.length, 'unexpected confirmation');
      if (external) state.index = 'resolved externally';
      return { confirmed: answers.shift() };
    },
    prompt(prompt) {
      state.prompts.push(prompt);
      log(prompt.buttons[0].label);
      return { result: (choice === 'cancel' ? prompt.cancelButton : prompt.buttons[choice]).run() };
    },
  };
  const groupTab = { activeTab: { input: new TabInputTextMerge(result) } };
  let actionInstance, gitMethod;
  const localize = (_, text, arg) => text.replace('{0}', arg);
  const mocks = {
    MergeEditor, TabInputTextMerge, window: { tabGroups: { activeTabGroup: groupTab } },
    Action2: class { constructor(desc) { this.desc = desc; } },
    registerAction2: Type => { actionInstance = new Type(); },
    command: id => (_, method) => { assert.equal(id, gitId); gitMethod = method; },
    commands: { executeCommand(id, key, value) {
      if (id === editorId) return runEditor();
      if (id === 'setContext') {
        assert.equal(key, 'git.mergeChanges');
        state.conflicts = value;
      } else log(id);
    } },
    ctxIsMergeEditor: 'isMergeEditor', mergeEditorCategory: 'Merge Editor', KeyMod: { CtrlCmd: 4 }, KeyCode: { Enter: 1 },
    KeybindingWeight: { EditorContrib: 1 }, localize, localize2: localize, basename: uri => path.posix.basename(uri.fsPath),
    IEditorService: 'editors', IDialogService: 'dialogs', Severity: {}, StorageScope: {}, StorageTarget: {},
    ConfirmResult: { SAVE: 0, DONT_SAVE: 1, CANCEL: 2 }, SideBySideEditorInput: class {}, EditorInputCapabilities: {},
    getWindow() {}, SaveReason: { EXPLICIT: 1 }, TextFileEditorModelState: { SAVED: 1 }, isDefined: Boolean,
    assertFn: fn => assert(fn()), console: { log() {} }, timeout: ms => state.waits.push(ms),
    CancellationTokenSource: class {}, CancellationError: class {},
    UndoRedoGroup: class {}, UndoRedoElementType: {}, ModifiedBaseRangeState: {}, observableValue, derived,
    Range: { lift: r => r }, MergeEditorLineRange: { fromLength: (start, length) => ({ start, length }) }, transaction: fn => fn({}),
  };
  const types = 'MergeEditorModel, ModifiedBaseRangeData, WorkspaceInput, MergeEditorInput, TextFile, Group, Editors,' +
    ' Center, Repo, Git, GitError, getGitErrorCode, updateContext, RepositoryState';
  const t = new Function(...Object.keys(mocks), js + '\nreturn {' + types + '};')(...Object.values(mocks));
  assert.deepEqual(actionInstance.desc, {
    id: editorId, title: 'Complete Merge', category: 'Merge Editor', f1: true, precondition: 'isMergeEditor',
    keybinding: [{ primary: 5, weight: 1, when: 'isMergeEditor' }],
  });

  // Two ranges. The line translation and generated text are provided by the
  // host, while the pinned model and view listener decide what is handled.
  const ranges = [1, 3].map(baseRange => ({ baseRange, getEditForBase: effectiveState => ({ effectiveState }) }));
  const model = Object.assign(new t.MergeEditorModel(), {
    modifiedBaseRangeResultStates: observableValue('', new Map(ranges.map(r => [r, new t.ModifiedBaseRangeData(r)]))),
    isUpToDate: observableValue('', true), resultTextModel: { uri: result }, resultTextModelDiffs: { findTouchingDiffs() {} },
    undoRedoService: { pushElement() {} }, attachedHistory: { pushAttachedHistoryElement(item) { state.history = item; } },
    _register() {}, translateResultRangeToBase: r => r,
    findModifiedBaseRangesInRange: ({ start, length }) => ranges.filter(r => start <= r.baseRange && r.baseRange <= start + length),
  });
  model.model = model;
  model.initialize({ editor: { onDidChangeModelContent(fn) { state.edit = (start, end = start) => fn({
    changes: [{ range: { startLineNumber: start, endLineNumber: end } }],
  }); } } });
  state.accept = i => model.setState(ranges[i], {}, true, {});
  state.remaining = () => model.unhandledConflictsCount.get();
  const file = Object.assign(new t.TextFile(), {
    resource: result, isResolved: () => true, trace() {}, hasState: key => key === 1 && !dirty.get(),
    isReadonly: () => fail === 'readonly',
    doSave() {
      if (!dirty.get()) return;
      log('save');
      if (fail === 'write') throw new Error('write failed');
      state.disk = state.text;
    },
    revert() { log('revert'); state.text = state.disk; },
  });
  const inputModel = Object.assign(new t.WorkspaceInput(), {
    model, isDirty: dirty, dateTimeOpened: new Date(), resultTextFileModel: file,
    telemetry: { reportMergeEditorClosed() {} }, _storageService: { getBoolean: () => false }, _dialogService: dialogs,
  });
  const input = Object.assign(new t.MergeEditorInput(), { _inputModel: inputModel, matches: e => e === input, hasCapability: () => false });
  const group = Object.assign(new t.Group(), {
    id: 7, activeEditor: input, editorPartsView: { groups: [] }, hostService: { focus() {} },
    mapEditorToPendingConfirmation: new Map(), logService: { error(err) { throw err; } },
    doCloseEditor(e) { assert.equal(e, input); log('close'); state.closed = true; },
  });
  const editors = Object.assign(new t.Editors(), {
    editorGroupsContainer: { getGroup: id => id === group.id ? group : undefined },
    activeEditorPane: Object.assign(new MergeEditor(), { group, input,
      viewModel: observableValue('', { model }), inputModel: observableValue('', inputModel) }),
  });
  function runEditor() { return actionInstance.run({ get: key => ({ editors, dialogs })[key] }); }

  const cli = Object.assign(new t.Git(), {
    getHEADRef() {}, getRemotes() {}, getSubmodules() {}, getWorktrees() {},
    sanitizeRelativePath: p => path.posix.relative('/repo', p),
    exec(args) {
      assert.deepEqual(args, ['add', '-A', '--', '结果 😀.txt']);
      log('add');
      if (locks-- > 0) {
        const stderr = 'Another git process seems to be running in this repository';
        throw new t.GitError({ stderr, gitErrorCode: t.getGitErrorCode(stderr) });
      }
      state.index = state.disk;
    },
  });
  const resource = resourceUri => ({ resourceUri, clone: () => resource(resourceUri) });
  const repo = Object.assign(new t.Repo(), {
    repository: cli, state: t.RepositoryState.Idle, optimisticUpdateEnabled: () => configuration.properties['git.optimisticUpdate'].default,
    _operations: { start() {}, end() {} }, _onRunOperation: { fire() {} }, _onDidRunOperation: { fire() {} }, closeDiffEditors() {},
    mergeGroup: { resourceStates: [resource(result), resource(other)] }, indexGroup: { resourceStates: [] },
    untrackedGroup: { resourceStates: [] }, workingTreeGroup: { resourceStates: [] },
    getRebaseCommit() {}, isMergeInProgress() {}, isCherryPickInProgress() {}, getInputTemplate() {},
    initIsUsingVirtualFileSystem() {}, getRefs() {}, _sourceControl: {}, _onDidChangeStatus: { fire: updateContext },
    setCountBadge() { if (!state.log.includes('refresh')) log('optimistic'); },
    getStatus() {
      log('refresh');
      const staged = state.index !== undefined;
      if (staged) assert.deepEqual(this.indexGroup.resourceStates.map(r => r.resourceUri), [result]);
      return {
        mergeGroup: (staged ? [other] : [result, other]).map(resource),
        indexGroup: (staged ? [result] : []).map(resource),
      };
    },
  });
  function updateContext() { t.updateContext.call({ openRepositories: [{ repository: repo }] }); }
  updateContext();
  const center = Object.assign(new t.Center(), { model: { getRepository: uri => uri === result ? repo : undefined } });
  return Object.assign(state, { tab: groupTab, git: () => center[gitMethod](other), runEditor, close: () => group.closeEditor() });
}

(async () => {
  let f = fixture();
  f.tab.activeTab = undefined;
  await f.git();
  f.tab.activeTab = { input: {} };
  await f.git();
  f.tab.activeTab = { input: new TabInputTextMerge(other) };
  await f.git();
  assert.deepEqual(f.log, []);

  f = fixture();
  f.edit(1, 3);
  assert.equal(f.remaining(), 2);
  f.edit(1);
  assert.equal(f.remaining(), 1);
  f.history.undo();
  assert.equal(f.remaining(), 2);
  f.history.redo();
  f.accept(1);
  assert.equal(f.remaining(), 0);
  assert.deepEqual(await f.runEditor(), { successful: true });
  assert.deepEqual(f.log, ['save', 'close']);
  assert.equal(f.disk, f.text);
  assert.deepEqual(f.conflicts, [result, other]);

  f = fixture();
  f.accept(0);
  f.accept(1);
  await f.git();
  const staged = ['add', '_chat.editSessions.accept', 'optimistic', 'refresh', 'workbench.view.scm'];
  assert.deepEqual(f.log, ['save', 'close', ...staged]);
  assert.equal(f.index, f.text);
  assert.deepEqual(f.conflicts, [other]);

  const complete = '&&Complete with Conflicts', close = '&&Close with Conflicts';
  f = fixture({ answers: [false, false] });
  f.accept(0);
  assert.deepEqual(await f.runEditor(), { successful: false });
  await f.git();
  assert.deepEqual(f.prompts[0], { message: 'Do you want to complete the merge of 结果 😀.txt?',
    detail: 'The file contains unhandled conflicts.', primaryButton: complete });
  assert.deepEqual(f.log, [complete, complete]);
  assert.equal(f.disk, 'old');
  assert.equal(f.index, undefined);

  f = fixture({ answers: [true, true] });
  await f.git();
  assert.deepEqual(f.log, [complete, 'save', close, 'close', ...staged]);
  assert.equal(f.index, f.text);

  // Pinned upstream risk: cancelling the *second* prompt vetoes Group.closeEditor.
  // EditorService.closeEditor drops that boolean, so AcceptMerge still reports
  // successful:true and git.acceptMerge stages while the editor remains open.
  f = fixture({ answers: [true, false] });
  await f.git();
  assert.deepEqual(f.log, [complete, 'save', close, ...staged]);
  assert.equal(f.closed, false);
  assert.equal(f.index, f.text);

  f = fixture({ choice: 0 });
  assert.equal(await f.close(), true);
  assert.deepEqual(f.log, ['&&Save with Conflicts', 'save', 'close']);
  assert.equal(f.index, undefined);
  f = fixture({ choice: 1 });
  assert.equal(await f.close(), true);
  assert.deepEqual(f.log, ['&&Save with Conflicts', 'revert', 'close']);
  assert.equal(f.text, 'old');

  f = fixture({ fail: 'write', answers: [true] });
  await assert.rejects(f.git(), /write failed/);
  assert.deepEqual(f.log, [complete, 'save']);
  assert.equal(f.disk, 'old');
  // save() returning false (readonly) differs from a rejected save. The same
  // ignored close veto can even lead to staging old disk contents.
  f = fixture({ fail: 'readonly', answers: [true] });
  await f.git();
  assert.deepEqual(f.log, [complete, '&&Save with Conflicts', ...staged]);
  assert.equal(f.closed, false);
  assert.equal(f.index, 'old');

  f = fixture({ locks: Infinity });
  f.accept(0);
  f.accept(1);
  await assert.rejects(f.git(), { gitErrorCode: 'RepositoryIsLocked' });
  assert.deepEqual(f.log, ['save', 'close', ...Array(11).fill('add'), 'refresh']);
  assert.deepEqual(f.waits, Array.from({ length: 10 }, (_, i) => (i + 1) ** 2 * 50));
  assert.equal(f.disk, f.text);
  assert.equal(f.index, undefined);
  assert.deepEqual(f.conflicts, [result, other]);

  // An external resolution during confirmation is not rechecked upstream.
  f = fixture({ answers: [true, true], external: true });
  await f.git();
  assert.equal(f.index, f.text);
  assert.deepEqual(f.conflicts, [other]);
  console.log('PASS git-15 complete: editor vs Git, manual edits, close/veto, save throw/false, lock retries, SCM and external resolution');
})().catch(error => { console.error(error); process.exitCode = 1; });
