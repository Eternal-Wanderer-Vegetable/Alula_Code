// Run the pinned extension in memory, including the host's UTF-16 line,
// position, range and selection implementations. No Git state is supplied.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

const root = path.join(checkout, 'extensions/merge-conflict');
const api = path.join(checkout, 'src/vs/workbench/api/common');
const manifest = JSON.parse(fs.readFileSync(path.join(root, 'package.json'), 'utf8'));
const { commands, menus, configuration, keybindings } = manifest.contributes;
const next = 'merge-conflict.next', previous = 'merge-conflict.previous';
const settings = Object.fromEntries(Object.entries(configuration.properties).map(([id, value]) => [id, value.default]));
const registered = new Map(), warnings = [], counts = [];
let configurationChanged, textChanged, visibleChanged, lensProvider;
const host = {
  l10n: { t: s => s },
  ThemeColor: class { constructor(id) { this.id = id; } },
  OverviewRulerLane: { Full: 7 }, TextEditorRevealType: { Default: 0 },
  CodeLens: class { constructor(range, command) { Object.assign(this, { range, command }); } },
  commands: {
    registerCommand(id, fn) { registered.set(id, fn); return { dispose: () => registered.delete(id) }; },
    executeCommand(id, key, value) {
      assert.deepEqual([id, key], ['setContext', 'mergeConflictsCount']);
      counts.push(value);
    },
  },
  window: {
    visibleTextEditors: [],
    onDidChangeVisibleTextEditors(fn) { visibleChanged = fn; },
    showWarningMessage(message) { warnings.push(message); },
    createTextEditorDecorationType(options) {
      return { options, dispose() { this.disposed = true; } };
    },
  },
  workspace: {
    getConfiguration: section => ({ get: (key, fallback) => settings[section + '.' + key] ?? fallback }),
    onDidOpenTextDocument() {}, registerTextDocumentContentProvider() {},
    onDidChangeTextDocument(fn) { textChanged = fn; },
    onDidChangeConfiguration(fn) { configurationChanged = fn; },
  },
  languages: {
    registerCodeLensProvider(selector, provider) {
      assert.deepEqual(selector.map(s => s.scheme), ['file', 'vscode-vfs', 'untitled', 'vscode-userdata']);
      lensProvider = provider;
      return { dispose() { lensProvider = undefined; } };
    },
  },
};

// Transpile the bundled modules, allowing only their local dependencies and
// the explicitly modeled host/telemetry services.
const modules = new Map([
  ['vscode', host],
  ['@vscode/extension-telemetry', { default: class { sendTelemetryEvent() {} } }],
  ['../../../../base/common/errors.js', { illegalArgument: reason => new Error(reason) }],
]);
function load(folder, name, text = fs.readFileSync(path.join(folder, name + '.ts'), 'utf8')) {
  const { outputText } = ts.transpileModule(text, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS, esModuleInterop: false, experimentalDecorators: true,
  } });
  const exports = {};
  new Function('exports', 'require', outputText)(exports, id => {
    assert(modules.has(id), 'unexpected import ' + id);
    return modules.get(id);
  });
  modules.set('./' + name + '.js', exports);
  modules.set('./' + name, exports);
  return exports;
}
for (const name of ['es5ClassCompat', 'position', 'range', 'selection']) {
  Object.assign(host, load(path.join(api, 'extHostTypes'), name));
}
const lines = ts.createSourceFile('document.ts', fs.readFileSync(path.join(api, 'extHostDocumentData.ts'), 'utf8'),
  ts.ScriptTarget.Latest, true);
const lineClass = lines.statements.find(n => n.name?.text === 'ExtHostDocumentLine');
const { ExtHostDocumentLine } = load(api, 'line', "import { Range } from './range.js';\n" + lineClass.getText());
for (const name of ['interfaces', 'delayer', 'documentMergeConflict', 'mergeConflictParser',
  'documentTracker', 'contentProvider', 'commandHandler', 'codelensProvider', 'mergeDecorator', 'services']) {
  load(path.join(root, 'src'), name);
}
const { MergeConflictParser } = modules.get('./mergeConflictParser');
const { default: Services } = modules.get('./services');
const service = new Services({ subscriptions: [], extension: { packageJSON: manifest } });
function document(uri, content) {
  return {
    uri, content,
    get lineCount() { return this.content.length; },
    getText() { return this.content.join('\r\n'); },
    lineAt(i) { return new ExtHostDocumentLine(i, this.content[i], i === this.lineCount - 1); },
  };
}
function editor(document) {
  return {
    document, selection: new host.Selection(0, 0, 0, 0), decorations: new Map(), reveals: [],
    revealRange(range, type) { assert.equal(type, host.TextEditorRevealType.Default); this.reveals.push(span(range)); },
    setDecorations(type, ranges) {
      assert(!type.disposed);
      this.decorations.set(type.options.backgroundColor?.id ?? 'splitter', { type, ranges: ranges.map(span) });
    },
    edit() { assert.fail('navigation must be read-only'); },
  };
}
const span = range => [range.start.line, range.start.character, range.end.line, range.end.character];
const parse = text => MergeConflictParser.scanDocument(document('untitled:parse', text));
const simple = ['<<<<<<< HEAD', '本地 😀', '=======', '远端', '>>>>>>> topic'];
const diff3 = ['<<<<<<< ours', '||||||| base', '共同 😀', '=======', '>>>>>>> theirs'];
const doc = document('untitled:中文 😀', ['引言', ...simple, '间隔', ...diff3, '尾行']);
const active = editor(doc);
const run = id => registered.get(id)();

// A separate acceptance fixture uses this same pinned extension and host.
module.exports = { api, ts, load, host, service, settings, commands, menus, registered, warnings, document, editor };

if (require.main === module) (async () => {
  assert.equal(manifest.version, '10.0.0');
  assert.equal(settings['merge-conflict.codeLens.enabled'], true);
  assert.equal(settings['merge-conflict.decorators.enabled'], true);
  assert.equal(settings['merge-conflict.autoNavigateNextConflict.enabled'], false);
  assert.deepEqual(menus['editor/title'].map(item => [item.command, item.group]), [
    [previous, 'navigation@1'], [next, 'navigation@2'],
  ]);
  for (const [id, icon] of [[previous, '$(arrow-up)'], [next, '$(arrow-down)']]) {
    const item = commands.find(c => c.command === id);
    assert.equal(item.enablement, '!isMergeEditor');
    assert.equal(item.icon, icon);
    assert.equal(menus['editor/title'].find(c => c.command === id).when,
      '!isMergeEditor && mergeConflictsCount && mergeConflictsCount != 0');
    assert(!(keybindings ?? []).some(k => k.command === id));
  }

  const [first, second] = parse(doc.content);
  assert.deepEqual(span(first.range), [1, 0, 6, 0]);
  assert.deepEqual(span(first.current.content), [2, 0, 3, 0]);
  assert.deepEqual(span(first.current.decoratorContent), [2, 0, 2, 5]);
  assert.deepEqual(span(first.incoming.content), [4, 0, 5, 0]);
  assert.deepEqual(span(first.splitter), [3, 0, 3, 7]);
  assert.deepEqual([first.current.name, first.incoming.name], ['HEAD', 'topic']);
  assert.deepEqual(span(second.range), [7, 0, 12, 0]);
  assert.deepEqual(span(second.current.content), [8, 0, 8, 0]);
  assert.deepEqual(span(second.incoming.content), [11, 0, 11, 0]);
  assert.deepEqual(span(second.commonAncestors[0].content), [9, 0, 10, 0]);
  assert.deepEqual(span(second.commonAncestors[0].decoratorContent), [9, 0, 9, 5]);
  assert.equal(second.commonAncestors[0].name, 'base');
  assert.deepEqual(span(parse(simple)[0].range), [0, 0, 4, simple[4].length]);
  const special = parse(['<<<<<<<xname', '||||||| a', '||||||| b', '=======', '=======', '>>>>>>>'])[0];
  assert.equal(special.current.name, 'name');
  assert.deepEqual(special.commonAncestors.map(r => r.name), ['a', 'b']);
  assert.deepEqual(span(special.incoming.content), [4, 0, 5, 0]);
  assert.equal(parse([' <<<<<<< A', '=======', '>>>>>>> B']).length, 0);
  assert.equal(parse(['<<<<<<< A', '======= ', '>>>>>>> B', ...simple]).length, 1);
  assert.equal(parse([...simple, '<<<<<<< broken', ...diff3, ...simple]).length, 1);
  assert.equal(parse(['<<<<<<< A', '=======']).length, 0);

  host.window.activeTextEditor = active;
  host.window.visibleTextEditors = [active];
  service.begin();
  const [tracker, handler, provider] = service.services;
  const initial = doc.getText();
  const lenses = await lensProvider.provideCodeLenses(doc);
  assert.deepEqual(counts, [2]);
  assert.equal(lenses.length, 8);
  for (const offset of [0, 4]) {
    const group = lenses.slice(offset, offset + 4);
    assert.deepEqual(group.map(l => l.command.title), [
      'Accept Current Change', 'Accept Incoming Change', 'Accept Both Changes', 'Compare Changes',
    ]);
    assert.deepEqual(group.map(l => l.command.command), [
      'merge-conflict.accept.current', 'merge-conflict.accept.incoming', 'merge-conflict.accept.both', 'merge-conflict.compare',
    ]);
    const conflict = group[3].command.arguments[0];
    for (const item of group.slice(0, 3)) assert.deepEqual(item.command.arguments, ['known-conflict', conflict]);
    assert(group.every(item => item.range.isEqual(doc.lineAt(offset ? 7 : 1).range)));
  }
  const paint = key => active.decorations.get('merge.' + key);
  assert.equal(active.decorations.size, 7);
  for (const [region, expected] of [
    ['current', [2, 0, 2, 5]], ['incoming', [4, 0, 4, 2]], ['common', [9, 0, 9, 5]],
  ]) {
    const layer = paint(region + 'ContentBackground');
    assert.deepEqual(layer.ranges, [expected]);
    assert.equal(layer.type.options.overviewRulerColor.id, 'editorOverviewRuler.' + region + 'ContentForeground');
    assert.equal(layer.type.options.overviewRulerLane, 7);
    assert.equal(layer.type.options.isWholeLine, true);
    assert.equal(paint(region + 'HeaderBackground').type.options.outlineColor.id, 'merge.border');
  }
  assert.equal(paint('currentHeaderBackground').type.options.after.contentText, ' (Current Change)');
  assert.equal(paint('incomingHeaderBackground').type.options.after.contentText, ' (Incoming Change)');
  assert.deepEqual(active.decorations.get('splitter').ranges, [[3, 0, 3, 7], [10, 0, 10, 7]]);

  await run(next);
  assert.deepEqual(span(active.selection), [1, 0, 1, 0]);
  active.selection = new host.Selection(9, 0, 2, 3); // active end, not anchor
  await run(next);
  assert.deepEqual(span(active.selection), [7, 0, 7, 0]);
  await run(next);
  await run(previous);
  await run(previous);
  assert.deepEqual(active.reveals, [first, second, first, second, first].map(c => span(c.range)));
  active.selection = new host.Selection(6, 0, 6, 0);
  assert.deepEqual(span((await handler.findConflictContainingSelection(active)).range), span(first.range));
  active.selection = new host.Selection(6, 1, 6, 1);
  assert.equal(await handler.findConflictContainingSelection(active), null);
  const adjacent = editor(document('untitled:adjacent', [...simple, ...diff3]));
  adjacent.selection = new host.Selection(5, 0, 5, 0);
  assert.equal((await handler.findConflictContainingSelection(adjacent)).current.name, 'HEAD');
  adjacent.selection = new host.Selection(5, 1, 5, 1);
  assert.equal((await handler.findConflictContainingSelection(adjacent)).current.name, 'ours');
  assert.equal(doc.getText(), initial);

  // A pending decoration request for an editor removed from the visible set
  // must not paint it. Its replacement has a different document identity.
  const pending = editor(document('file:///old.txt', simple));
  const other = editor(document('file:///other.txt', ['prefix', ...simple]));
  host.window.visibleTextEditors = [pending];
  visibleChanged([pending]);
  host.window.visibleTextEditors = [other];
  host.window.activeTextEditor = other;
  visibleChanged([other]);
  const updated = await lensProvider.provideCodeLenses(other.document);
  assert.equal(pending.decorations.size, 0);
  assert.equal(updated.length, 4);
  assert.equal(counts.at(-1), 1);
  await run(previous);
  assert.deepEqual(span(other.selection), [1, 0, 1, 0]);
  await run(next);
  assert.deepEqual(warnings.splice(0), ['No other merge conflicts within this file']);
  assert.deepEqual(span(active.selection), [6, 1, 6, 1]);

  other.document.content = ['<<<<<<< incomplete', '======='];
  textChanged({ document: other.document });
  assert.equal(await provider.provideCodeLenses(other.document), null);
  assert.equal(counts.at(-1), 0);
  assert([...other.decorations.values()].every(layer => layer.ranges.length === 0));
  await run(next);
  assert.deepEqual(warnings.splice(0), ['No merge conflicts found in this file']);
  settings['merge-conflict.autoNavigateNextConflict.enabled'] = true;
  await run(previous);
  assert.deepEqual(warnings, []);
  other.document.content = ['prefix', ...diff3];
  textChanged({ document: other.document });
  const replacement = await provider.provideCodeLenses(other.document);
  assert.notEqual(replacement[0].command.arguments[1], updated[0].command.arguments[1]);
  assert.equal(replacement[0].command.arguments[1].commonAncestors.length, 1);

  const oldType = other.decorations.get('merge.commonHeaderBackground').type;
  settings['merge-conflict.decorators.enabled'] = false;
  configurationChanged();
  assert(oldType.disposed);
  assert.equal((await lensProvider.provideCodeLenses(other.document)).length, 4);
  settings['merge-conflict.codeLens.enabled'] = false;
  settings['merge-conflict.decorators.enabled'] = true;
  configurationChanged();
  assert.equal(lensProvider, undefined);
  assert.equal(await provider.provideCodeLenses(other.document), null);
  await tracker.getConflicts(other.document, 'fixture');
  assert(!other.decorations.get('merge.commonHeaderBackground').type.disposed);
  settings['merge-conflict.codeLens.enabled'] = true;
  configurationChanged();
  assert.equal((await lensProvider.provideCodeLenses(other.document)).length, 4);
  service.dispose();
  console.log('PASS pinned merge-conflict parsing, UTF-16 ranges, diff3, malformed and empty sides, navigation, decoration and CodeLens refresh');
})().catch(error => { console.error(error); process.exitCode = 1; });
