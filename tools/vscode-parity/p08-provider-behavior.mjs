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

const [, , ref, mode] = process.argv;
if (!ref || (mode && mode !== '--check') || process.argv.length > 4) {
  throw Error('Usage: node tools/vscode-parity/p08-provider-behavior.mjs <built-Code-OSS> [--check]');
}
const base = 'docs/diagnostics/2026-12-12-p08/';
const require = createRequire(resolve('scripts/html-language-server/package.json'));
const { createMessageConnection } = require('vscode-jsonrpc/node');
const { URI } = require('vscode-uri');
const md = new (require('markdown-it'))({ html: true });
const profile = require(resolve(base, 'p08-provider-capabilities.json'));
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

async function probe(kind, reference) {
  const [adapter, first, ...other] = services[kind];
  const upstream = kind === 'markdown' ? 'node_modules/vscode-markdown-languageserver/dist/node/workerMain.js'
    : 'server/out/node/' + kind + 'ServerMain.js';
  const command = reference ? [resolve(ref, 'extensions', kind + '-language-features', upstream), '--stdio']
    : [resolve('scripts/html-language-server/' + adapter + '.mjs')];
  const root = mkdtempSync(join(tmpdir(), 'p08-behavior-'));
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
  try {
    const { capabilities } = await request('initialize', {
      processId: process.pid, rootUri, workspaceFolders,
      initializationOptions: profile.initializationOptions, capabilities: profile.client,
    });
    await notify('initialized', {});
    const changes = profile.results[kind];
    const expected = [...changes.shared, ...(reference ? changes.upstreamOnly : changes.alulaOnly)];
    assert.deepEqual(Object.keys(capabilities).filter(k => k.endsWith('Provider') && capabilities[k] != null
      && capabilities[k] !== false).sort(), expected.sort());
    for (const textDocument of opened.values()) await notify('textDocument/didOpen', { textDocument });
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
      const actions = await doc('codeAction', { range: range(1, 2, 6), context: { diagnostics, only: ['quickfix'] } });
      if (actions.length) results.fixes = actions.map(a => a.title);
      await ask('withoutMarker', 'textDocument/codeAction', { range: range(1, 2, 6), context: { diagnostics: [] } });
      for (const name of other) {
        const markers = await ask(name + ':diagnostic', 'textDocument/diagnostic', {}, name);
        await ask(name + ':codeAction', 'textDocument/codeAction', {
          range: range(1, 2, 6), context: { diagnostics: markers, only: ['quickfix'] },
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
    await request('shutdown');
    await notify('exit');
    const [code] = await exit;
    assert.equal(code, 0);
    assert.deepEqual(issues, []);
    results.registration = registrations.sort();
    return results;
  } finally {
    clearTimeout(timer);
    rpc.dispose();
    if (child.exitCode == null && child.signalCode == null) child.kill();
    await exit.finally(() => rmSync(root, { recursive: true, force: true }));
  }
}

const report = { sourceRef: revision, results: {} };
for (const kind of Object.keys(services)) {
  const upstream = await probe(kind, true);
  const alula = await probe(kind, false);
  const changes = profile.results[kind];
  for (const provider of [...changes.upstreamOnly, ...changes.alulaOnly]) {
    const key = provider === 'colorProvider' ? 'documentColor' : provider.replace(/Provider$/, '');
    assert.ok(Object.hasOwn(upstream, key) && Object.hasOwn(alula, key), 'Untested: ' + provider);
  }
  report.results[kind] = { upstream, alula };
}
if (mode === '--check') {
  assert.deepStrictEqual(report, JSON.parse(readFileSync(base + 'p08-provider-behavior.json', 'utf8')));
  console.log('P08 provider behavior matches the recorded results.');
} else {
  console.log(JSON.stringify(report, null, 2));
}
