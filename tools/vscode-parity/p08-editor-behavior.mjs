// Run in a fresh Node 24 process. The pinned editor modules use a minimal
// vscode API in this process. All HTTP endpoints below are loopback-only.
import { registerHooks, createRequire } from 'node:module';
import { writeFile } from 'node:fs/promises';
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
// Evaluate the toolbar action with a recording configuration service.
const ts = require(join(local, 'app/native/tsserver/typescript/lib/typescript.js'));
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
console.log(JSON.stringify({ command: toggle.desc.id, changes }));
assert.deepEqual(
  changes.map((e) => e[1]),
  ['always', 'onHover'],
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
const abs = join(work, 'icon.svg');
await writeFile(abs, data);
const server = createServer((req, res) => {
  hits++;
  res.setHeader('Content-Type', 'image/svg+xml');
  res.end(data);
});
let hits = 0;
server.listen(0, '127.0.0.1');
await once(server, 'listening');
try {
  for (const [kind, url] of [
    ['relative', './icon.svg'],
    ['data', 'data:image/svg+xml;base64,' + Buffer.from(data).toString('base64')],
    ['absolute', abs.replaceAll('\\', '/')],
    ['loopback', 'http://127.0.0.1:' + server.address().port + '/icon.svg'],
  ]) {
    const source = '<img src="' + url + '">';
    const documentPath = join(work, kind + '.html');
    const d = setDoc(source, 2, documentPath);
    const before = hits;
    await updateImageSize();
    const target = d.getText().slice(source.length - 1);
    const upstreamHttp = hits - before;
    const edits = await executeEmmet({
      source,
      mode: 'updateImageSize',
      language: 'html',
      selections: [{ start: 2, end: 2 }],
      settings: { documentPath, workspaceRoots: [work] },
    });
    let transformed = source;
    for (const { start, end, text } of edits.toReversed())
      transformed = transformed.slice(0, start) + text + transformed.slice(end);
    assert.equal(target, ' width="16" height="6">');
    if (['relative', 'data'].includes(kind)) assert.equal(transformed, d.getText());
    else assert.ok(transformed === source || transformed === d.getText());
    assert.equal(upstreamHttp, Number(kind === 'loopback'));
    assert.equal(hits - before - upstreamHttp, 0);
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
// bound to 127.0.0.1. Reject every other destination.
const { createRemoteSchemas } = await import(new URL('json_remote_schema.mjs', localScript).href);
const { connect } = await import('node:net');
let via = 0,
  direct = 0;
const origin = createServer((req, res) => {
  direct++;
  res.end('{"const":"schema"}');
});
origin.listen(0, '127.0.0.1');
await once(origin, 'listening');
const host = '127.0.0.1:' + origin.address().port;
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
  const forward = connect(origin.address().port, '127.0.0.1', () => {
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
    const options = { trusted, enabled, proxySupport, proxy: 'http://127.0.0.1:' + proxy.address().port };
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
