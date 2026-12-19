// Replay LSP behavior on both sides with the #470 initialization profile.
// Run from the Alula root with the pinned Node binary and a built Code-OSS checkout.
import assert from 'node:assert/strict';
import { spawn, execFileSync } from 'node:child_process';
import { once } from 'node:events';
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { repairedBehavior, repairedCapabilities } from './p08-provider-repairs.mjs';

const [, , ref, mode] = process.argv;
const modes = ['--check', '--html', '--highlights', '--symbols', '--folding', '--selection', '--quickfix', '--json-links', '--snippets', '--organize', '--media-hover', '--workspace-symbols', '--style-rename'];
if (!ref || (mode && !modes.includes(mode)) || process.argv.length > 4) {
  throw Error('Usage: node tools/vscode-parity/p08-provider-behavior.mjs <built-Code-OSS> [' + modes.join('|') + ']');
}
const base = 'docs/diagnostics/2026-12-12-p08/';
const require = createRequire(resolve('scripts/html-language-server/package.json'));
const { CancellationToken, createMessageConnection } = require('vscode-jsonrpc/node');
const { URI } = require('vscode-uri');
const md = new (require('markdown-it'))({ html: true });
const profile = require(resolve(base, 'p08-provider-capabilities.json'));
const current = repairedCapabilities(profile);
const revision = execFileSync('git', ['-C', ref, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
assert.equal(revision, profile.sourceRef);
const files = {
  'test.html': ['html', `<section>
  <script>
    function add(a, b) { return a + b; }
    const sum = add(1, 2);
    const broken = ;
  </script>
  <style>.a { colr: red; }</style>
</section>`],
  'test.hbs': ['handlebars', '<section>{{name}}<style>.a{colr:red}</style><script>const x = ;</script></section>'],
  'test.css': ['css', '.item {\n  colr: red;\n}\n.item { color: blue; }'],
  'palette.json': ['json', '{\n  "accent": "#aabbcc",\n  "$defs": {"n":{"type":"string"}},\n  "item": {"$ref":"#/$defs/n"},\n  "bad": true,\n}'],
  'sample.code-snippets': ['snippets', '{\n // comment\n "greet": { "body": "Hello" }\n}'],
  'package.json': ['json', '{"name":"sample","displayName":"%title%","description":"%title%","engines":{"vscode":"*"}}'],
  'package.nls.json': ['json', '{"title":"Example"}'],
  'test.md': ['markdown', '# Scope Alpha\n\n![logo](./logo.png)\n\n[bad](#missing)\n\n## Nested\n\n[text][b]\n\n[b]: ./notes.md\n[a]: ./notes.md\n\n[go](./notes.md)'],
  'notes.md': ['markdown', '# Scope Notes\n'],
};
const extensions = ['prompt', 'instructions', 'chatagent', 'skill'];
for (const language of extensions) files[language + '.md'] = [language, '# Heading\n\n[go](./notes.md)'];
for (const lang of ['less', 'scss']) files['test.' + lang] = [lang, files['test.css'][1]];
files['palette.jsonc'] = ['jsonc', files['palette.json'][1]];
const mdOptions = enabled => ({
  server: { log: 'off' },
  suggest: { paths: { enabled, includeWorkspaceHeaderCompletions: 'onDoubleHash' } },
  occurrencesHighlight: { enabled: true },
  validate: {
    enabled, fileLinks: { enabled: 'warning', markdownFragmentLinks: 'inherit' },
    referenceLinks: { enabled: 'warning' }, fragmentLinks: { enabled: 'warning' },
    unusedLinkDefinitions: { enabled: 'hint' }, duplicateLinkDefinitions: { enabled: 'warning' },
    ignoredLinks: [],
  },
});
const schemas = [{ fileMatch: ['*palette.json', '*palette.jsonc'], schema: {
  type: 'object', properties: { accent: { type: 'string', format: 'color-hex' } },
} }];
const services = {
  html: ['server', 'test.html', 'test.hbs'],
  css: ['stylesheet_server', 'test.css', 'test.scss', 'test.less'],
  json: ['json_server', 'palette.json', 'palette.jsonc', 'sample.code-snippets', 'package.json', 'package.nls.json'],
  markdown: ['markdown_server', 'test.md', 'notes.md', ...extensions.map(id => id + '.md')],
};
const position = (line, character) => ({ line, character });
const range = (line, left, right) => ({ start: position(line, left), end: position(line, right) });
const span = ({ start, end }) => [start.line, start.character, end.line, end.character].join(',');
const diagnostic = d => [span(d.range), d.severity, d.code ?? ''].join('/');

// #568: check complete protocol replies, including the original HTML URI.
async function checkEmbeddedScript(request, notify, { uri, text }, scriptsEnabled) {
  const textDocument = { uri };
  const at = (method, position, extra) =>
    request('textDocument/' + method, { textDocument, position, ...extra });
  const empty = async pos => {
    assert.deepEqual(await at('definition', pos), []);
    assert.deepEqual(await at('references', pos, { context: { includeDeclaration: true } }), []);
    assert.equal(await at('signatureHelp', pos), null);
  };
  if (!scriptsEnabled) {
    await empty(position(3, 17));
    assert.equal(await at('signatureHelp', position(3, 20)), null);
    return;
  }
  const positive = async shift => {
    const call = position(3, 17 + shift);
    const definition = { uri, range: range(2, 13 + shift, 16 + shift) };
    const use = { uri, range: range(3, 16 + shift, 19 + shift) };
    assert.deepEqual(await at('definition', call), [definition]);
    // The pinned HTML mode returns both entries for either reference context.
    for (const includeDeclaration of [true, false]) {
      assert.deepEqual(await at('references', call, { context: { includeDeclaration } }), [definition, use]);
    }
    for (const activeParameter of [0, 1]) {
      const pos = position(3, (activeParameter ? 23 : 20) + shift);
      assert.deepEqual(await at('signatureHelp', pos), {
        activeSignature: 0, activeParameter,
        signatures: [{
          label: 'add(a: any, b: any): any',
          parameters: ['a: any', 'b: any'].map(label => ({ label, documentation: '' })),
        }],
      });
    }
  };
  await positive(0);
  await empty(position(0, 3)); // section
  await empty(position(4, 17)); // malformed script
  await empty(position(200, 10));
  await notify('workspace/didChangeConfiguration', { settings: { uri, html: { validate: { scripts: false } } } });
  await positive(0);
  const prefix = '/*🌟*/';
  const changed = text.replace('function', prefix + 'function').replace('const sum', prefix + 'const sum')
    .replaceAll('\n', '\r\n');
  await notify('textDocument/didChange', {
    textDocument: { uri, version: 2 }, contentChanges: [{ text: changed }],
  });
  await positive(prefix.length);
  await notify('textDocument/didClose', { textDocument });
  await empty(position(3, 17 + prefix.length));
  assert.equal(await at('signatureHelp', position(3, 20 + prefix.length)), null);
}

// #569. Extra sessions leave the original #562 requests and registrations intact.
async function checkDocumentHighlights(kind, reference, request, notify, asUri, registrations, dynamic, rpc) {
  const [, first] = services[kind];
  const uri = asUri(first);
  const textDocument = { uri };
  const highlight = async (line, character, expected, name = first) => {
    const result = await request('textDocument/documentHighlight', {
      textDocument: { uri: asUri(name) }, position: position(line, character),
    });
    assert.deepEqual(result?.map(h => span(h.range) + ':' + h.kind) ?? null, expected,
      (reference ? 'Code-OSS ' : 'Alula ') + name + ' ' + line + ',' + character);
  };
  const change = text => notify('textDocument/didChange', {
    textDocument: { uri, version: 2 }, contentChanges: [{ text }],
  });
  // A response can beat its cancellation on stdio. Require an acknowledged
  // cancellation in the group, then check that a fresh request still succeeds.
  const cancel = async position => {
    const attempts = await Promise.allSettled(Array.from({ length: 3 }, () =>
      rpc.sendRequest('textDocument/documentHighlight', { textDocument, position }, CancellationToken.Cancelled)));
    for (const reply of attempts) {
      if (reply.status === 'rejected') assert.equal(reply.reason.code, -32800);
      else if (reference && kind === 'markdown') assert.ok([0, 2].includes(reply.value?.length));
      else assert.equal(reply.value?.length, 2);
    }
    // The pinned Markdown worker can return [] on cancellation or a cached match.
    if (!reference || kind !== 'markdown') assert.ok(attempts.some(reply => reply.status === 'rejected'));
  };
  if (kind !== 'markdown') await cancel(position(0, 2));
  if (kind === 'html') {
    await highlight(0, 2, ['0,1,0,8:2', '7,2,7,9:2']);
    await highlight(3, 17, ['2,13,2,16:3', '3,16,3,19:1']);
    await change('🌟<section>section<section>section</section></section>\r\n' +
      '<style>.item{} .item{} /*.item*/</style>\r\n<script>let item = 1; item++; "item";</script>');
    await highlight(0, 4, ['0,3,0,10:2', '0,46,0,53:2']);
    await highlight(0, 13, []);
    await highlight(0, 21, ['0,19,0,26:2', '0,36,0,43:2']);
    await highlight(1, 9, ['1,7,1,12:3', '1,15,1,20:3']);
    await highlight(2, 14, ['2,12,2,16:3', '2,22,2,26:3']);
  } else if (kind === 'css') {
    for (const name of ['test.css', 'test.scss']) {
      await highlight(0, 2, ['0,0,0,5:3', '3,0,3,5:3'], name);
    }
    await highlight(0, 2, ['0,1,0,5:2', '3,1,3,5:2'], 'test.less');
    await change('/*🌟*/.item {}\r\n.item { content: ".item"; } /* .item */');
    await highlight(0, 8, ['0,6,0,11:3', '1,0,1,5:3']);
    await highlight(1, 37, []);
  } else {
    const toggle = enabled => notify('workspace/didChangeConfiguration', {
      settings: reference ? { markdown: { ...mdOptions(false), occurrencesHighlight: { enabled } } }
        : { uri, markdown: { 'occurrencesHighlight.enabled': enabled } },
    });
    await highlight(8, 7, null);
    await toggle(true);
    await cancel(position(8, 7));
    const marks = ['8,7,8,8:2', '10,1,10,2:3'];
    await highlight(8, 7, marks);
    await highlight(10, 1, marks);
    await highlight(8, 2, []);
    if (!reference) await highlight(0, 4, null, 'notes.md');
    await toggle(false);
    await highlight(8, 7, null);
    const events = () => registrations.filter(event => event.endsWith('/documentHighlight'));
    if (dynamic) {
      for (let i = 0; i < 100 && events().length < 2; i++) await delay(10);
      assert.deepEqual(events(), ['+textDocument/documentHighlight', '-textDocument/documentHighlight']);
    } else {
      assert.deepEqual(events(), []);
    }
  }
  await notify('textDocument/didClose', { textDocument });
  await highlight(0, 2, kind === 'markdown' ? null : []);
}

// #570. A rename is a workspace edit distinct from linked editing. Compare
// every URI, range and replacement, including the pinned service's collisions.
async function checkHtmlRename(request, notify, rpc, asUri, scriptsEnabled) {
  const uri = asUri('test.html');
  const textDocument = { uri };
  const rename = async (line, character, newName, ranges, target = uri) => {
    const result = await request('textDocument/rename', {
      textDocument: { uri: target }, position: position(line, character), newName,
    });
    assert.deepEqual(result, ranges ? {
      changes: { [target]: ranges.map(range => ({ range, newText: newName })) },
    } : null);
  };
  const tags = [range(0, 1, 8), range(7, 2, 9)];
  const add = scriptsEnabled ? [range(2, 13, 16), range(3, 16, 19)] : null;
  await rename(0, 2, 'article', tags);
  await rename(7, 4, 'article', tags);
  await rename(3, 17, 'sum', add);
  await rename(6, 10, 'b', null); // embedded CSS has no rename mode
  await rename(0, 2, 'article', [range(0, 1, 8), range(0, 74, 81)], asUri('test.hbs'));
  await rename(200, 10, 'article', null);
  await rename(4, 17, 'article', null);
  await notify('workspace/didChangeConfiguration', { settings: {
    uri, html: { validate: { scripts: false, styles: false }, autoClosingTags: false },
  } });
  await rename(3, 17, 'newAdd', add);
  await rename(0, 2, 'article', tags);
  if (!scriptsEnabled) return;
  const text = '🌟<section>section<section>section</section></section>\r\n' +
    '<style>.item{} .item{} /*.item*/</style>\r\n<script>let item = 1; item++; "item";</script>\r\n' +
    '<script>let other = item;</script>\r\n<section class="item"><br></section>';
  await notify('textDocument/didChange', {
    textDocument: { uri, version: 2 }, contentChanges: [{ text }],
  });
  const args = { textDocument, position: position(0, 4), newName: 'article' };
  const attempts = await Promise.allSettled(Array.from({ length: 3 }, () =>
    rpc.sendRequest('textDocument/rename', args, CancellationToken.Cancelled)));
  assert.ok(attempts.some(reply => reply.status === 'rejected'));
  for (const reply of attempts) {
    if (reply.status === 'rejected') assert.equal(reply.reason.code, -32800);
    else assert.equal(reply.value.changes[uri].length, 2);
  }
  await rename(0, 4, 'article', [range(0, 3, 10), range(0, 46, 53)]);
  await rename(0, 21, 'other', [range(0, 19, 26), range(0, 36, 43)]);
  await rename(4, 24, 'other', [range(4, 23, 25)]);
  const item = [range(2, 12, 16), range(2, 22, 26), range(3, 20, 24)];
  await rename(2, 14, 'other', item);
  await rename(3, 22, 'other', item);
  for (const [line, character] of [[0, 13], [1, 9], [2, 31], [4, 16]]) {
    await rename(line, character, 'other', null); // text, CSS, string, attribute
  }
  await notify('textDocument/didClose', { textDocument });
  await rename(0, 4, 'article', null);
}

// #571. Compare both LSP symbol shapes without flattening children, sorting
// results or discarding detail, container labels or selection ranges.
async function checkDocumentSymbols(kind, request, notify, asUri, rpc) {
  const [, first] = services[kind];
  const others = {
    html: ['test.hbs'],
    css: ['test.scss', 'test.less'],
    json: ['palette.jsonc', 'sample.code-snippets'],
  }[kind];
  const uri = asUri(first);
  const textDocument = { uri };
  const method = 'textDocument/documentSymbol';
  const read = async name => {
    const result = await request(method, { textDocument: { uri: asUri(name) } });
    for (const symbol of result) {
      if (symbol.location) {
        assert.equal(symbol.location.uri, asUri(name));
        symbol.location.uri = name; // normalize the two distinct temporary roots
      }
    }
    return result;
  };
  const cancelled = await Promise.allSettled(Array.from({ length: 3 }, () =>
    rpc.sendRequest(method, { textDocument }, CancellationToken.Cancelled)));
  for (const reply of cancelled) {
    if (reply.status === 'rejected') assert.equal(reply.reason.code, -32800);
  }
  assert.ok(cancelled.some(reply => reply.status === 'rejected'), kind + ' did not acknowledge cancellation');
  const samples = { initial: await read(first) };
  for (const name of others) samples[name] = await read(name);
  const text = {
    html: '🌟<main id="pane"><section><br></section></main>\r\n' +
      '<style>.item { color: red; }</style>\r\n<script>class Item { price() { return 1; } }</script>',
    css: '/*🌟*/@media screen {\r\n.item { color: blue; }\r\n}',
    json: '{"🌟":{"items":[{"code":true},2]},\r\n"other":null}',
  }[kind];
  await notify('textDocument/didChange', {
    textDocument: { uri, version: 2 }, contentChanges: [{ text }],
  });
  samples.unsaved = await read(first);
  assert.notDeepEqual(samples.unsaved, samples.initial);
  if (kind === 'json') {
    await notify('workspace/didChangeConfiguration', { settings: { uri, json: { resultLimit: 2 } } });
    samples.limited = await read(first);
    assert.equal(samples.limited.length, 2);
  }
  await notify('textDocument/didClose', { textDocument });
  assert.deepEqual(await read(first), []);
  return samples;
}

// #572. Preserve order and optional kind/character fields. JSON settings are
// sent by the client per dialect. The Markdown worker ignores rangeLimit.
async function checkFoldingRanges(kind, request, notify, asUri, opened, rpc, limited) {
  const [, first] = services[kind];
  const uri = asUri(first);
  const textDocument = { uri };
  const method = 'textDocument/foldingRange';
  const read = (name = first) => request(method, { textDocument: { uri: asUri(name) } });
  const edit = async (name, text) => {
    const doc = opened.get(asUri(name));
    // The reference Markdown server delegates tokenization to this client.
    doc.text = text;
    doc.version++;
    await notify('textDocument/didChange', {
      textDocument: { uri: doc.uri, version: doc.version }, contentChanges: [{ text }],
    });
    return read(name);
  };
  if (kind === 'json') {
    for (const name of [first, 'palette.jsonc']) {
      await notify('workspace/didChangeConfiguration', { settings: { uri: asUri(name), json: {} } });
    }
  }
  const attempts = await Promise.allSettled(Array.from({ length: 3 }, () =>
    rpc.sendRequest(method, { textDocument }, CancellationToken.Cancelled)));
  for (const reply of attempts) {
    if (reply.status === 'rejected') assert.equal(reply.reason.code, -32800);
  }
  if (kind !== 'markdown') assert.ok(attempts.some(reply => reply.status === 'rejected'));
  const result = { initial: await read() };
  const text = {
    html: '<!-- #region outer -->\r\n<main>\r\n<style>\r\n.a {\r\n color:red;\r\n}\r\n</style>\r\n' +
      '<script>\r\nfunction foo() {\r\n return "🌟";\r\n}\r\n</script>\r\n</main>\r\n<!-- #endregion -->',
    css: '/* #region outer */\r\n@media screen {\r\n.item {\r\n content:"🌟";\r\n}\r\n}\r\n/* #endregion */',
    json: '{\r\n "🌟": [\r\n  {\r\n   "item":1\r\n  }\r\n ],\r\n "n": 2\r\n}',
    markdown: '# 🌟\r\n\r\nhello\r\n\r\n## Inner\r\n\r\n~~~js\r\nalert(1)\r\n~~~\r\n\r\n# Tail\r\n\r\nend',
  }[kind];
  result.unsaved = await edit(first, text);
  const counts = { html: 6, css: 3, json: 3, markdown: 4 };
  assert.equal(result.unsaved.length, limited && kind !== 'markdown' ? 1 : counts[kind]);
  if (kind === 'css') {
    for (const name of ['test.scss', 'test.less']) result[name] = await edit(name, text);
  } else if (kind === 'json') {
    const jsonc = 'palette.jsonc';
    result.jsonc = await edit(jsonc, '// #region outer\r\n' + text + '\r\n// #endregion');
    for (const name of [first, jsonc]) {
      await notify('workspace/didChangeConfiguration', {
        settings: { uri: asUri(name), json: { jsonFoldingLimit: 2, jsoncFoldingLimit: 3 } },
      });
    }
    result.configured = await read();
    result.configuredJsonc = await read(jsonc);
    assert.equal(result.configured.length, 2);
    assert.equal(result.configuredJsonc.length, 3);
  }
  assert.deepEqual(await edit(first, ''), []);
  await notify('textDocument/didClose', { textDocument });
  assert.deepEqual(await read(), kind === 'markdown' ? [] : null);
  return result;
}

// #573. Keep the full parent chain, including equal adjacent ranges in HTML
// and JSON. Deduplication belongs to the client's selection history.
async function checkSelectionRanges(kind, request, notify, asUri, opened, rpc, scriptsEnabled) {
  const [, first] = services[kind];
  const uri = asUri(first);
  const textDocument = { uri };
  const method = 'textDocument/selectionRange';
  const initial = {
    html: [[0, 2], [3, 17], [6, 20]], css: [[0, 2], [1, 10]],
    json: [[1, 16], [2, 25], [3, 24]], markdown: [[0, 2], [2, 10], [8, 7]],
  }[kind].map(([l, c]) => position(l, c));
  const before = (a, b) => a.line < b.line || (a.line === b.line && a.character <= b.character);
  const read = async (positions, name = first) => {
    const result = await request(method, { textDocument: { uri: asUri(name) }, positions });
    assert.equal(result.length, positions.length);
    for (const [index, item] of result.entries()) {
      let child = { start: positions[index], end: positions[index] };
      for (let level = item; level; level = level.parent) {
        assert.ok(before(level.range.start, child.start) && before(child.end, level.range.end));
        child = level.range;
      }
    }
    return result;
  };
  const attempts = await Promise.allSettled(Array.from({ length: 3 }, () =>
    rpc.sendRequest(method, { textDocument, positions: initial }, CancellationToken.Cancelled)));
  for (const reply of attempts) {
    if (reply.status === 'rejected') assert.equal(reply.reason.code, -32800);
  }
  if (kind !== 'markdown') assert.ok(attempts.some(reply => reply.status === 'rejected'));
  const samples = { initial: await read(initial) };
  if (!scriptsEnabled) assert.equal(span(samples.initial[1].range), '1,10,5,2');
  if (kind === 'css') {
    for (const name of ['test.scss', 'test.less']) samples[name] = await read(initial, name);
  }
  if (kind === 'json') samples.jsonc = await read(initial, 'palette.jsonc');
  const edit = async text => {
    const doc = opened.get(uri);
    doc.text = text;
    doc.version++;
    await notify('textDocument/didChange', {
      textDocument: { uri, version: doc.version }, contentChanges: [{ text }],
    });
  };
  const [text, points] = {
    html: ['🌟<main>\r\n<section id="title">text</section>\r\n</main>', [[1, 15], [0, 4]]],
    css: ['/*🌟*/.item {\r\n color: blue;\r\n}', [[1, 9], [0, 8]]],
    json: ['{"🌟":"text",\r\n "data": [42,1]}', [[1, 10], [0, 2], [0, 4]]],
    markdown: ['# 🌟 Title\r\n\r\n[See this](./notes.md)\r\n\r\n## Sub\r\n\r\nhello', [[2, 14], [0, 6]]],
  }[kind];
  await edit(text);
  samples.unsaved = await read(points.map(([l, c]) => position(l, c)));
  if (kind === 'json') assert.equal(span(samples.unsaved[1].range), '0,2,0,4');
  assert.deepEqual(await read([]), []);
  await edit('');
  const empty = { textDocument, positions: [position(0, 0)] };
  samples.empty = await request(method, empty);
  await notify('textDocument/didClose', { textDocument });
  assert.deepEqual(await request(method, empty), []);
  return samples;
}

// #589. Reparse the fixed provider's proposed collision and inspect which
// declarations would be grouped with the formerly unambiguous use.
async function checkStyleRename(reference, request, notify, asUri) {
  for (const [name, text, oldName, occupied, safe, ranges] of [
    ['test.css', ':root { --ink: red; --occupied: blue; }\r\n/*😀*/.card { color: var(--ink); }\r\n',
      '--ink', '--occupied', '--tone', [range(0, 8, 13), range(1, 25, 30)]],
    ['test.less', '@ink: red;\r\n/*😀*/.outer { @ink: blue; @taken: blue; color: @ink; }\r\n.second { color: @ink; }\r\n',
      '@ink', '@taken', '@local', [range(1, 15, 19), range(1, 48, 52)]],
  ]) {
    const uri = asUri(name);
    const change = (version, value) => notify('textDocument/didChange', {
      textDocument: { uri, version }, contentChanges: [{ text: value }],
    });
    await change(2, text);
    const at = ranges[1].start;
    const call = (method, pos, params = {}) => request('textDocument/' + method,
      { textDocument: { uri }, position: pos, ...params });
    const edits = (newText) => ranges.map(range => ({ newText, range }));
    const expectRename = async newName => {
      const value = await call('rename', at, { newName });
      if (!reference && newName === occupied) {
        assert.equal(value, null);
      } else {
        const changes = reference ? value.changes[uri] : value.documentChanges[0].edits;
        if (!reference) assert.deepEqual(value.documentChanges[0].textDocument, { uri, version: 2 });
        assert.deepEqual(changes.sort((a, b) => span(a.range).localeCompare(span(b.range))), edits(newName));
      }
    };
    await expectRename(occupied);
    await expectRename(safe);
    const lines = text.split('\r\n');
    for (const { start, end } of ranges.toReversed()) {
      const line = lines[start.line];
      assert.equal(line.slice(start.character, end.character), oldName);
      lines[start.line] = line.slice(0, start.character) + occupied + line.slice(end.character);
    }
    await change(3, lines.join('\r\n'));
    const projected = position(1, lines[1].lastIndexOf(occupied) + 2);
    const group = await call('documentHighlight', projected);
    assert.equal(group.length, 3, name + ' would capture an additional declaration');
    await change(4, text);
    assert.equal((await call('documentHighlight', at)).length, 2);
  }
}

// #574. Only feed the service diagnostics actually received for this resource.
async function pushedMarkers(published, uri, count) {
  for (let i = 0; i < 120 && published.get(uri)?.length !== count; i++) await delay(25);
  assert.equal(published.get(uri)?.length, count, uri);
  return published.get(uri);
}

async function checkStylesheetFixes(reference, request, notify, asUri, published) {
  for (const name of services.css.slice(1)) {
    const uri = asUri(name);
    const textDocument = { uri };
    const lint = async enabled => {
      const options = { validate: true, lint: { unknownProperties: enabled ? 'warning' : 'ignore' } };
      await notify('workspace/didChangeConfiguration', { settings: reference
        ? { css: options, scss: options, less: options } : { uri, stylesheet: options } });
    };
    const read = async count => {
      const items = reference ? (await request('textDocument/diagnostic', { textDocument })).items
        : await pushedMarkers(published, uri, count);
      assert.equal(items.length, count);
      return items;
    };
    const actions = diagnostics => request('textDocument/codeAction', {
      textDocument, range: diagnostics[0]?.range ?? range(1, 2, 6), context: { diagnostics, only: ['quickfix'] },
    });
    const fixes = async (version, start) => {
      const markers = await read(1);
      const target = range(1, start, start + 4);
      assert.equal(markers[0].code, 'unknownProperties');
      assert.deepEqual(markers[0].range, target);
      assert.deepEqual(await actions(markers), ['color', 'clear', 'clip'].map(newText => ({
        title: "Rename to '" + newText + "'", kind: 'quickfix', diagnostics: markers,
        edit: { documentChanges: [{ textDocument: { uri, version }, edits: [{ range: target, newText }] }] },
      })));
      return markers;
    };
    await lint(true);
    const original = await fixes(1, 2);
    assert.deepEqual(await actions([]), []);
    await lint(false);
    assert.deepEqual(await actions(await read(0)), []);
    await lint(true);
    const change = (version, text) => notify('textDocument/didChange', {
      textDocument: { uri, version }, contentChanges: [{ text }],
    });
    const text = '/*🌟*/ .item {\r\n/*🌟*/ colr: red;\r\n}';
    await change(2, text);
    assert.deepEqual(await actions(original), []);
    await fixes(2, 7);
    await change(3, text.replace('colr', 'color'));
    assert.deepEqual(await actions(await read(0)), []);
    await change(4, text);
    await fixes(4, 7);
  }
}

// #575. Schema matches determine color sources. Internal links use a one-based
// line/column fragment on the same document, independently of the schema.
async function checkJsonColorsAndLinks(reference, request, notify, asUri) {
  for (const name of ['palette.json', 'palette.jsonc']) {
    const uri = asUri(name);
    const textDocument = { uri };
    const configure = schemas => notify('workspace/didChangeConfiguration', {
      settings: { uri, json: { validate: reference ? { enable: true } : true, schemas } },
    });
    const call = (method, params) => request('textDocument/' + method, { textDocument, ...params });
    const check = async (target, rgba, link, fragment) => {
      const [r, g, b, a] = rgba ?? [0, 0, 0, 0];
      const color = { red: r / 255, green: g / 255, blue: b / 255, alpha: a / 255 };
      assert.deepEqual(await call('documentColor'), target ? [{ range: target, color }] : []);
      assert.deepEqual(await call('documentLink'), link ? [{ range: link, target: uri + fragment }] : []);
      if (target) {
        const replacement = { red: 1, green: 0, blue: 0, alpha: 0.5 };
        assert.deepEqual(await call('colorPresentation', { color: replacement, range: target }), [{
          label: '#ff000080', textEdit: { range: target, newText: '"#ff000080"' },
        }]);
      }
    };
    const change = (version, text) => notify('textDocument/didChange', {
      textDocument: { uri, version }, contentChanges: [{ text }],
    });
    await configure([]);
    await check(null, null, range(3, 19, 28), '#3,17');
    await configure(schemas);
    await check(range(1, 12, 21), [170, 187, 204, 255], range(3, 19, 28), '#3,17');
    await change(2, '{\r\n "🌟":1,"accent":"#12345678","other":"#ff0000",\r\n' +
      ' "$defs":{"n":{"type":"string"}},\r\n "item":{"$ref":"#/$defs/n"},"web":"https://example.net"\r\n}');
    await check(range(1, 17, 28), [18, 52, 86, 120], range(3, 17, 26), '#3,15');
    await change(3, '{"accent":"red","$ref":"#/missing","web":"https://example.net"}');
    await check();
    await notify('textDocument/didClose', { textDocument });
    await check();
  }
}

// #576. Read just the schema declarations from the pinned Git objects. The
// reference JSON extension normally receives these through the workbench.
function referenceSnippetAssociations() {
  const ts = require('../../app/native/tsserver/typescript');
  const source = path => execFileSync('git', ['-C', ref, 'show', revision + ':' + path], { encoding: 'utf8' });
  const contribution = source('src/vs/workbench/contrib/snippets/browser/snippets.contribution.ts');
  const start = contribution.indexOf('const languageScopeSchemaId');
  const end = contribution.indexOf('const reg =', start);
  assert.ok(start > 0 && end > start);
  const { outputText } = ts.transpileModule(contribution.slice(start, end) + '\n[languageScopeSchema, globalSchema];',
    { compilerOptions: { target: ts.ScriptTarget.ES2022 } });
  const definitions = require('node:vm').runInNewContext(outputText, { nls: { localize: (_, text) => text } });
  const { jsonValidation } = JSON.parse(source('extensions/configuration-editing/package.json')).contributes;
  return definitions.map(schema => {
    const contribution = jsonValidation.find(entry => entry.url === schema.id);
    const pattern = contribution.fileMatch.replace('%APP_SETTINGS_HOME%', '/User');
    return { uri: schema.id, fileMatch: [pattern.startsWith('/') ? pattern : '/' + pattern], schema };
  });
}

async function checkSnippets(reference, request, notify, asUri, published) {
  const global = 'sample.code-snippets';
  const user = 'User/snippets/javascript.json';
  const text = files[global][1];
  await notify('textDocument/didOpen', {
    textDocument: { uri: asUri(user), languageId: 'snippets', version: 1, text },
  });
  const config = (name, kind) => notify('workspace/didChangeConfiguration', {
    settings: { uri: asUri(name), json: {
      validate: reference ? { enable: true } : true,
      ...(!reference && kind ? { configurationSchema: { key: kind, kind, uri: 'vscode://schemas/' + kind } } : {}),
    } },
  });
  const markers = async (name, expected) => {
    const uri = asUri(name);
    const actual = reference ?
      (await request('textDocument/diagnostic', { textDocument: { uri } })).items :
      await pushedMarkers(published, uri, expected.length);
    assert.deepEqual(actual.map(diagnostic), expected);
  };
  for (const name of [global, user]) {
    await config(name);
    await markers(name, ['1,1,1,11/1/521']);
  }
  if (reference) await notify('json/schemaAssociations', referenceSnippetAssociations());
  for (const name of [global, user]) {
    const uri = asUri(name);
    const textDocument = { uri };
    const change = async (version, text) => {
      published.delete(uri);
      await notify('textDocument/didChange', {
        textDocument: { uri, version }, contentChanges: [{ text }],
      });
    };
    await config(name, name === global ? 'global-snippets' : 'snippets');
    await markers(name, []);
    const edits = await request('textDocument/formatting', {
      textDocument, options: { tabSize: 2, insertSpaces: true },
    });
    const { TextDocument } = require('vscode-languageserver-textdocument');
    assert.equal(edits.length, 4);
    assert.equal(TextDocument.applyEdits(TextDocument.create(uri, 'snippets', 1, text), edits),
      '{\n  // comment\n  "greet": {\n    "body": "Hello"\n  }\n}');
    await change(2, '{\r\n // 🌟\r\n "greet":{"scope":"html","body":"hello"},\r\n}');
    await markers(name, name === global ? [] : ['2,10,2,17/2/']);
    await change(3, '{"greet":{"prefix":"hi"}}');
    await markers(name, ['0,9,0,24/2/']);
    await change(4, '{"greet":{"body":123}}');
    await markers(name, ['0,17,0,20/2/']);
    await notify('textDocument/didClose', { textDocument });
  }
}

// #577. The pinned worker can address one line beyond an unterminated
// document for an EOF insertion. Compare edits at their actual text offsets.
async function checkOrganizeDefinitions(reference, request, notify, asUri, opened) {
  const uri = asUri('test.md');
  const textDocument = { uri };
  const doc = opened.get(uri);
  const kind = 'source.organizeLinkDefinitions';
  const ask = only => request('textDocument/codeAction', {
    textDocument, range: range(0, 0, 0), context: { diagnostics: [], only: [only] },
  });
  const resolve = action => request('codeAction/resolve', action);
  const edit = async text => {
    doc.text = text;
    doc.version++;
    await notify('textDocument/didChange', {
      textDocument: { uri, version: doc.version }, contentChanges: [{ text }],
    });
  };
  const check = async (only, expected) => {
    const actions = await ask(only);
    assert.equal(actions.length, 1);
    const [action] = actions;
    assert.equal(action.kind, kind);
    assert.equal(action.title, 'Organize link definitions');
    const { edit } = await resolve(action);
    const changes = edit?.changes ?? Object.fromEntries((edit?.documentChanges ?? []).map(change => {
      assert.equal(change.textDocument.version, doc.version);
      return [change.textDocument.uri, change.edits];
    }));
    assert.deepEqual(Object.keys(changes), [uri]);
    const lines = doc.text.split(/\r?\n/);
    const eof = position(lines.length - 1, lines.at(-1).length);
    const edits = changes[uri].map(({ range: target, newText }) => {
      if (target.start.line === lines.length) {
        assert.deepEqual(target, range(lines.length, 0, 0));
        target = { start: eof, end: eof };
      }
      return { range: target, newText: newText.replaceAll('\r\n', '\n') };
    });
    assert.deepEqual(edits, expected);
  };
  assert.deepEqual(await ask('quickfix'), []);
  const edits = [
    { range: { start: position(10, 0), end: position(11, 15) }, newText: '' },
    { range: range(13, 16, 16), newText: '\n\n[b]: ./notes.md' },
  ];
  await check('source', edits);
  await check(kind, edits);
  const stale = (await ask(kind))[0];
  await edit('# No definitions\r\n[bad][missing]');
  if (!reference) assert.equal((await resolve(stale)).edit, undefined);
  await check(kind, []);
  await edit('🌟 [beta][b] [alpha][a] [bad][missing]\r\n\r\n[b]: b.md\r\n[a]: a.md\r\n[c]: unused.md\r\n');
  await check(kind, [{
    range: { start: position(2, 0), end: position(4, 14) }, newText: '[a]: a.md\n[b]: b.md',
  }]);
  await edit('[known][a]\n\n[a]: ./notes.md\n');
  await check(kind, []);
}

// #578. The language worker should describe media without fetching it.
async function checkMediaHover(reference, request, notify, asUri, opened, root) {
  const uri = asUri('test.md');
  const textDocument = { uri };
  const image = target => '[![](' + target + '|width=300)](' + target + ')';
  const check = async (line, character, target, value) => {
    const hover = await request('textDocument/hover', { textDocument, position: position(line, character) });
    assert.deepEqual(hover, target ? { contents: { kind: 'markdown', value }, range: target } : null);
  };
  await check(2, 12, range(2, 8, 18), image(asUri('logo.png')));
  await check(10, 8);
  const hits = [];
  const server = require('node:http').createServer((req, res) => {
    hits.push(req.url);
    res.writeHead(404).end();
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  try {
    const remote = 'http://127.0.0.1:' + server.address().port + '/demo.png';
    writeFileSync(join(root, 'media.svg'), '<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"/>');
    const text = '🌟 ![alt](./missing%20image.png "caption")\r\n[play](./video.mp4 "title")\r\n' +
      '[text](./notes.md)\r\n[remote](' + remote + ')\r\n[other](./video.webm)\r\n' +
      '[link][id]\r\n\r\n[id]: ./logo.png\r\n[local](./media.svg)';
    opened.get(uri).text = text;
    await notify('textDocument/didChange', {
      textDocument: { uri, version: 2 }, contentChanges: [{ text }],
    });
    for (const enabled of [true, false]) {
      await notify('workspace/didChangeConfiguration', { settings: {
        uri, markdown: reference ? mdOptions(enabled) : {
          'validate.enabled': enabled, 'suggest.paths.enabled': enabled,
        },
      } });
      await check(0, 18, range(0, 10, 31), image(asUri('missing image.png')));
      await check(1, 11, range(1, 7, 18),
        '<video width="300" src="' + asUri('video.mp4') + '" autoplay loop controls muted></video>');
      await check(3, 17, range(3, 9, 9 + remote.length), image(remote));
      await check(7, 9, range(7, 6, 16), image(asUri('logo.png')));
      await check(8, 12, range(8, 8, 19), image(asUri('media.svg')));
      for (const [l, c] of [[0, 6], [0, 36], [1, 21], [2, 12], [4, 11], [5, 8]]) await check(l, c);
    }
    await notify('textDocument/didClose', { textDocument });
    await check(0, 18);
    assert.deepEqual(hits, []);
  } finally {
    await new Promise(resolve => server.close(resolve));
  }
}

// #579. Both roots contain an unopened file with the same basename. The
// reference extension reads these through its workspace callbacks.
async function checkMarkdownSymbols(reference, request, notify, asUri, opened, root, secondRoot) {
  const filesOnDisk = [
    [root, '# Scope Disk\r\n\r\n## Scope 🌟\r\n'],
    [secondRoot, '# Scope Second\r\n'],
  ];
  for (const [folder, text] of filesOnDisk) {
    const file = join(folder, 'unopened.md');
    const uri = URI.file(file).toString();
    writeFileSync(file, text);
    opened.set(uri, { uri, text, languageId: 'markdown', version: 1 });
  }
  const search = query => request('workspace/symbol', { query });
  const rootSymbol = (name, uri, start, end, col) => ({
    name, kind: 15, location: { uri, range: { start: position(start, 0), end: position(end, col) } },
  });
  const first = asUri('test.md');
  const disk = asUri('unopened.md');
  const second = URI.file(join(secondRoot, 'unopened.md')).toString();
  const expected = [
    rootSymbol('# Scope Alpha', first, 0, 13, 16),
    rootSymbol('# Scope Notes', asUri('notes.md'), 0, 1, 0),
    rootSymbol('# Scope Disk', disk, 0, 3, 0),
    rootSymbol('## Scope 🌟', disk, 2, 3, 0),
    rootSymbol('# Scope Second', second, 0, 1, 0),
  ];
  const byName = (a, b) => a.name.localeCompare(b.name);
  for (const query of ['Scope', 'scope', 'SCP']) {
    assert.deepEqual((await search(query)).sort(byName), [...expected].sort(byName));
  }
  assert.deepEqual(await search('NoSuchHeading'), []);
  const change = async text => {
    const doc = opened.get(first);
    doc.text = text;
    doc.version++;
    await notify('textDocument/didChange', {
      textDocument: { uri: first, version: doc.version }, contentChanges: [{ text }],
    });
  };
  await change('🌟\r\n\r\n# Scope Draft\r\n\r\n## Topic');
  expected[0] = rootSymbol('# Scope Draft', first, 2, 4, 8);
  assert.deepEqual((await search('Scope')).sort(byName), [...expected].sort(byName));
  assert.deepEqual(await search('Alpha'), []);
  await change(Array.from({ length: 2001 }, (_, index) => '# LimitCase ' + index).join('\n'));
  const capped = await search('LimitCase');
  assert.equal(capped.length, reference ? 2001 : 2000);
  assert.deepEqual(capped.map(symbol => symbol.name), Array.from({ length: capped.length }, (_, i) => '# LimitCase ' + i));
  for (const [folder, text] of filesOnDisk) assert.equal(readFileSync(join(folder, 'unopened.md'), 'utf8'), text);
}

async function probe(kind, reference, scenario = 'baseline') {
  const scriptsEnabled = scenario !== 'scripts-off' && scenario !== 'selection-no-js';
  const staticHighlights = scenario === 'static-highlights';
  const hierarchical = scenario === 'hierarchical-symbols';
  const limited = scenario === 'limited-folding';
  const [adapter, first, ...other] = services[kind];
  const upstream = kind === 'markdown' ? 'node_modules/vscode-markdown-languageserver/dist/node/workerMain.js'
    : 'server/out/node/' + kind + 'ServerMain.js';
  const command = reference ? [resolve(ref, 'extensions', kind + '-language-features', upstream), '--stdio']
    : [resolve('scripts/html-language-server/' + adapter + '.mjs')];
  const root = mkdtempSync(join(tmpdir(), 'p08-behavior-'));
  const secondRoot = scenario === 'workspace-symbols' ? mkdtempSync(join(tmpdir(), 'p08-second-')) : null;
  if (secondRoot && !reference) command.push(JSON.stringify([secondRoot]));
  // The Markdown worker looks up opened documents by the exact VS Code URI string.
  const asUri = name => URI.file(join(root, name)).toString();
  const opened = new Map();
  const rootUri = asUri('');
  for (const name of [first, ...other]) {
    const [languageId, text] = files[name];
    writeFileSync(join(root, name), text);
    opened.set(asUri(name), { languageId, text, version: 1, uri: asUri(name) });
  }
  const child = spawn(process.execPath, command, { cwd: root, windowsHide: true, stdio: ['pipe', 'pipe', 'inherit'] });
  const exit = once(child, 'close');
  const timer = setTimeout(() => child.kill(), 30000);
  const rpc = createMessageConnection(child.stdout, child.stdin);
  const closed = new Promise((_, reject) => rpc.onClose(() => reject(Error('Closed: ' + kind))));
  const request = (name, args) => Promise.race([rpc.sendRequest(name, args), closed]);
  const notify = (name, args) => rpc.sendNotification(name, args);
  const registrations = [];
  const published = new Map();
  const issues = [];
  const workspaceFolders = [{ uri: rootUri, name: 'sample' }];
  if (secondRoot) workspaceFolders.push({ uri: URI.file(secondRoot).toString(), name: 'second' });
  rpc.onNotification('textDocument/publishDiagnostics', ({ uri, diagnostics }) => published.set(uri, diagnostics));
  rpc.onRequest('client/registerCapability', ({ registrations: items }) => {
    registrations.push(...items.map(item => '+' + item.method));
  });
  rpc.onRequest('client/unregisterCapability', params => {
    registrations.push(...params.unregisterations.map(item => '-' + item.method));
  });
  rpc.onRequest('workspace/diagnostic/refresh', () => null);
  rpc.onRequest('workspace/workspaceFolders', () => workspaceFolders);
  // The reference Markdown server delegates parsing and file access to the extension.
  // Serve only the synthetic open files. No request can read arbitrary host paths.
  rpc.onRequest('markdown/parse', e => md.parse(e.text ?? opened.get(e.uri).text, {}));
  rpc.onRequest('markdown/findMarkdownFilesInWorkspace', () => [...opened.keys()]);
  rpc.onRequest('markdown/fs/readFile', ({ uri }) => [...Buffer.from(opened.get(uri).text)]);
  rpc.onRequest('markdown/fs/readDirectory', () => [...opened.keys()].map(uri => [uri.split('/').pop(), { isDirectory: false }]));
  rpc.onRequest('markdown/fs/stat', ({ uri }) => {
    if (uri.replace(/\/$/, '') === rootUri) return { isDirectory: true };
    return opened.has(uri) ? { isDirectory: false } : undefined;
  });
  for (const method of ['create', 'delete']) rpc.onRequest('markdown/fs/watcher/' + method, () => null);
  rpc.onRequest((name) => { issues.push(name); return null; });
  rpc.listen();
  const shutdown = async () => {
    await request('shutdown');
    await notify('exit');
    const [code] = await exit;
    assert.equal(code, 0);
    assert.deepEqual(issues, []);
  };
  try {
    const { capabilities } = await request('initialize', {
      processId: process.pid, rootUri, workspaceFolders,
      initializationOptions: scriptsEnabled ? profile.initializationOptions : {
        ...profile.initializationOptions, embeddedLanguages: { javascript: false, css: true },
      },
      capabilities: {
        ...profile.client,
        textDocument: {
          ...profile.client.textDocument,
          ...(staticHighlights ? { documentHighlight: { dynamicRegistration: false } } : {}),
          ...(hierarchical ? { documentSymbol: { hierarchicalDocumentSymbolSupport: true } } : {}),
          ...(limited ? { foldingRange: { rangeLimit: 1, lineFoldingOnly: true } } : {}),
        },
      },
    });
    await notify('initialized', {});
    const changes = current.results[kind];
    const expected = [...changes.shared, ...(reference ? changes.upstreamOnly : changes.alulaOnly)];
    if (staticHighlights) expected.push('documentHighlightProvider');
    assert.deepEqual(Object.keys(capabilities).filter(k => k.endsWith('Provider') && capabilities[k] != null
      && capabilities[k] !== false).sort(), expected.sort());
    for (const textDocument of opened.values()) await notify('textDocument/didOpen', { textDocument });
    if (kind === 'html') assert.deepEqual(capabilities.signatureHelpProvider, { triggerCharacters: ['('] });
    if (scenario === 'workspace-symbols') {
      assert.equal(capabilities.workspaceSymbolProvider, true);
      await checkMarkdownSymbols(reference, request, notify, asUri, opened, root, secondRoot);
      for (const name of [first, ...other]) assert.equal(readFileSync(join(root, name), 'utf8'), files[name][1]);
      await shutdown();
      return;
    }
    if (scenario === 'media-hover') {
      assert.equal(capabilities.hoverProvider, true);
      await checkMediaHover(reference, request, notify, asUri, opened, root);
      for (const name of [first, ...other]) assert.equal(readFileSync(join(root, name), 'utf8'), files[name][1]);
      await shutdown();
      return;
    }
    if (scenario === 'organize') {
      assert.equal(capabilities.codeActionProvider.resolveProvider, true);
      assert.ok(capabilities.codeActionProvider.codeActionKinds.includes('source.organizeLinkDefinitions'));
      await checkOrganizeDefinitions(reference, request, notify, asUri, opened);
      for (const name of [first, ...other]) assert.equal(readFileSync(join(root, name), 'utf8'), files[name][1]);
      await shutdown();
      return;
    }
    if (scenario === 'snippets') {
      await checkSnippets(reference, request, notify, asUri, published);
      for (const name of [first, ...other]) assert.equal(readFileSync(join(root, name), 'utf8'), files[name][1]);
      await shutdown();
      return;
    }
    if (scenario === 'json-links') {
      assert.deepEqual(capabilities.colorProvider, {});
      assert.deepEqual(capabilities.documentLinkProvider, {});
      await checkJsonColorsAndLinks(reference, request, notify, asUri);
      for (const name of [first, ...other]) assert.equal(readFileSync(join(root, name), 'utf8'), files[name][1]);
      await shutdown();
      return;
    }
    if (scenario === 'style-rename') {
      await checkStyleRename(reference, request, notify, asUri);
      for (const name of [first, ...other]) assert.equal(readFileSync(join(root, name), 'utf8'), files[name][1]);
      await shutdown();
      return;
    }
    if (scenario === 'quickfix') {
      assert.deepEqual(capabilities.codeActionProvider, { codeActionKinds: ['quickfix'] });
      await checkStylesheetFixes(reference, request, notify, asUri, published);
      for (const name of [first, ...other]) assert.equal(readFileSync(join(root, name), 'utf8'), files[name][1]);
      await shutdown();
      return;
    }
    if (scenario === 'selection' || scenario === 'selection-no-js') {
      assert.equal(capabilities.selectionRangeProvider, true);
      const samples = await checkSelectionRanges(kind, request, notify, asUri, opened, rpc, scriptsEnabled);
      assert.equal(readFileSync(join(root, first), 'utf8'), files[first][1]);
      await shutdown();
      return samples;
    }
    if (scenario === 'folding' || limited) {
      assert.equal(capabilities.foldingRangeProvider, true);
      const samples = await checkFoldingRanges(kind, request, notify, asUri, opened, rpc, limited);
      for (const name of [first, ...other]) assert.equal(readFileSync(join(root, name), 'utf8'), files[name][1]);
      await shutdown();
      return samples;
    }
    if (scenario === 'symbols' || hierarchical) {
      assert.equal(capabilities.documentSymbolProvider, true);
      const samples = await checkDocumentSymbols(kind, request, notify, asUri, rpc);
      assert.equal(readFileSync(join(root, first), 'utf8'), files[first][1]);
      await shutdown();
      return samples;
    }
    if (scenario === 'highlights' || staticHighlights) {
      await checkDocumentHighlights(kind, reference, request, notify, asUri, registrations, !staticHighlights, rpc);
      assert.equal(readFileSync(join(root, first), 'utf8'), files[first][1]);
      await shutdown();
      return;
    }
    if (!scriptsEnabled) {
      await checkEmbeddedScript(request, notify, opened.get(asUri(first)), false);
      const symbols = await request('textDocument/documentSymbol', { textDocument: { uri: asUri(first) } });
      assert.deepEqual(symbols.map(symbol => symbol.name), ['.a', 'section', 'script', 'style']);
      assert.deepEqual(await request('textDocument/documentHighlight', {
        textDocument: { uri: asUri(first) }, position: position(3, 17),
      }), []);
    }
    if (scenario === 'rename' || !scriptsEnabled) {
      assert.equal(capabilities.renameProvider, true);
      await checkHtmlRename(request, notify, rpc, asUri, scriptsEnabled);
      assert.equal(readFileSync(join(root, first), 'utf8'), files[first][1]);
      await shutdown();
      return;
    }
    const settings = (enabled = true) => {
      if (reference) return {
        html: { validate: { styles: true, scripts: true } }, css: { validate: true },
        json: { validate: { enable: true }, schemas }, markdown: mdOptions(enabled),
      };
      return { uri: asUri(first), html: { validate: { styles: true, scripts: true } },
        stylesheet: { validate: true }, json: { validate: true, schemas },
        markdown: { 'validate.enabled': enabled, 'suggest.paths.enabled': enabled } };
    };
    const configure = enabled => notify('workspace/didChangeConfiguration', { settings: settings(enabled) });
    const results = {};
    const ask = async (key, method, params = {}, name = first) => {
      let value;
      try {
        value = await request(method, method === 'workspace/symbol'
          ? params : { textDocument: { uri: asUri(name) }, ...params });
      } catch (err) {
        if (err.code !== -32601) throw err;
        results[key] = 'methodNotFound';
        return [];
      }
      const items = value?.items ?? value;
      if (Array.isArray(items)) {
        results[key] = items.length;
      } else if (items?.changes || items?.documentChanges) {
        results[key] = items.changes ? Object.values(items.changes).flat().length :
          items.documentChanges.flatMap(doc => doc.edits ?? []).length;
      } else if (items?.signatures) {
        results[key] = items.signatures.length;
      } else {
        results[key] = items == null ? 0 : 1;
      }
      if (items?.signatures) results.signatures = items.signatures.map(s => s.label);
      if (key === 'completion') results.labels = items.map(i => i.label).sort();
      if (key === 'hbsLinked') results.hbsRanges = items?.ranges?.map(span);
      if (key === 'workspaceSymbol') results.symbols = items.map(item => item.name).sort();
      if (key === 'snippetsValidation') results.snippetMarkers = items.map(diagnostic);
      if (['references', 'definition'].includes(key)) {
        results[key + 'Targets'] = items.map(i => i.uri.split('/').pop() + ':' + span(i.range)).sort();
      }
      return items ?? [];
    };
    const doc = (key, args, name) => ask(key, 'textDocument/' + key, args, name);
    if (kind === 'markdown') {
      await configure(false);
      await ask('validateOff', 'textDocument/diagnostic');
    }
    await configure(true);
    const diagnostics = await doc('diagnostic');
    if (reference) results.markers = diagnostics.map(diagnostic).sort();
    await doc('foldingRange');
    const selection = kind === 'json' ? position(1, 16) : position(0, 2);
    await doc('selectionRange', { positions: [selection] });
    if (kind !== 'markdown') await doc('documentSymbol');
    if (kind === 'html') {
      for (const key of ['definition', 'references', 'signatureHelp']) {
        await doc(key, { position: position(3, key === 'signatureHelp' ? 20 : 17),
          ...(key === 'references' ? { context: { includeDeclaration: true } } : {}) });
      }
      await doc('documentHighlight', { position: selection });
      await doc('rename', { position: selection, newName: 'article' });
      await ask('hbsLinked', 'textDocument/linkedEditingRange', { position: selection }, 'test.hbs');
      await ask('hbsDiagnostic', 'textDocument/diagnostic', {}, 'test.hbs');
    }
    if (kind === 'css') {
      await doc('documentHighlight', { position: selection });
      const active = reference ? diagnostics : await pushedMarkers(published, asUri(first), 1);
      const actions = await doc('codeAction', { range: range(1, 2, 6), context: { diagnostics: active, only: ['quickfix'] } });
      if (actions.length) results.fixes = actions.map(a => a.title);
      await ask('withoutMarker', 'textDocument/codeAction', { range: range(1, 2, 6), context: { diagnostics: [] } });
      for (const name of other) {
        const markers = await ask(name + ':diagnostic', 'textDocument/diagnostic', {}, name);
        await ask(name + ':codeAction', 'textDocument/codeAction', {
          range: range(1, 2, 6), context: {
            diagnostics: reference ? markers : await pushedMarkers(published, asUri(name), 1), only: ['quickfix'],
          },
        }, name);
      }
    }
    if (kind === 'json') {
      await ask('jsoncColor', 'textDocument/documentColor', {}, 'palette.jsonc');
      await ask('jsoncLink', 'textDocument/documentLink', {}, 'palette.jsonc');
      await doc('documentColor');
      await doc('documentLink');
      await doc('definition', { position: position(0, 35) }, 'package.json');
      await doc('references', { position: position(0, 3), context: { includeDeclaration: false } }, 'package.nls.json');
      await ask('ordinary', 'textDocument/definition', { position: selection });
      await ask('snippetsValidation', 'textDocument/diagnostic', {}, 'sample.code-snippets');
      await ask('snippets', 'textDocument/documentSymbol', {}, 'sample.code-snippets');
      await ask('snippetsFormat', 'textDocument/formatting',
        { options: { tabSize: 2, insertSpaces: true } }, 'sample.code-snippets');
    }
    if (kind === 'markdown') {
      await doc('hover', { position: position(2, 12) });
      await ask('textHover', 'textDocument/hover', { position: position(10, 8) });
      await ask('workspaceSymbol', 'workspace/symbol', { query: 'Scope' });
      const actions = await doc('codeAction', { range: range(0, 0, 0), context: { diagnostics: [], only: ['source'] } });
      if (actions.length) {
        results.kinds = actions.map(a => a.kind);
        const action = await request('codeAction/resolve', actions[0]);
        results.organizeEdits = Object.values(action.edit?.changes ?? {}).flat().length
          + (action.edit?.documentChanges ?? []).flatMap(d => d.edits ?? []).length;
      }
      for (const lang of extensions) {
        await ask(lang, 'textDocument/documentLink', {}, lang + '.md');
      }
      await doc('completion', { position: position(13, 7), context: { triggerKind: 1 } });
    }
    if (!reference) {
      const targets = ['html', 'css'].includes(kind) ? [first, ...other] : [first];
      // An initial empty push can precede the configuration change.
      const ready = name => published.has(asUri(name)) &&
        (name === 'test.hbs' || published.get(asUri(name)).length > 0);
      for (let i = 0; i < 120 && !targets.every(ready); i++) await delay(25);
      for (const name of targets) {
        assert.ok(ready(name), 'No push for ' + name);
        results['push:' + name] = published.get(asUri(name)).map(diagnostic).sort();
      }
    }
    if (kind === 'markdown') {
      await configure(false);
      await ask('completionOff', 'textDocument/completion', { position: position(13, 7), context: { triggerKind: 1 } });
    }
    if (kind === 'html' && mode) await checkEmbeddedScript(request, notify, opened.get(asUri(first)), true);
    await shutdown();
    results.registration = registrations.sort();
    return results;
  } finally {
    clearTimeout(timer);
    rpc.dispose();
    if (child.exitCode == null && child.signalCode == null) child.kill();
    await exit.finally(() => {
      if (secondRoot) rmSync(secondRoot, { recursive: true, force: true });
      rmSync(root, { recursive: true, force: true });
    });
  }
}

if (mode === '--check' || mode === '--workspace-symbols') {
  await probe('markdown', true, 'workspace-symbols');
  await probe('markdown', false, 'workspace-symbols');
  console.log('P08 Markdown headings match across two roots, with the Alula result limit of 2000.');
  if (mode === '--workspace-symbols') process.exit(0);
}

if (mode === '--check' || mode === '--media-hover') {
  await probe('markdown', true, 'media-hover');
  await probe('markdown', false, 'media-hover');
  console.log('P08 Markdown image and video descriptions match without fetching the local HTTP resource.');
  if (mode === '--media-hover') process.exit(0);
}

if (mode === '--check' || mode === '--organize') {
  await probe('markdown', true, 'organize');
  await probe('markdown', false, 'organize');
  console.log('P08 Markdown organize actions match for unused, missing and already organized definitions.');
  if (mode === '--organize') process.exit(0);
}

if (mode === '--check' || mode === '--snippets') {
  await probe('json', true, 'snippets');
  await probe('json', false, 'snippets');
  console.log('P08 snippet diagnostics and formatting match with and without the pinned snippet schemas.');
  if (mode === '--snippets') process.exit(0);
}

if (mode === '--check' || mode === '--json-links') {
  await probe('json', true, 'json-links');
  await probe('json', false, 'json-links');
  console.log('P08 schema colors, presentations and internal links match for JSON and JSONC.');
  if (mode === '--json-links') process.exit(0);
}

if (mode === '--check' || mode === '--style-rename') {
  await probe('css', true, 'style-rename');
  await probe('css', false, 'style-rename');
  console.log('CSS and LESS collisions introduce a third occurrence. Only safe names are applied locally.');
  if (mode === '--style-rename') process.exit(0);
}

if (mode === '--check' || mode === '--quickfix') {
  await probe('css', true, 'quickfix');
  await probe('css', false, 'quickfix');
  console.log('P08 CSS, SCSS and LESS quick fixes match for active, missing, disabled and stale diagnostics.');
  if (mode === '--quickfix') process.exit(0);
}

if (mode === '--check' || mode === '--selection') {
  for (const kind of Object.keys(services)) {
    for (const scenario of kind === 'html' ? ['selection', 'selection-no-js'] : ['selection']) {
      const upstream = await probe(kind, true, scenario);
      const alula = await probe(kind, false, scenario);
      assert.deepEqual(alula, upstream);
    }
  }
  console.log('P08 selection chains match for all four services, including multiple cursors and UTF-16 edits.');
  if (mode === '--selection') process.exit(0);
}

if (mode === '--check' || mode === '--folding') {
  for (const kind of Object.keys(services)) {
    for (const scenario of ['folding', 'limited-folding']) {
      const upstream = await probe(kind, true, scenario);
      const alula = await probe(kind, false, scenario);
      assert.deepEqual(alula, upstream);
    }
  }
  console.log('P08 folding ranges match for all four services, including edits, markers and limits.');
  if (mode === '--folding') process.exit(0);
}

if (mode === '--check' || mode === '--symbols') {
  for (const kind of ['html', 'css', 'json']) {
    for (const scenario of ['symbols', 'hierarchical-symbols']) {
      const upstream = await probe(kind, true, scenario);
      const alula = await probe(kind, false, scenario);
      assert.deepEqual(alula, upstream);
    }
  }
  console.log('P08 document symbols match for both client profiles, including edits and limits.');
  if (mode === '--symbols') process.exit(0);
}

if (mode === '--check' || mode === '--highlights') {
  for (const kind of ['html', 'css', 'markdown']) {
    await probe(kind, true, 'highlights');
    await probe(kind, false, 'highlights');
  }
  await probe('markdown', false, 'static-highlights');
  console.log('P08 document highlights match in HTML, CSS, SCSS, LESS and Markdown.');
  if (mode === '--highlights') process.exit(0);
}

const report = { sourceRef: revision, results: {} };
for (const kind of mode === '--html' ? ['html'] : Object.keys(services)) {
  const upstream = await probe(kind, true);
  const alula = await probe(kind, false);
  if (kind === 'html' && mode) {
    await probe(kind, true, 'rename');
    await probe(kind, false, 'rename');
    await probe(kind, true, 'scripts-off');
    await probe(kind, false, 'scripts-off');
    console.log('P08 HTML rename edits and cancellation match across embedded modes.');
  }
  // The original 30 differences must remain covered after each promotion.
  const changes = profile.results[kind];
  for (const provider of [...changes.upstreamOnly, ...changes.alulaOnly]) {
    const key = provider === 'colorProvider' ? 'documentColor' : provider.replace(/Provider$/, '');
    assert.ok(Object.hasOwn(upstream, key) && Object.hasOwn(alula, key), 'Untested: ' + provider);
  }
  report.results[kind] = { upstream, alula };
}
if (mode) {
  const snapshot = repairedBehavior(JSON.parse(readFileSync(base + 'p08-provider-behavior.json', 'utf8')));
  if (mode === '--html') snapshot.results = { html: snapshot.results.html };
  assert.deepStrictEqual(report, snapshot);
  console.log('P08 provider behavior matches the baseline with verified repairs: ' + Object.keys(report.results).join(', '));
} else {
  console.log(JSON.stringify(report, null, 2));
}
