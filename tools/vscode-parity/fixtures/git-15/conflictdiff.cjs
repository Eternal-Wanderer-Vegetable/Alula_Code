// Run the pinned compare command, virtual content provider and workbench
// selection/close behavior against in-memory documents and editor groups.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { api, ts, load, host, service, settings, commands, registered, warnings,
  document, editor } = require('./markers.cjs');

function source(file) {
  return ts.createSourceFile(file, fs.readFileSync(path.join(api, file), 'utf8'), ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isInterfaceDeclaration(n) && n.name?.text === name);
}
function methods(unit, cls, names) {
  const members = declaration(unit, cls).members;
  return names.map(name => members.find(m => m.body && m.name?.text === name).getText()).join('\n');
}
const docData = source('extHostDocumentData.ts');
const { Reader } = load(api, 'fixtureReader', [
  "import { Position } from './position.js'; import { Range } from './range.js';",
  'export class Reader {',
  methods(docData, 'ExtHostDocumentData', ['_getTextInRange', '_validateRange', '_validatePosition']), '}',
].join('\n'));

const parts = '../../browser/parts/editor/';
const platform = source('../../../platform/editor/common/editor.ts');
const options = source('../../common/editor/editorOptions.ts');
const converters = source('extHostTypeConverters.ts');
const diff = '../../../editor/browser/widget/diffEditor/';
const actions = source(parts + 'editorActions.ts');
const workbench = load(api, 'fixtureWorkbench', [
  ...['ViewColumn', 'TextEditorSelectionSource', 'TextEditorSelectionRevealType']
    .map(name => declaration(platform, name).getText()),
  ...['Range', 'TextEditorOpenOptions'].map(name => declaration(converters, name).getText()),
  'const isTextEditorViewState = Boolean;',
  declaration(options, 'massageEditorViewState').getText(),
  declaration(options, 'applyTextEditorOptions').getText(),
  'export class Diff {',
  methods(source(diff + 'diffEditorWidget.ts'), 'DiffEditorWidget', ['_targetEditor']),
  methods(source(diff + 'delegatingEditorImpl.ts'), 'DelegatingEditor', ['setSelection', 'revealRangeInCenter']), '}',
  'const GroupsOrder = { MOST_RECENTLY_ACTIVE: 1 };',
  'export class Group {',
  methods(source(parts + 'editorGroupView.ts'), 'EditorGroupView', ['doCloseActiveEditor']), '}',
  'class Action2 {} const GroupDirection = { DOWN: "down" }, Categories = {}, localize2 = () => "";',
  'const IEditorGroupsService = "groups", IWorkbenchLayoutService = "layout", Parts = {};',
  'const getActiveDocument = () => ({});',
  declaration(actions, 'AbstractCreateEditorGroupAction').getText(),
  declaration(actions, 'NewEditorGroupBelowAction').getText(),
].join('\n'));

const compare = 'merge-conflict.compare', setting = 'merge-conflict.diffViewPosition';
const scheme = 'merge-conflict.conflict-diff';
const groupBelow = 'workbench.action.newGroupBelow';
class Uri {
  constructor(path, scheme = 'file', query = '') { Object.assign(this, { path, scheme, query }); }
  with(fields) { return Object.assign(new Uri(this.path), this, fields); }
  toString() { return this.scheme + ':' + this.path + '?' + this.query; }
}
const documents = new Map();
function open(file, lines, scheme = 'file', eol = '\r\n') {
  const doc = document(new Uri(file, scheme), lines.slice());
  const reader = new Reader();
  reader._eol = eol;
  doc.getText = range => {
    reader._lines = doc.content;
    return range ? reader._getTextInRange(range) : doc.content.join(eol);
  };
  documents.set(doc.uri.toString(), doc);
  return editor(doc);
}
const input = ['开始 😀', '<<<<<<< HEAD', '本地甲', '=======', '传入甲', '传入乙', '>>>>>>> topic', '中间',
  '<<<<<<< ours', '本地乙 🧪', '||||||| base', '共同祖先', '=======', '传入丙', '>>>>>>> theirs', '结尾'];
const active = open('/folder/中文 😀.txt', input);
const outside = open('/folder/plain.txt', ['plain']);
const original = active.document.getText();
let provider;
const calls = [], errors = [], opened = [];
host.ViewColumn = workbench.ViewColumn;
host.l10n.t = (s, ...values) => s.replace(/\{(\d+)\}/g, (_, index) => values[index]);
host.workspace.registerTextDocumentContentProvider = (id, value) => {
  assert.equal(id, scheme);
  provider = value;
};
host.workspace.openTextDocument = uri => {
  const doc = documents.get(uri.toString());
  if (!doc) throw new Error('closed source');
  return doc;
};
host.window.showErrorMessage = text => errors.push(text);
const originalCommand = host.commands.executeCommand;
const focus = [];
const sourceGroup = { focus() { focus.push('source'); } };
const groups = {
  activeGroup: sourceGroup, partOptions: { closeEmptyGroups: true },
  addGroup(group, direction) {
    assert.equal(group, sourceGroup);
    assert.equal(direction, 'down');
    return { focus() { focus.push('below'); } };
  },
  activateGroup(group) { this.activeGroup = group; },
};
host.commands.executeCommand = async (id, ...args) => {
  if (id === 'setContext') return originalCommand(id, ...args);
  calls.push(id);
  if (id === groupBelow) {
    await new workbench.NewEditorGroupBelowAction().run({
      get: key => key === 'groups' ? groups : { hasFocus: () => true },
    });
    return;
  }
  assert.equal(id, 'vscode.diff');
  const [left, right, title, opts] = args;
  assert.equal(left.scheme, scheme);
  assert.equal(right.scheme, scheme);
  assert.equal(left.path, right.path);
  assert.equal(opts.preserveFocus, undefined);
  const effects = [];
  const widget = new workbench.Diff();
  widget._editors = { modified: {
    setSelection(range, source) { effects.push(['selection', range, source]); },
    revealRangeInCenter(range) { effects.push(['center', range]); },
  } };
  assert(workbench.applyTextEditorOptions(workbench.TextEditorOpenOptions.from(opts), widget, 0));
  const texts = await Promise.all([left, right].map(uri => provider.provideTextDocumentContent(uri)));
  opened.push({ left, right, title, texts, effects, column: opts.viewColumn });
};
function close(split) {
  const group = Object.assign(new workbench.Group(), {
    active: true, count: split ? 1 : 2, activeEditor: 'diff', groupsView: groups,
    shouldRestoreFocus: () => true,
    model: {
      closeEditor(input) { assert.equal(input, 'diff'); this.activeEditor = split ? undefined : active; },
    },
    doOpenEditor(item, opts) {
      assert.equal(item, active);
      assert.equal(opts.preserveFocus, false);
      sourceGroup.focus();
    },
    editorPane: { closeEditor() {} }, _onDidActiveEditorChange: { fire() {} },
  });
  groups.activeGroup = group;
  groups.getGroups = () => [group, sourceGroup];
  groups.removeGroup = item => { assert.equal(item, group); };
  group.doCloseActiveEditor();
  assert.deepEqual(focus.splice(0), ['source']);
  groups.activeGroup = sourceGroup;
}
const compareNow = (...args) => registered.get(compare)(...args);

(async () => {
  service.begin();
  const entry = commands.find(c => c.command === compare);
  assert.equal(entry.enablement, '!isMergeEditor');
  assert.equal(entry.original, 'Compare Current Conflict');
  const manifest = JSON.parse(fs.readFileSync(path.join(process.argv[2], 'extensions/merge-conflict/package.json'), 'utf8'));
  assert.deepEqual(manifest.contributes.configuration.properties[setting].enum, ['Current', 'Beside', 'Below']);
  assert.equal(settings[setting], 'Current');
  assert.equal(provider.onDidChange, undefined);
  const lenses = await service.services[2].provideCodeLenses(active.document);
  const lens = lenses[7].command;
  assert.equal(lens.command, compare);
  host.window.activeTextEditor = active;
  await compareNow();
  assert.deepEqual(warnings.splice(0), ['Editor cursor is not within a merge conflict']);
  assert.equal(opened.length, 0);

  let snapshot;
  for (const position of ['Current', 'Beside', 'Below']) {
    settings[setting] = position;
    // The palette uses the active caret, a CodeLens works from outside the block.
    active.selection = position === 'Current'
      ? new host.Selection(0, 0, 9, 6) : new host.Selection(0, 0, 0, 0);
    const selection = active.selection;
    await compareNow(...(position === 'Current' ? [] : lens.arguments));
    const below = position === 'Below';
    assert.deepEqual(calls.splice(0), below ? [groupBelow, 'vscode.diff'] : ['vscode.diff']);
    assert.deepEqual(focus.splice(0), below ? ['below'] : []);
    snapshot = opened.pop();
    assert.equal(snapshot.column, position === 'Beside' ? host.ViewColumn.Beside : host.ViewColumn.Active);
    assert.equal(snapshot.title, '中文 😀.txt: Current Changes ↔ Incoming Changes');
    assert.deepEqual(snapshot.texts, [
      '开始 😀\r\n本地甲\r\n中间\r\n本地乙 🧪\r\n结尾',
      '开始 😀\r\n传入甲\r\n传入乙\r\n中间\r\n传入丙\r\n结尾',
    ]);
    // The second block starts on line 4 on the left but line 5 on the right.
    const target = { startLineNumber: 5, startColumn: 1, endLineNumber: 5, endColumn: 1 };
    assert.deepEqual(snapshot.effects, [['selection', target, 'code.navigation'], ['center', target]]);
    const left = JSON.parse(snapshot.left.query), right = JSON.parse(snapshot.right.query);
    assert.deepEqual(Object.keys(left), ['scheme', 'range', 'ranges']);
    assert.deepEqual(Object.keys(right), ['scheme', 'ranges']);
    assert.equal(left.scheme, 'file');
    assert.equal(left.ranges.length, 2);
    assert.deepEqual(left.range, left.ranges[1][0]);
    assert.notDeepEqual(left.range, right.ranges[1][0]);
    close(position !== 'Current');
    assert.equal(active.selection, selection);
    assert.equal(active.document.getText(), original);
  }

  // The virtual URI serializes ranges, not text or a source version. A cached
  // pair does not follow edits; a fresh provider call reads the latest source.
  active.document.content[9] = 'edited';
  assert(snapshot.texts[0].includes('本地乙 🧪'));
  assert.equal(await provider.provideTextDocumentContent(snapshot.left),
    '开始 😀\r\n本地甲\r\n中间\r\nedited\r\n结尾');
  settings[setting] = 'Current';
  await compareNow(...lens.arguments);
  const refreshed = opened.pop();
  assert.equal(refreshed.left.toString(), snapshot.left.toString());
  assert.notEqual(refreshed.texts[0], snapshot.texts[0]);
  active.document.content = ['resolved'];
  assert.equal(await provider.provideTextDocumentContent(snapshot.right), 'resolved');
  await compareNow();
  assert.equal(opened.length, 0);
  assert.deepEqual(warnings.splice(0), ['Editor cursor is not within a merge conflict']);
  host.window.activeTextEditor = outside;
  await compareNow(...lens.arguments); // no identity guard on a supplied conflict
  const stale = opened.pop();
  assert.equal(stale.left.path, outside.document.uri.path);
  assert.deepEqual(stale.texts, ['plain', 'plain']);
  assert.equal(outside.document.getText(), 'plain');
  documents.delete(active.document.uri.toString());
  assert.equal(await provider.provideTextDocumentContent(snapshot.left), null);
  assert.deepEqual(errors, ['Unable to show comparison']);

  const empty = open('/draft', ['<<<<<<<', '', '=======', '>>>>>>>'], 'untitled', '\n');
  host.window.activeTextEditor = empty;
  await compareNow();
  const pair = opened.pop();
  assert.equal(JSON.parse(pair.right.query).scheme, 'untitled');
  assert.deepEqual(pair.texts, ['\n', '']);
  assert.equal(empty.document.getText(), '<<<<<<<\n\n=======\n>>>>>>>');
  service.dispose();
  console.log('PASS pinned conflict comparison: complete sides, second-block reveal, three group positions, close focus, stale ranges and missing source');
})().catch(error => { console.error(error); process.exitCode = 1; });
