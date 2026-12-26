// Exercise the pinned accept commands and editor undo boundaries. The model,
// undo history, workspace and BOM on disk are simulated, with no Git index.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { api, ts, load, host, service, settings, commands, menus, registered, warnings,
  document, editor } = require('./markers.cjs');

// Reuse the host's edit collector, default undo options and version check.
// Keep ranges in extension coordinates at both ends of the in-memory proxy.
function source(file) {
  return ts.createSourceFile(file, fs.readFileSync(path.join(api, file), 'utf8'), ts.ScriptTarget.Latest, true);
}
function method(node, name) {
  if (ts.isMethodDeclaration(node) && node.name.text === name) return node.getText();
  return ts.forEachChild(node, child => method(child, name));
}
const ext = source('extHostTextEditor.ts');
const main = source('../browser/mainThreadEditor.ts');
const { bind } = load(api, 'fixtureEdit', [
  "import { Position } from './position.js'; import { Range } from './range.js';",
  ext.statements.find(node => node.name?.text === 'TextEditorEdit').getText(),
  'const TypeConverters = { Range: { from: value => value } };',
  'export function bind(value, codeEditor) {',
  '  const Range = { lift: value => value }, document = { value };',
  '  const receiver = new class { _model = { getVersionId: () => value.version }; _codeEditor = codeEditor;',
  method(main, 'applyEdits'), '  }();',
  '  const that = new class { _proxy = { $tryApplyEdits: (_, version, edits, opts) =>',
  '    Promise.resolve(receiver.applyEdits(version, edits, opts)) };',
  method(ext, '_applyEdit'), '  }();',
  '  return ({', method(ext, 'edit'), '  }).edit;',
  '}',
].join('\n'));

const auto = 'merge-conflict.autoNavigateNextConflict.enabled';
const id = action => 'merge-conflict.accept.' + action;
const run = (action, ...args) => registered.get(id(action))(...args);
const standard = ['<<<<<<< ours', '本地 😀', '=======', '传入 🧪', '>>>>>>> theirs'];
const diff3 = ['<<<<<<< HEAD', '甲', '||||||| base', '共同祖先', '=======', '乙', '>>>>>>> topic'];
const original = ['前 😀', ...standard, '中间', ...diff3]; // footer at EOF
const outside = 'Editor cursor is not within a merge conflict';
const missing = 'No merge conflicts found in this file';
const crlf = '\r\n';
const bom = '\uFEFF';
let number = 0;
function setup(lines = original, line = 1, column = 0, eol = crlf) {
  const doc = document('file:///fixture-' + number++, lines.slice());
  doc.version = 1;
  doc.validateRange = range => range;
  const offset = position => doc.content.slice(0, position.line)
    .reduce((n, text) => n + text.length + eol.length, position.character);
  doc.getText = range => {
    const value = doc.content.join(eol);
    return range ? value.slice(offset(range.start), offset(range.end)) : value;
  };
  const active = editor(doc), mirror = editor(doc);
  host.window.activeTextEditor = active;
  active.selection = new host.Selection(0, 0, line, column);
  const history = [], redo = [], events = [];
  function write(text) {
    doc.content = text.split(eol);
    doc.version++;
  }
  active.edit = bind(doc, {
    pushUndoStop() { events.push('stop'); },
    executeEdits(source, edits) {
      assert.equal(source, 'MainThreadTextEditor');
      events.push(edits.length);
      let text = doc.getText();
      history.push(text);
      redo.length = 0;
      for (const { range, text: replacement } of edits.slice().reverse()) {
        text = text.slice(0, offset(range.start)) + replacement + text.slice(offset(range.end));
      }
      write(text);
    },
  });
  function restore(from, to) {
    assert(from.length);
    to.push(doc.getText());
    write(from.pop());
  }
  return {
    doc, active, events, undo: () => restore(history, redo), redo: () => restore(redo, history),
    check(expected) {
      for (const view of [active, mirror]) {
        assert.deepEqual(Buffer.from(bom + view.document.getText()), Buffer.from(bom + expected.join(eol)));
      }
    },
  };
}

(async () => {
  service.begin();
  const [tracker, , lenses] = service.services;
  const conflicts = doc => tracker.getConflicts(doc, 'fixture');
  for (const action of ['current', 'incoming', 'both', 'selection', 'all-current', 'all-incoming', 'all-both']) {
    assert(registered.has(id(action)));
    assert.equal(commands.find(c => c.command === id(action)).enablement, '!isMergeEditor');
  }
  assert.deepEqual(menus['scm/resourceState/context'].map(c => [c.command, c.when]),
    ['all-current', 'all-incoming'].map(action => [id(action), 'scmProvider == git && scmResourceGroup == merge']));
  assert.equal(settings[auto], false);

  for (const [side, a, b] of [
    ['current', ['本地 😀'], ['甲']],
    ['incoming', ['传入 🧪'], ['乙']],
    ['both', ['本地 😀', '传入 🧪'], ['甲', '乙']],
  ]) {
    const single = setup();
    await run(side);
    single.check(['前 😀', ...a, '中间', ...diff3]);
    assert.deepEqual(single.events, ['stop', 1, 'stop']);
    assert.deepEqual(single.active.reveals, []);
    assert.equal((await conflicts(single.doc)).length, 1);

    const all = setup();
    await run('all-' + side);
    const accepted = ['前 😀', ...a, '中间', ...b, ''];
    all.check(accepted);
    assert.deepEqual(all.events, ['stop', 2, 'stop']);
    assert.equal((await conflicts(all.doc)).length, 0);
    all.undo();
    all.check(original);
    assert.equal((await conflicts(all.doc)).length, 2);
    all.redo();
    all.check(accepted);
  }

  // Only the single-side path collapses exactly one newline to empty.
  for (const eol of ['\n', crlf]) {
    for (const [a, b, side, expected] of [
      [[], ['in'], 'current', []], [['out'], [], 'incoming', []],
      [[''], ['in'], 'current', []], [['out'], [''], 'incoming', []],
      [['', ''], ['in'], 'current', ['', '']], [[' '], ['in'], 'current', [' ']],
      [[''], ['in'], 'both', ['', 'in']], [['out'], [''], 'both', ['out', '']],
      [[], [], 'both', []],
    ]) {
      const item = setup(['前', '<<<<<<<', ...a, '=======', ...b, '>>>>>>>', '后'], 1, 0, eol);
      await run(side);
      item.check(['前', ...expected, '后']);
    }
  }

  for (const [line, col, accepted] of [[1, 0, '本地 😀'], [2, 5, '本地 😀'], [4, 0, '传入 🧪'], [5, 3, '传入 🧪']]) {
    const item = setup(original, line, col);
    // Reverse the anchor into the other side. Only selection.active decides.
    item.active.selection = new host.Selection(line < 3 ? 4 : 2, 0, line, col);
    await run('selection');
    item.check(['前 😀', accepted, '中间', ...diff3]);
  }
  const warning = block => 'Editor cursor is within the ' + block +
    ', please move it to either the "current" or "incoming" block';
  for (const [line, col, message] of [
    [0, 1, outside], [3, 0, warning('merge conflict splitter')], [3, 7, warning('merge conflict splitter')],
    [9, 0, warning('common ancestors block')], [10, 1, warning('common ancestors block')],
    [11, 3, warning('merge conflict splitter')],
  ]) {
    const item = setup(original, line, col);
    await run('selection');
    assert.deepEqual(warnings.splice(0), [message]);
    item.check(original);
    assert.deepEqual(item.events, []);
  }
  const none = setup(['plain'], 0);
  await run('current');
  await run('all-current');
  assert.deepEqual(warnings.splice(0), [outside, missing]);
  assert.deepEqual(none.events, []);

  // A known CodeLens supplies its own range and is single-use. Its object
  // does not carry the version at which the lens was first displayed.
  const known = setup(original, 0);
  const lens = (await lenses.provideCodeLenses(known.doc))[0].command;
  known.doc.content[2] = '新内容';
  known.doc.version++;
  await run('current', ...lens.arguments);
  await run('current', ...lens.arguments);
  known.check(['前 😀', '新内容', '中间', ...diff3]);
  assert.deepEqual(known.events, ['stop', 1, 'stop']);
  const racing = setup();
  assert.equal(await racing.active.edit(edit => {
    edit.replace(new host.Range(0, 0, 0, 1), 'replacement');
    racing.doc.version++; // changed between edit creation and host application
  }), false);
  racing.check(original);
  assert.deepEqual(racing.events, []);

  settings[auto] = true;
  for (const side of ['current', 'incoming', 'both', 'selection', 'all-both']) {
    const item = setup();
    await run(side);
    await conflicts(item.doc); // flush the unawaited navigation scan
    await new Promise(resolve => setImmediate(resolve));
    assert.deepEqual(item.active.reveals.map(range => range[0]),
      side === 'selection' || side === 'all-both' ? [] : [side === 'both' ? 4 : 3]);
  }
  const sequence = setup();
  await run('current');
  await conflicts(sequence.doc);
  await new Promise(resolve => setImmediate(resolve));
  assert.equal(sequence.active.selection.active.line, 3);
  await run('incoming');
  await conflicts(sequence.doc);
  await new Promise(resolve => setImmediate(resolve));
  sequence.check(['前 😀', '本地 😀', '中间', '乙', '']);
  assert.deepEqual(sequence.events, ['stop', 1, 'stop', 'stop', 1, 'stop']);
  for (const [move, count] of [[sequence.undo, 1], [sequence.undo, 2], [sequence.redo, 1], [sequence.redo, 0]]) {
    move();
    assert.equal((await conflicts(sequence.doc)).length, count);
  }
  sequence.check(['前 😀', '本地 😀', '中间', '乙', '']);
  assert.deepEqual(warnings, []);

  const resources = [setup(standard, 0).doc, setup(['plain'], 0).doc, setup(diff3, 0).doc];
  host.window.activeTextEditor = undefined;
  const applied = [];
  host.WorkspaceEdit = class {
    edits = [];
    replace(uri, range, text) { this.edits.push([uri, range.start.line, range.end.line, text]); }
  };
  host.workspace.openTextDocument = uri => resources.find(doc => doc.uri === uri);
  host.workspace.applyEdit = batch => applied.push(batch.edits);
  for (const [side, first, second] of [['current', '本地 😀', '甲'], ['incoming', '传入 🧪', '乙']]) {
    await run('all-' + side, ...resources.map(doc => ({ resourceUri: doc.uri })));
    assert.deepEqual(applied.splice(0), [[
      [resources[0].uri, 0, 4, first + crlf],
      [resources[2].uri, 0, 6, second + crlf],
    ]]);
  }
  service.dispose();
  console.log('PASS pinned merge-conflict accept: current, incoming, both, selection, all, SCM resources, newline rules, navigation and undo stops');
})().catch(error => { console.error(error); process.exitCode = 1; });
