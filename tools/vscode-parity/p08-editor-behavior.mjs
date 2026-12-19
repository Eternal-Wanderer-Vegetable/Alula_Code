// Run in a fresh Node 24 process. The pinned editor modules use a minimal
// vscode API in this process. All HTTP endpoints below are loopback-only.
import { registerHooks, createRequire } from 'node:module';
import { mkdir, writeFile } from 'node:fs/promises';
import { mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve, dirname, basename } from 'node:path';
import { pathToFileURL } from 'node:url';
import { createServer } from 'node:http';
import { once } from 'node:events';
import { execFileSync } from 'node:child_process';
import assert from 'node:assert/strict';
assert.ok(process.argv[2], 'Usage: node p08-editor-behavior.mjs <compiled Code-OSS>');
const ref = resolve(process.argv[2]),
  local = process.cwd();
assert.equal(
  execFileSync('git', ['-C', ref, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(),
  '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e',
);
console.log(
  JSON.stringify({
    node: process.version,
    reference: '4bda7217',
    alula: execFileSync('git', ['-C', local, 'rev-parse', '--short', 'HEAD'], { encoding: 'utf8' }).trim(),
  }),
);
for (const key of Object.keys(process.env))
  if (/^(?:https?|all|no)_proxy$/i.test(key)) delete process.env[key];
const root = join(ref, 'out/vs'),
  em = join(ref, 'extensions/emmet'),
  require = createRequire(join(em, 'out/emmetCommon.js'));
const load = (file) => import(pathToFileURL(join(root, file)).href);
const parent = resolve(tmpdir());
const work = mkdtempSync(join(parent, 'alula-editor-'));
process.once('exit', () => {
  if (dirname(work) === parent && basename(work).startsWith('alula-editor-')) {
    rmSync(work, { recursive: true, force: true, maxRetries: 3 });
  }
});
const localScript = pathToFileURL(join(local, 'scripts/html-language-server/emmet_engine.mjs'));
const { executeEmmet } = await import(localScript.href);
registerHooks({
  resolve(spec, ctx, next) {
    if (spec === 'vscode')
      return { url: new URL('./fake-api.cjs', import.meta.url).href, shortCircuit: true, format: 'commonjs' };
    return next(spec, ctx);
  },
  load(url, ctx, next) {
    if (url === new URL('./fake-api.cjs', import.meta.url).href)
      return { source: 'module.exports=globalThis.vscode', format: 'commonjs', shortCircuit: true };
    if (url.endsWith('.css')) return { format: 'module', source: '', shortCircuit: true };
    return next(url, ctx);
  },
});
globalThis.window = globalThis;
globalThis.location = { href: 'file:///' };
globalThis.HTMLElement = class {};
globalThis.customElements = { get() {}, define() {} };
const { Range } = await load('editor/common/core/range.js');
const { TextReplacement } = await load('editor/common/core/edits/textEdit.js');
const { createTextModel } = await load('editor/test/common/testTextModel.js');
const { computeGhostText } = await load('editor/contrib/inlineCompletions/browser/model/computeGhostText.js');
await load('editor/common/core/text/positionToOffset.js');
for (const [text, start, end, replace, caret] of [
  ['fooBar', 0, 6, 'fooNextBar', 3],
  ['abc', 0, 3, 'a_b_c', 1],
  ['old', 0, 3, 'new', 3],
  ['go()', 2, 2, 'Now', 2],
]) {
  const m = createTextModel(text);
  try {
    const r = Range.fromPositions(m.getPositionAt(start), m.getPositionAt(end));
    const edits = {};
    for (const mode of ['prefix', 'subword', 'subwordSmart']) {
      const g = computeGhostText(new TextReplacement(r, replace), m, mode, m.getPositionAt(caret));
      edits[mode] = g?.render(text, true) ?? null;
    }
    assert.equal(m.getValue(), text);
    console.log(JSON.stringify({ text, start, end, replace, caret, edits }));
  } finally {
    m.dispose();
  }
}

// Compare actual pinned model operations with the local inspection and fold
// windows. Only one pair is registered, independent of tokenization.
const { computeRanges } = await load('editor/contrib/folding/browser/indentRangeProvider.js');
for (const size of [65535, 65536, 65537]) {
  const text = '(\uFEFF😀\r\n' + 'x'.repeat(size - 7) + ')';
  const m = createTextModel(text);
  try {
    const rules = m._languageConfigurationService.register(m.getLanguageId(), { brackets: [['(', ')']] });
    try {
      const pair = m.bracketPairs.matchBracket(m.getPositionAt(0));
      assert.equal(m.getValue(), text);
      const match = pair?.map((r) => m.getOffsetAt(r.getStartPosition()));
      console.log(JSON.stringify({ size, match }));
      assert.deepEqual(match, [0, size - 1]);
    } finally {
      rules.dispose();
    }
  } finally {
    m.dispose();
  }
}
for (const count of [4095, 4096, 4097]) {
  const m = createTextModel('parent' + '\n  child'.repeat(count - 1));
  try {
    const ranges = computeRanges(m, false);
    assert.equal(ranges.length, 1);
    assert.equal(ranges.getStartLineNumber(0), 1);
    assert.equal(ranges.getEndLineNumber(0), count);
    console.log(JSON.stringify({ lines: count, foldEnd: ranges.getEndLineNumber(0) }));
  } finally {
    m.dispose();
  }
}
// The save participant reads token accuracy and type. Supply each case
// explicitly (StandardTokenType.Other=0, String=2); this does not test a grammar.
const { trimTrailingWhitespace } = await load('editor/common/commands/trimTrailingWhitespaceCommand.js');
const mixed = 'const NOTE: &str = "😀  \nend";\nconst COUNT: u8 = 2;  \n'.split('\n');
for (const [accurate, trimInStrings, expected] of [
  [true, false, [3]],
  [false, false, []],
  [false, true, [1, 3]],
]) {
  const model = {
    getLineCount: () => mixed.length,
    getLineContent: (n) => mixed[n - 1],
    tokenization: {
      hasAccurateTokensForLine: () => accurate,
      getLineTokens: (n) => ({
        findTokenIndexAtOffset: () => 0,
        getStandardTokenType: () => (n === 1 ? 2 : 0),
      }),
    },
  };
  const lines = trimTrailingWhitespace(model, [], trimInStrings).map((e) => e.range.startLineNumber);
  console.log(JSON.stringify({ accurate, trimInStrings, lines }));
  assert.deepEqual(lines, expected);
}
// The paired LNG-09 fixture uses the same token gaps and multiple carets.
// These are StandardTokenType values supplied to the actual save command.
{
  const source = ['"😀  ', '/rx  ', 'x  ', '//   ', '  ', 'unknown  ', 'y  '];
  const types = [2, 3, 0, 1, 0, null, 0];
  const model = {
    getLineCount: () => source.length,
    getLineContent: (n) => source[n - 1],
    tokenization: {
      hasAccurateTokensForLine: (n) => types[n - 1] !== null,
      getLineTokens: (n) => ({
        findTokenIndexAtOffset: () => 0,
        getStandardTokenType: () => types[n - 1],
      }),
    },
  };
  const cursors = [[7, 4], [3, 3], [3, 2]].map(([lineNumber, column]) => ({ lineNumber, column }));
  const ranges = trimTrailingWhitespace(model, cursors, false).map(({ range }) =>
    [range.startLineNumber, range.startColumn, range.endColumn]);
  assert.deepEqual(ranges, [[3, 3, 4], [4, 3, 6], [5, 1, 3]]);
  console.log(JSON.stringify({ selectiveWhitespace: ranges }));
}
const ts = require(join(local, 'app/native/tsserver/typescript/lib/typescript.js'));
// Exercise both pinned focus listeners and their actual kind-selection code.
// Record the boundary where the editor would ask registered providers.
{
  const source = readFileSync(
    join(ref, 'src/vs/workbench/contrib/codeEditor/browser/saveParticipants.ts'), 'utf8',
  );
  const start = source.indexOf('class CodeActionOnSaveParticipant');
  const end = source.indexOf('async participate(', start);
  assert.ok(start >= 0 && end > start);
  const compiled = ts.transpileModule(source.slice(start, end) + '}', {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const { Disposable } = await load('base/common/lifecycle.js');
  const { HierarchicalKind } = await load('base/common/hierarchicalKind.js');
  const { CancellationTokenSource } = await load('base/common/cancellation.js');
  const Participant = new Function(
    'Disposable', 'HierarchicalKind', 'CancellationTokenSource', 'CodeActionKind', 'Progress',
    compiled + '\nreturn CodeActionOnSaveParticipant;',
  )(Disposable, HierarchicalKind, CancellationTokenSource,
    { Source: new HierarchicalKind('source') }, { None: {} });
  const settings = {
    'files.autoSave': 'afterDelay',
    'editor.codeActions.triggerOnFocusChange': true,
    'editor.codeActionsOnSave': { 'source.organizeImports': 'always', quickfix: 'always' },
  };
  let focus, activate, uri = 'file:///first.rs';
  const record = [];
  const participant = new Participant(
    { getValue: (key) => settings[key] }, null, null,
    { onDidChangeFocus: (fn) => { focus = fn; return { dispose() {} }; } },
    { onDidActiveEditorChange: (fn) => { activate = fn; return { dispose() {} }; } },
    { getActiveCodeEditor: () => ({ getModel: () => ({ uri, getLanguageId: () => 'rust' }) }) },
  );
  participant.applyOnSaveActions = (model, kinds, excluded) => {
    assert.deepEqual(excluded, []);
    for (const kind of kinds) record.push([model.uri, kind.value]);
  };
  focus(false);
  focus(true);
  uri = 'file:///next.rs';
  activate();
  settings['editor.codeActions.triggerOnFocusChange'] = false;
  focus(false);
  settings['editor.codeActions.triggerOnFocusChange'] = true;
  settings['files.autoSave'] = 'onWindowChange';
  focus(false);
  settings['files.autoSave'] = 'afterDelay';
  settings['editor.codeActionsOnSave'] = { 'source.organizeImports': 'explicit' };
  focus(false);
  settings['editor.codeActionsOnSave'] = ['source.organizeImports'];
  activate();
  participant.dispose();
  assert.deepEqual(record, ['first', 'first', 'next'].map(
    (name) => ['file:///' + name + '.rs', 'source.organizeImports'],
  ));
  console.log(JSON.stringify({ focusSourceActions: record }));
}
// Compare the native panel page boundaries with the complete pinned model.
{
  const markers = 'workbench/contrib/markers/browser/';
  const { MarkersModel, compareMarkersByUri } = await load(markers + 'markersModel.js');
  const { MarkerSeverity } = await load('platform/markers/common/markers.js');
  const { Range } = await load('editor/common/core/range.js');
  const { URI } = await load('base/common/uri.js');
  const { compare } = await load('base/common/strings.js');
  const model = new MarkersModel();
  const resources = ['éast', 'alpha'].map((name) => URI.file('/root/' + name + '/index.ts'));
  model.setResourceMarkers(resources.map((resource) => [resource, Array.from(
    { length: 130 }, (_, index) => {
      const line = 129 - index;
      return {
        resource, owner: 'fixture', message: '😀 row ' + line,
        severity: line % 2 ? MarkerSeverity.Error : MarkerSeverity.Warning,
        startLineNumber: line + 1, endLineNumber: line + 1, startColumn: 4, endColumn: 10,
      };
    },
  )]));
  const tree = model.resourceMarkers.flatMap((file) => file.markers);
  const tableSource = readFileSync(join(root, markers + 'markersTable.js'), 'utf8');
  const sortTable = tableSource.match(/items\.sort\(([\s\S]*?return result;\s*\})\)/)[1];
  const table = tree.slice().sort(new Function('MarkerSeverity', 'Range', 'compareMarkersByUri',
    'return ' + sortTable)(MarkerSeverity, Range, compareMarkersByUri));
  const navigation = readFileSync(
    join(root, 'editor/contrib/gotoError/browser/markerNavigationService.js'), 'utf8',
  ).match(/const compareMarker = ([\s\S]*?return res;\s*\});/)[1];
  const key = (m) => [m.resource.path.split('/')[2], m.startLineNumber - 1];
  const nav = ['severity', 'position'].map((order) => {
    const compareMarker = new Function('MarkerSeverity', 'Range', 'compare', 'compareOrder',
      'return ' + navigation)(MarkerSeverity, Range, compare, order);
    const all = tree.map((entry) => entry.marker).sort(compareMarker);
    return [key(all[0]), key(all.at(-1))];
  });
  const edges = (rows) => [0, 127, 128, 255, 256, 259].map((i) => key(rows[i].marker));
  assert.deepEqual(edges(tree), [['alpha', 1], ['alpha', 124], ['alpha', 126],
    ['éast', 120], ['éast', 122], ['éast', 128]]);
  assert.deepEqual(edges(table), [['éast', 1], ['alpha', 125], ['alpha', 127],
    ['alpha', 120], ['alpha', 122], ['alpha', 128]]);
  assert.deepEqual(nav, [[['éast', 1], ['alpha', 128]], [['éast', 0], ['alpha', 129]]]);
  console.log(JSON.stringify({ problems: { tree: edges(tree), table: edges(table), nav } }));
  model.dispose();
}
// Exercise the pinned navigation controller and MarkerList. Record the calls
// that normally enter the DOM widget; Flutter checks layout and the actual fix.
{
  const folder = 'editor/contrib/gotoError/browser/';
  const { MarkerList } = await load(folder + 'markerNavigationService.js');
  const { Range } = await load('editor/common/core/range.js');
  const { Position } = await load('editor/common/core/position.js');
  const { MarkerSeverity } = await load('platform/markers/common/markers.js');
  const { URI } = await load('base/common/uri.js');
  const { Emitter, Event } = await load('base/common/event.js');
  const { DisposableStore } = await load('base/common/lifecycle.js');
  const source = readFileSync(join(root, folder, 'gotoError.js'), 'utf8');
  const controllerCode = source.match(/let MarkerController = (class \{[\s\S]*?\n\});/)[1];
  const Controller = new Function('DisposableStore', 'Range', 'CONTEXT_MARKERS_NAVIGATION_VISIBLE',
    'MarkerNavigationWidget', 'return ' + controllerCode)(
    DisposableStore, Range, { bindTo: (context) => context }, null);
  for (const order of ['severity', 'position']) {
    const resource = URI.file('/root/sample.css');
    const text = '/* 😀 */ .demo {\n  colr: red;\n  margin: 0px;\n}\n';
    const marker = (token, code, severity) => {
      const prefix = text.slice(0, text.indexOf(token)).split('\n');
      const startColumn = prefix.at(-1).length + 1;
      return { resource, code, severity, source: 'css', message: token,
        startLineNumber: prefix.length, endLineNumber: prefix.length,
        startColumn, endColumn: startColumn + token.length };
    };
    let markers = [marker('colr', 'unknownProperties', MarkerSeverity.Warning),
      marker('0px', 'zeroUnits', MarkerSeverity.Error)];
    const changes = new Emitter();
    const calls = [];
    let visible = false, focused = false;
    const widget = {
      showAtMarker(m, i, n) {
        this.position = Range.lift(m).getStartPosition();
        calls.push([m.message, i, n]);
      },
      updateMarker(m) { calls.push(m.message); },
      showStale() { calls.push('stale'); },
      onDidClose: Event.None, onDidSelectRelatedInformation: Event.None, dispose() {},
    };
    const controller = new Controller({
      hasModel: () => true, getModel: () => ({ uri: resource }), getPosition: () => new Position(1, 1),
      onDidChangeCursorPosition: Event.None, onDidChangeModel: Event.None,
      focus() { focused = true; },
    }, { getMarkerList: (uri) => new MarkerList(uri, {
      read: () => markers.slice(), onMarkerChanged: changes.event,
    }, { getValue: () => order }) }, {
      set(value) { visible = value; }, reset() { visible = false; },
    }, null, { createInstance: () => widget });
    for (const forward of [true, true, true, false, false]) await controller.navigate(forward, true);
    assert.equal(visible, true);
    const a = [order === 'position' ? 'colr' : '0px', 1, 2];
    const b = [order === 'position' ? '0px' : 'colr', 2, 2];
    markers = markers.map((m) => ({ ...m, message: m.message + ' updated' }));
    changes.fire([resource]);
    markers = [];
    changes.fire([resource]);
    assert.deepEqual(calls, [a, b, a, b, a, a[0] + ' updated', 'stale']);
    controller.close();
    assert.equal(visible, false);
    assert.equal(focused, true);
    controller.dispose();
    changes.dispose();
    console.log(JSON.stringify({ problemDetails: { order, calls, visible, focused } }));
  }
}
// Evaluate the toolbar action with a recording configuration service.
const cmdPath = join(ref, 'src/vs/editor/contrib/inlineCompletions/browser/controller/commands.ts');
const commands = readFileSync(cmdPath, 'utf8');
const action = commands.slice(
  commands.indexOf('export class ToggleAlwaysShowInlineSuggestionToolbar'),
  commands.indexOf('export class DevExtractReproSample'),
);
const compiled = ts.transpileModule(action, {
  compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
}).outputText;
const mock = {};
new Function('exports', 'Action2', 'MenuId', 'IConfigurationService', 'nls', 'ContextKeyExpr', compiled)(
  mock,
  class {
    constructor(desc) {
      this.desc = desc;
    }
  },
  { InlineSuggestionToolbar: 'toolbar' },
  'configuration',
  { localize: (k, msg) => msg },
  { equals: (k, v) => [k, v] },
);
const { ToggleAlwaysShowInlineSuggestionToolbar } = mock;
const toggle = new ToggleAlwaysShowInlineSuggestionToolbar();
const changes = [];
let value = 'onHover';
const service = {
  getValue: () => value,
  updateValue: (key, next) => {
    changes.push([key, next]);
    value = next;
  },
};
await toggle.run({ get: () => service });
await toggle.run({ get: () => service });
value = 'never';
await toggle.run({ get: () => service });
assert.equal(toggle.desc.id, 'editor.action.inlineSuggest.toggleAlwaysShowToolbar');
assert.ok(changes.every(([key]) => key === 'editor.inlineSuggest.showToolbar'));
console.log(JSON.stringify({ command: toggle.desc.id, changes }));
assert.deepEqual(
  changes.map((e) => e[1]),
  ['always', 'onHover', 'always'],
);
// Load the real Emmet activation and edit handlers. Supply only the editor
// and extension APIs exercised by the fixtures.
const api = await load('workbench/api/common/extHostTypes.js');
const { Position, Selection, Range: R } = api;
const { URI } = await load('base/common/uri.js');
const cfg = Object.fromEntries(
  Object.entries(
    JSON.parse(readFileSync(join(em, 'package.json'), 'utf8')).contributes.configuration.properties,
  ).map(([k, o]) => [k.slice('emmet.'.length), o.default]),
);
const noop = () => ({ dispose() {} });
const languages = new Map();
const completions = new Map();
let changed, editor;
const vscode = (globalThis.vscode = {
  ...api,
  Uri: URI,
  workspace: {
    getConfiguration: () => ({ ...cfg, get: (name, def) => cfg[name] ?? def, inspect() {} }),
    onDidChangeConfiguration(f) {
      changed = f;
      return noop();
    },
    onDidSaveTextDocument: noop,
    onDidCloseTextDocument: noop,
    onDidOpenTextDocument: noop,
  },
  languages: {
    registerInlineCompletionItemProvider({ language }, p) {
      languages.set(language, p);
      return {
        dispose() {
          languages.delete(language);
        },
      };
    },
    registerCompletionItemProvider({ language }, p) {
      completions.set(language, p);
      return {
        dispose() {
          completions.delete(language);
        },
      };
    },
  },
  commands: { registerCommand: noop, executeCommand: async () => [] },
  l10n: { t: (k) => k },
  window: {
    get activeTextEditor() {
      return editor;
    },
    showErrorMessage(m) {
      throw Error(m);
    },
  },
});
let count = 0;
function setDoc(text, idx = text.length, file = join(work, 'file' + count + '.html')) {
  const doc = {
    fileName: file,
    uri: URI.file(file),
    languageId: 'html',
    version: ++count,
    get lineCount() {
      return text.split('\n').length;
    },
    getText(range) {
      return range ? text.slice(this.offsetAt(range.start), this.offsetAt(range.end)) : text;
    },
    offsetAt(p) {
      return text
        .split('\n')
        .slice(0, p.line)
        .reduce((s, v) => s + v.length + 1, p.character);
    },
    positionAt(o) {
      const a = text.slice(0, o).split('\n');
      return new Position(a.length - 1, a.at(-1).length);
    },
    validatePosition(p) {
      return p;
    },
    lineAt(p) {
      let l = typeof p === 'number' ? p : p.line;
      let t = text.split('\n')[l];
      return {
        text: t,
        lineNumber: l,
        isEmptyOrWhitespace: !t.trim(),
        firstNonWhitespaceCharacterIndex: t.length - t.trimStart().length,
        range: new R(l, 0, l, t.length),
      };
    },
  };
  const caret = doc.positionAt(idx);
  editor = {
    document: doc,
    selections: [new Selection(caret, caret)],
    get selection() {
      return this.selections[0];
    },
    options: { tabSize: 2, insertSpaces: true },
    async edit(apply, opts) {
      let changes = [];
      const replace = (r, newText) =>
        changes.push({ a: doc.offsetAt(r.start), b: doc.offsetAt(r.end), newText });
      apply({
        replace,
        insert(p, v) {
          replace(new R(p, p), v);
        },
      });
      changes.sort((x, y) => y.a - x.a);
      for (const { a, b, newText } of changes) text = text.slice(0, a) + newText + text.slice(b);
      if (changes.length) doc.version++;
      return true;
    },
  };
  return doc;
}
const { activateEmmetExtension } = require('./emmetCommon');
activateEmmetExtension({ subscriptions: [] });
console.log(
  JSON.stringify({ toggle: cfg.useInlineCompletions, inline: languages.size, classic: completions.size }),
);
assert.equal(cfg.useInlineCompletions, false);
assert.equal(languages.size, 0);
cfg.useInlineCompletions = true;
changed({ affectsConfiguration: (k) => k === 'emmet.useInlineCompletions' });
console.log(JSON.stringify({ toggle: true, inline: languages.size, classic: completions.size }));
assert.equal(languages.size, 15);
assert.equal(completions.size, 15);
for (const text of ['div', 'ul>li*2', 'd', '!']) {
  const d = setDoc(text);
  const pos = d.positionAt(text.length);
  const raw = (
    await completions
      .get('html')
      .provideCompletionItems(d, pos, {}, { triggerKind: api.CompletionTriggerKind.Invoke })
  )?.items[0]?.label;
  const item = (await languages.get('html').provideInlineCompletionItems(d, pos, {}, {}))?.[0];
  if (text === 'd') assert.equal(item, undefined);
  else {
    assert.equal(item.filterText, text);
    assert.deepEqual([d.offsetAt(item.range.start), d.offsetAt(item.range.end)], [0, text.length]);
  }
  console.log(
    JSON.stringify({
      text,
      raw: raw ?? null,
      label: item?.filterText ?? null,
      range: item && [d.offsetAt(item.range.start), d.offsetAt(item.range.end)],
      snippet: item?.insertText?.value,
    }),
  );
}

const original = '  one\n  two\n';
const d = setDoc(original);
editor.selections = [new Selection(d.positionAt(0), d.positionAt(original.length))];
let preview,
  version = d.version;
vscode.window.showInputBox = async ({ validateInput }) => {
  await validateInput('ul>li*');
  preview = d.getText();
  return undefined;
};
const { wrapWithAbbreviation } = require('./abbreviationActions');
const res = await wrapWithAbbreviation({});
console.log(JSON.stringify({ preview, afterCancel: d.getText(), return: res, edits: d.version - version }));
assert.equal(d.getText(), original);
assert.equal(res, false);
assert.equal(d.version - version, 2);
assert.equal(preview, '  <ul>\n    <li>one</li>\n    <li>two</li>\n  </ul>\n');
const localWrap = await executeEmmet({
  mode: 'wrapWithAbbreviation',
  source: original,
  selections: [{ start: 0, end: original.length }],
  input: 'ul>li*',
  language: 'html',
  settings: { indentation: '  ' },
});
let wrapped = original;
for (const x of localWrap.toReversed())
  wrapped = wrapped.slice(0, x.start) + (x.text ?? x.template) + wrapped.slice(x.end);
assert.equal(wrapped, preview);
console.log(JSON.stringify({ localEngine: wrapped }));
const { updateImageSize } = require('./updateImageSize');

const data = '<svg width="16" height="6"></svg>';
const owner = join(work, 'image-owner');
await mkdir(owner);
const abs = join(owner, 'icon.svg');
await writeFile(abs, data);
await writeFile(join(work, 'outside.svg'), data);
const server = createServer((req, res) => {
  hits++;
  res.setHeader('Content-Type', 'image/svg+xml');
  if (req.url === '/hold') return;
  if (req.url === '/large') return res.end(data.padEnd(512 * 1024 + 1));
  if (req.url === '/redirect') res.writeHead(302, { Location: '/other' });
  res.end(data);
});
let hits = 0;
server.listen(0, '127.0.0.1');
await once(server, 'listening');
try {
  const host = 'http://127.0.0.1:' + server.address().port;
  for (const [kind, url] of [
    ['relative', './icon.svg'],
    ['data', 'data:image/svg+xml;base64,' + Buffer.from(data).toString('base64')],
    ['absolute', abs.replaceAll('\\', '/')],
    ['outside', '../outside.svg'],
    ['untrusted', abs.replaceAll('\\', '/')],
    ['loopback', host + '/icon.svg'],
    ['no-approval', host + '/icon.svg'],
    ['redirect', host + '/redirect'],
    ['large', host + '/large'],
    ['cancel', host + '/hold'],
  ]) {
    const trusted = kind !== 'untrusted';
    vscode.workspace.isTrusted = trusted;
    const source = '<img src="' + url + '">';
    const documentPath = join(owner, kind + '.html');
    await writeFile(documentPath, source);
    const d = setDoc(source, 2, documentPath);
    const before = hits;
    if (kind === 'cancel') {
      // The pinned command has no cancellation parameter. Hold the body
      // until after abort so the observation cannot race a quick response.
      const controller = new AbortController();
      const accepted = once(server, 'request', { signal: AbortSignal.timeout(3000) });
      const pending = updateImageSize(controller.signal);
      const [, response] = await accepted;
      controller.abort();
      response.end(data);
      await pending;
    } else {
      await updateImageSize();
    }
    const target = d.getText().slice(source.length - 1);
    const upstreamHttp = hits - before;
    const settings = { documentPath, workspaceRoots: [owner], imageWorkspaceTrusted: trusted };
    const request = {
      source,
      mode: 'updateImageSize',
      language: 'html',
      selections: [{ start: 2, end: 2 }],
      settings,
    };
    const http = url.startsWith(host);
    if (http) {
      assert.deepEqual(await executeEmmet({
        ...request, settings: { ...settings, imageWorkspaceTrusted: false, approvedImageUrls: [url] },
      }), []);
      assert.deepEqual(await executeEmmet({
        ...request, settings: { ...settings, promptForImageUrls: true },
      }), [{ imageUrl: url }]);
      assert.equal(hits, before + upstreamHttp);
      if (kind !== 'no-approval') settings.approvedImageUrls = [url];
    }
    let edits;
    if (kind === 'cancel') {
      const controller = new AbortController();
      const accepted = once(server, 'request', { signal: AbortSignal.timeout(3000) });
      const pending = executeEmmet(request, controller.signal);
      const [, response] = await accepted;
      const closed = once(response, 'close', { signal: AbortSignal.timeout(3000) });
      controller.abort();
      edits = await pending;
      await closed;
    } else {
      edits = await executeEmmet(request);
    }
    let transformed = source;
    for (const { start, end, text } of edits.toReversed())
      transformed = transformed.slice(0, start) + text + transformed.slice(end);
    assert.equal(target, ' width="16" height="6">');
    const allowed = ['relative', 'data', 'absolute', 'loopback'].includes(kind);
    assert.equal(transformed, allowed ? d.getText() : source);
    assert.equal(readFileSync(documentPath, 'utf8'), source);
    assert.equal(upstreamHttp, Number(http));
    assert.equal(hits - before - upstreamHttp, Number(http && kind !== 'no-approval'));
    console.log(
      JSON.stringify({
        kind,
        target,
        alula: transformed.slice(source.length - 1),
        upstreamHttp,
        localHttp: hits - before - upstreamHttp,
      }),
    );
  }
} finally {
  server.close();
}

// Exercise local trust and proxy handling with an origin and a proxy both
// bound to loopback. The extension host bypasses proxies for 127.0.0.1.
const { createRemoteSchemas } = await import(new URL('json_remote_schema.mjs', localScript).href);
const { connect } = await import('node:net');
let via = 0,
  direct = 0;
const origin = createServer((req, res) => {
  direct++;
  res.end('{"const":"schema"}');
});
origin.listen(0, '127.0.0.2');
await once(origin, 'listening');
const host = '127.0.0.2:' + origin.address().port;
const url = 'http://' + host + '/schema.json';
const proxy = createServer((req, res) => {
  if (req.method !== 'GET' || req.url !== url) {
    res.writeHead(403);
    res.end();
    return;
  }
  via++;
  res.end('{"const":"schema"}');
});
proxy.on('connect', (req, socket, head) => {
  if (req.url !== host) {
    socket.destroy();
    return;
  }
  via++;
  const forward = connect(origin.address().port, '127.0.0.2', () => {
    socket.write('HTTP/1.1 200 Connection Established\r\n\r\n');
    if (head.length) forward.write(head);
    socket.pipe(forward);
    forward.pipe(socket);
  });
  forward.on('error', () => socket.destroy());
  socket.on('error', () => forward.destroy());
});
proxy.listen(0, '127.0.0.1');
await once(proxy, 'listening');
try {
  for (const [proxySupport, trusted, enabled] of [
    ['override', true, true],
    ['off', true, true],
    ['override', false, true],
    ['override', true, false],
  ]) {
    const options = { trusted, enabled, proxySupport, domains: { [url]: true },
      proxy: 'http://127.0.0.1:' + proxy.address().port };
    let p = createRemoteSchemas(options, [], () => {});
    const v = via,
      b = direct;
    let result;
    try {
      result = await p.getContent(url);
    } catch (e) {
      result = e.code;
    } finally {
      p.close();
    }
    console.log(JSON.stringify({ proxySupport, trusted, enabled, result, via: via - v, origin: direct - b }));
    assert.equal(result, !enabled ? 4 : !trusted ? 1 : '{"const":"schema"}');
    assert.equal(via - v, Number(enabled && trusted && proxySupport === 'override'));
    if (proxySupport === 'off') assert.equal(direct - b, 1);
    if (!trusted || !enabled) assert.equal(direct - b, 0);
  }
} finally {
  proxy.close();
  origin.close();
  proxy.closeAllConnections();
  origin.closeAllConnections();
}
