import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { mkdir, mkdtemp, rm, symlink, writeFile } from 'node:fs/promises';
import { once } from 'node:events';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { fileURLToPath } from 'node:url';
import {
  CancellationTokenSource, createMessageConnection, StreamMessageReader, StreamMessageWriter,
} from 'vscode-languageserver/node';
import { executeEmmet } from './emmet_engine.mjs';

async function at(sourceWithCaret, language, mode = 'expand', settings = {}) {
  const offset = sourceWithCaret.indexOf('|');
  assert.notEqual(offset, -1);
  const source = sourceWithCaret.slice(0, offset) + sourceWithCaret.slice(offset + 1);
  return executeEmmet({
    mode, source, language, settings,
    selections: [{ start: offset, end: offset }],
  });
}

test('expands markup, React, stylesheets and mapped language identifiers', async () => {
  const html = await at('\ufeff<!-- 😀 -->\r\nul>li*2|', 'html');
  assert.deepEqual(html, [{
    start: 14, end: 21, template: '<ul>\n\t<li>${1}</li>\n\t<li>${0}</li>\n</ul>',
  }]);
  const jsx = await at('img|', 'typescriptreact');
  assert.match(jsx[0].template, /^<img [^>]+ \/>/);
  const css = await at('.box { m10|\n}', 'css');
  assert.equal(css[0].template, 'margin: 10px;');
  const mapped = await at('nav>ul|', 'plaintext', 'expand', {
    includeLanguages: { plaintext: 'html' },
  });
  assert.match(mapped[0].template, /^<nav>/);
  assert.deepEqual(await at('nav>ul|', 'plaintext'), []);
  assert.deepEqual(await at('div>p|', 'html', 'expand', { excludeLanguages: ['html'] }), []);
});

test('lists native snippet candidates and suppresses unsupported locations', async () => {
  const candidates = await at('ul>li|', 'html', 'complete');
  assert(candidates.some(item => item.label === 'ul>li' &&
    item.textEdit.newText.includes('${')));
  assert.deepEqual(await at('ul>li|', 'html', 'complete', {
    showExpandedAbbreviation: 'never',
  }), []);
  assert.deepEqual(await at('div|', 'plaintext', 'complete', {
    includeLanguages: { plaintext: 'html' },
    showExpandedAbbreviation: 'inMarkupAndStylesheetFilesOnly',
  }), []);
  assert.deepEqual(await at('<div class="ul>li|"></div>', 'html', 'complete'), []);
  assert.deepEqual(await at('/* m10| */', 'css', 'complete'), []);
  assert.deepEqual(await at('ul>>|', 'html'), []);
});

test('expands independent UTF-16 ranges and preserves profile and snippet variables', async () => {
  const result = await executeEmmet({
    mode: 'expand', source: 'div\r\nimg', language: 'html', settings: {
      syntaxProfiles: { html: { selfClosingStyle: 'xml' } },
    },
    selections: [{ start: 3, end: 3 }, { start: 8, end: 8 }],
  });
  assert.deepEqual(result.map(({ start, end }) => [start, end]), [[0, 3], [5, 8]]);
  assert.match(result[1].template, /\/>$/);
  const folder = await mkdtemp(join(tmpdir(), 'alula-emmet-'));
  try {
    await writeFile(join(folder, 'snippets.json'), JSON.stringify({
      html: { snippets: { greeting: '<p>Hello</p>' } },
    }));
    const custom = await at('greeting|', 'html', 'expand', { extensionsPath: [folder] });
    assert.equal(custom[0].template, '<p>Hello</p>');
    const expanded = await at('!|', 'html', 'expand', { variables: { lang: 'zh-CN' } });
    assert.match(expanded[0].template, /lang="zh-CN"/);
    const reset = await at('greeting|', 'html');
    assert.doesNotMatch(reset[0].template, /Hello/);
  } finally {
    await rm(folder, { recursive: true });
  }
});


test('preserves the same CSS range in partial and full parsing', async () => {
  const input = '.before { color: red; }\n'.repeat(1001) + '.active { m10|\n}\n';
  const full = await at(input, 'css', 'expand', { optimizeStylesheetParsing: false });
  const partial = await at(input, 'css', 'expand', { optimizeStylesheetParsing: true });
  assert.equal(full[0].template, 'margin: 10px;');
  assert.deepEqual(partial, full);
});

test('filters JavaScript member lookalikes from suggestions', async () => {
  const settings = { includeLanguages: { javascript: 'javascriptreact' }, showExpandedAbbreviation: 'always' };
  assert.deepEqual(await at('const value = 1;\nvalue.length|', 'javascript', 'complete', settings), []);
  const expanded = await at('const value = 1;\nul>li|', 'javascript', 'complete', settings);
  assert(expanded.some(item => item.label === 'ul>li'));
});

async function transform(mode, source, selections, input, language = 'html', settings = {}) {
  const edits = await executeEmmet({ mode, source, selections, input, language, settings });
  let result = source;
  let limit = source.length;
  for (const row of edits.toReversed()) {
    assert(row.start >= 0 && row.start <= row.end && row.end <= limit);
    result = result.slice(0, row.start) + (row.text ?? row.template) + result.slice(row.end);
    limit = row.start;
  }
  return result;
}

const caret = start => ({ start, end: start });

test('tags use exact UTF-16 name ranges and deduplicate carets on a pair', async () => {
  const source = '\ufeff👩‍💻\r\n<x-a id="😀"><b>é</b></x-a>';
  const selections = [caret(source.indexOf('x-a')), caret(source.lastIndexOf('x-a'))];
  const rows = await executeEmmet({ source, selections, language: 'html', mode: 'updateTag', input: 'section' });
  assert.deepEqual(rows, selections.map(({ start }) => ({ start, end: start + 3, text: 'section' })));
  assert.equal(await transform('updateTag', source, selections, 'section'), source.replaceAll('x-a', 'section'));
  assert.equal(await transform('updateTag', source, selections, 'a>'), source);
  assert.equal(await transform('removeTag', source, selections), '\ufeff👩‍💻\r\n<b>é</b>');
});

test('removing a wrapper drops exterior blank lines and one level of indentation', async () => {
  const source = '  <ul>\r\n\r\n    <li>😀</li>\r\n    <li>2</li>\r\n\r\n  </ul>';
  assert.equal(await transform('removeTag', source, [caret(4)]), '  <li>😀</li>\r\n  <li>2</li>');
  assert.equal(await transform('removeTag', '<pre>  </pre>', [caret(1)]), '  ');
  assert.equal(await transform('removeTag', '<p>  </p>', [caret(1)]), '');
});

test('join discards contents, split keeps attributes and merge stays in range', async () => {
  assert.equal(await transform('splitJoinTag', '<a>old</a> <b id="hi" />', [caret(1), caret(13)]),
    '<a/> <b id="hi"></b>');
  assert.equal(await transform('splitJoinTag', '<Box></Box>', [caret(1)], null, 'typescriptreact'), '<Box />');
  assert.equal(await transform('mergeLines', '<a>\n  1\n</a>!\n<b>\n2\n</b>', [caret(1), caret(15)]),
    '<a>1</a>!\n<b>2</b>');
});

test('wrap respects overlapping ranges, filters, mappings, indentation and invalid input', async () => {
  const source = '  one\n  two\n';
  const selections = [{ start: 0, end: source.length }, caret(3)];
  assert.equal(await transform('wrapWithAbbreviation', source, selections, 'ul>li*', 'plaintext', {
    indentation: '  ', includeLanguages: { plaintext: 'html' },
  }), '  <ul>\n    <li>one</li>\n    <li>two</li>\n  </ul>\n');
  for (const input of ['', 'div]', 'ul*10000>li*10000']) {
    assert.equal(await transform('wrapWithAbbreviation', source, selections, input), source);
  }
});

test('toggle comment uses sibling bounds, uncomments descendants and respects CSS spacing', async () => {
  const source = '<div><!-- inner --><p>ok</p></div>';
  const wrapped = await transform('toggleComment', source, [caret(1), caret(23)]);
  assert.equal(wrapped, '<!-- <div>inner<p>ok</p></div> -->');
  assert.equal(await transform('toggleComment', wrapped, [caret(10)]), '<div>inner<p>ok</p></div>');
  const css = '.a { color: red; width: 1px; }';
  const result = await transform('toggleComment', css, [caret(8)], null, 'css', { insertSpace: false });
  assert.equal(result, '.a { /*color: red;*/ width: 1px; }');
  assert.equal(await transform('toggleComment', result, [caret(8)], null, 'css'), css);
  const style = '<style>' + css + '</style>';
  assert.equal(await transform('toggleComment', style, [caret(15)]),
    '<style>.a { /* color: red; */ width: 1px; }</style>');
});

test('no changes in scripts, malformed tags, mixed regions or excluded languages', async () => {
  const source = '<p>one</p><script>let a = "<p>";</script><p>two</p>';
  const across = [{ start: 1, end: source.lastIndexOf('two') }];
  for (const mode of ['updateTag', 'removeTag', 'wrapWithAbbreviation', 'splitJoinTag', 'mergeLines', 'toggleComment']) {
    assert.equal(await transform(mode, source, across, 'div'), source);
    assert.equal(await transform(mode, source, [caret(22)], 'div'), source);
    assert.equal(await transform(mode, '<broken', [caret(1)], 'div'), '<broken');
    assert.equal(await transform(mode, '<x>', [caret(1)], 'div'), '<x>');
    assert.equal(await transform(mode, source, [caret(1)], 'div', 'html', { excludeLanguages: ['html'] }), source);
  }
  const template = '<script type="text/template"><i>x</i></script>';
  assert.equal(await transform('updateTag', template, [caret(31)], 'b'),
    '<script type="text/template"><b>x</b></script>');
});

test('matching tags preserves position in UTF-16 and skips text and empty elements', async () => {
  const source = '\ufeff😀\r\n<div><div>nested</div><br/></div>';
  const open = source.lastIndexOf('<div>') + 1;
  const close = source.indexOf('</div>') + 2;
  const match = selections => executeEmmet({ source, selections, language: 'html', mode: 'matchTag' });
  const targets = await match([caret(open), caret(close), caret(source.indexOf('br')), caret(source.indexOf('sted'))]);
  assert.deepEqual(targets.map(r => [r.start, r.end]), [[close, close], [open, open]]);
  assert.equal((await match([caret(source.length)]))[0].start, source.indexOf('<div>') + 1);
  assert.deepEqual(await match([caret(0)]), []);
  const template = '<script type="text/template"><a>link</a></script>';
  const [inner] = await executeEmmet({ source: template, language: 'html', mode: 'matchTag',
    selections: [caret(template.indexOf('<a>') + 1)] });
  assert.equal(inner.start, template.indexOf('</a>') + 2);
});

test('balance from the closing tag is directed and empty nodes stop at their outer range', async () => {
  const source = '<a> <a>é</a> <br/> </a>';
  const selections = [caret(source.indexOf('</a>') + 2), caret(source.indexOf('br'))];
  const [pair, empty] = await executeEmmet({ source, selections, mode: 'balanceOut', language: 'html' });
  assert.equal(pair.reversed, true);
  assert.equal(source.slice(pair.start, pair.end), '<a>é</a>');
  assert.equal(source.slice(empty.start, empty.end), '<br/>');
  const [unchanged] = await executeEmmet({ source, selections: [empty], mode: 'balanceIn', language: 'html' });
  assert.deepEqual(unchanged, empty);
});

test('edit points start at the anchor and stay at the limit across CRLF', async () => {
  const source = '<p id=""></p>\r\n  \r\nend';
  const next = async range => (await executeEmmet({ mode: 'nextEditPoint', language: 'html',
    source, selections: [range] }))[0];
  const first = await next(caret(0));
  assert.equal(first.start, source.indexOf('""') + 1);
  const second = await next({ start: 0, end: first.start, reversed: true });
  assert.equal(second.start, source.indexOf('><') + 1);
  const third = await next(second);
  assert.equal(third.start, source.lastIndexOf('\r'));
  assert.deepEqual(await next(third), third);
});

test('item traversal visits full values and individual words in both directions', async () => {
  for (const [source, language, words] of [
    ['<p class="a b">hi</p>', 'html', ['p', 'class="a b"', 'a b', 'a', 'b']],
    ['.x { margin: 1px 2px; }', 'css', ['.x', 'margin: 1px 2px;', '1px 2px', '1px', '2px']],
  ]) {
    for (const forward of [true, false]) {
      let selection = caret(forward ? 1 : source.length - 1);
      for (const word of forward ? words : words.toReversed()) {
        [selection] = await executeEmmet({
          language, source, selections: [selection], mode: forward ? 'selectNextItem' : 'selectPrevItem',
        });
        assert.equal(source.slice(selection.start, selection.end), word);
      }
    }
  }
});

test('evaluate math uses explicit selections or the expression ending at the caret', async () => {
  const mode = 'evaluateMathExpression';
  for (const [source, start, end, expected] of [
    ['1 + 2', 0, 5, '3'], ['test1 + 2test', 4, 9, 'test3test'],
    ['test3 1+2', 6, 9, 'test3 3'], ['1 + 2', 5, 5, '3'],
    ['1 + 2', 1, 1, '1 + 2'], ['test1 + 3test', 9, 9, 'test4test'],
    ['1+abc', 0, 5, '1+abc'],
  ]) {
    assert.equal(await transform(mode, source, [{ start, end }], null, 'plaintext'), expected);
  }
  const source = '\ufeff😀\r\nx: -1.5*3px; y: 5+6em';
  assert.equal(await transform(mode, source, [
    caret(source.indexOf('px')), { start: source.indexOf('5+'), end: source.indexOf('em'), reversed: true },
  ]), '\ufeff😀\r\nx: -4.5px; y: 11em');
});

test('reflect the active property only within its rule and vendor family', async () => {
  const mode = 'reflectCSSValue';
  const source = '.a{-moz-flex: 1;flex: 2;-webkit-flex: 3;-ms-flex: 4;-o-flex: 5;flex-grow: 6}.b{flex: 7}';
  for (const language of ['css', 'less', 'scss', 'html']) {
    const text = language === 'html' ? '<style>' + source + '</style>' : source;
    const start = text.indexOf('3;');
    assert.equal(await transform(mode, text, [{ start, end: text.length, reversed: true }], null, language),
      text.replace(/flex: [1245]/g, 'flex: 3'));
  }
});

test('update local images respecting quotes, CSS separators, scale and URL bounds', async () => {
  const folder = await mkdtemp(join(tmpdir(), 'image-'));
  const settings = { documentPath: join(folder, 'index.html'), workspaceRoots: [folder], imageWorkspaceTrusted: true };
  const mode = 'updateImageSize';
  try {
    await writeFile(settings.documentPath, '');
    await writeFile(join(folder, 'icon@2x.svg'), '<svg width="37" height="26"></svg>');
    const html = '\ufeff😀\r\n<img src=\'./icon@2x.svg\' width="0" />';
    assert.equal(await transform(mode, html, [caret(7), caret(8)], null, 'html', settings),
      html.replace('width="0"', 'width="18" height=\'13\''));
    for (const language of ['css', 'less', 'scss', 'html']) {
      const css = '.a {\r\n  width: 9em;\r\n  background: url("./icon@2x.svg?v=1")\r\n}';
      const source = language === 'html' ? '<style>' + css + '</style>' : css;
      assert.equal(await transform(mode, source, [caret(source.indexOf('icon'))], null, language, settings),
        source.replace('9em', '18px').replace(')', ');\r\n  height: 13px;'));
      assert.equal(await transform(mode, source, [caret(source.indexOf('background'))], null, language, settings), source);
    }
    for (const url of ['missing.png', 'https://invalid.test/image.jpg', '/icon@2x.svg', 'data:image/png,abc']) {
      assert.deepEqual(await at('<im|g src="' + url + '">', 'html', mode, settings), []);
    }
  } finally {
    await rm(folder, { recursive: true, force: true });
  }
});

test('only the trusted owning root permits local image paths, including absolute paths', async t => {
  const parent = await mkdtemp(join(tmpdir(), 'image-root-'));
  t.after(() => rm(parent, { recursive: true, force: true }));
  const root = join(parent, 'workspace');
  const other = join(parent, 'workspace-other');
  for (const dir of [root, other]) {
    await mkdir(dir);
    await writeFile(join(dir, 'index.html'), '');
    await writeFile(join(dir, 'icon.svg'), '<svg width="16" height="6"/>');
  }
  await symlink(other, join(root, 'link'), 'junction');
  const settings = {
    documentPath: join(root, 'index.html'), workspaceRoots: [root, other], imageWorkspaceTrusted: true,
  };
  const read = (url, extra) => at('<im|g src="' + url + '">', 'html', 'updateImageSize', { ...settings, ...extra });
  const file = join(root, 'icon.svg').replaceAll('\\', '/');
  assert.equal((await read(file))[0].text, ' width="16" height="6"');
  assert.equal((await read('icon.svg'))[0].text, ' width="16" height="6"');
  for (const url of [file, 'icon.svg']) {
    assert.deepEqual(await read(url, { imageWorkspaceTrusted: false }), []);
  }
  assert.deepEqual(await read(file, { workspaceRoots: [] }), []);
  assert.deepEqual(await read(file, { documentPath: join(other, 'index.html') }), []);
  for (const url of [join(other, 'icon.svg'), '../workspace-other/icon.svg', 'link/icon.svg',
    '%2e%2e%2fworkspace-other%2ficon.svg', 'file://' + file, '//localhost/share/icon.svg',
    'icon.svg:secret', 'data:image/png;base64,' + Buffer.alloc(512 * 1024 + 1).toString('base64')]) {
    assert.deepEqual(await read(url), []);
  }
});

test('image GET needs an exact one-command approval, bounds redirects, bytes and cancellation', async t => {
  const root = await mkdtemp(join(tmpdir(), 'image-http-'));
  t.after(() => rm(root, { recursive: true, force: true }));
  const documentPath = join(root, 'index.html');
  await writeFile(documentPath, '');
  const routes = [];
  const svg = '<svg width="32" height="12"/>';
  const server = createServer((request, response) => {
    routes.push(request.url);
    if (request.url === '/redirect') response.writeHead(302, { Location: '/other' });
    if (request.url === '/huge') response.setHeader('Content-Length', 512 * 1024 + 1);
    if (request.url === '/chunks') {
      response.write(svg);
      response.write(Buffer.alloc(512 * 1024));
    }
    if (request.url === '/stall') return;
    response.end(svg);
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  t.after(() => { server.closeAllConnections(); server.close(); });
  const base = 'http://127.0.0.1:' + server.address().port;
  const image = base + '/icon@2x.svg?v=1';
  const run = (url, extra, signal) => executeEmmet({
    mode: 'updateImageSize', source: '<img src="' + url + '">', language: 'html',
    selections: [caret(2), caret(3)],
    settings: { documentPath, workspaceRoots: [root], imageWorkspaceTrusted: true, ...extra },
  }, signal);
  const get = (url, signal) => run(url, { approvedImageUrls: [url] }, signal);
  assert.deepEqual(await run(image, { promptForImageUrls: true }), [{ imageUrl: image }]);
  assert.deepEqual(await run(image), []);
  for (const extra of [{ imageWorkspaceTrusted: false }, { workspaceRoots: [] }, { approvedImageUrls: [base] },
    { approvedImageUrls: [image + '2'] }]) {
    assert.deepEqual(await run(image, { approvedImageUrls: [image], ...extra }), []);
  }
  for (const url of [image.replace('127.0.0.1', 'user@127.0.0.1'), image.replace('127.0.0.1', 'localhost'),
    image.replace('127.0.0.1', '127.1'), image.replace('127.0.0.1', '127.0.0.2')]) {
    assert.deepEqual(await run(url, { promptForImageUrls: true }), []);
    assert.deepEqual(await get(url), []);
  }
  assert.deepEqual(await get(image, AbortSignal.abort()), []);
  assert.deepEqual(routes, []);
  assert.equal((await get(image))[0].text, ' width="16" height="6"');
  for (const path of ['/redirect', '/huge', '/chunks', '/stall']) assert.deepEqual(await get(base + path), []);
  const controller = new AbortController();
  const accepted = once(server, 'request');
  const pending = get(base + '/stall', controller.signal);
  const [, response] = await accepted;
  const closed = once(response, 'close');
  controller.abort();
  assert.deepEqual(await pending, []);
  await closed;
  assert.deepEqual(routes, ['/icon@2x.svg?v=1', '/redirect', '/huge', '/chunks', '/stall', '/stall']);
});

test('Emmet worker aborts a pending image on LSP cancellation and accepts the next request',
  { timeout: 10000 }, async t => {
    const root = await mkdtemp(join(tmpdir(), 'image-worker-'));
    t.after(() => rm(root, { recursive: true, force: true }));
    const documentPath = join(root, 'style.css');
    await writeFile(documentPath, '');
    const server = createServer((request, response) => {
      if (request.url === '/ok') response.end('<svg width="16" height="6"/>');
    });
    server.listen(0, '::1');
    try {
      await once(server, 'listening');
    } catch (error) {
      if (!['EADDRNOTAVAIL', 'EAFNOSUPPORT'].includes(error.code)) throw error;
      server.listen(0, '127.0.0.1');
      await once(server, 'listening');
    }
    t.after(() => { server.closeAllConnections(); server.close(); });
    const address = server.address();
    const base = 'http://' + (address.family === 'IPv6' ? '[::1]' : '127.0.0.1') + ':' + address.port;
    const child = spawn(process.execPath, [fileURLToPath(new URL('./emmet_server.mjs', import.meta.url))],
      { cwd: root, stdio: ['pipe', 'pipe', 'inherit'] });
    const exited = once(child, 'exit');
    const connection = createMessageConnection(
      new StreamMessageReader(child.stdout), new StreamMessageWriter(child.stdin));
    t.after(async () => { child.kill(); await exited; connection.dispose(); });
    connection.listen();
    await connection.sendRequest('initialize', { capabilities: {} });
    await connection.sendNotification('initialized', {});
    const request = (url, token) => connection.sendRequest('alula/emmetAbbreviation', {
      mode: 'updateImageSize', source: '.x{background:url("' + url + '")}', language: 'css',
      selections: [caret(21)],
      settings: { documentPath, workspaceRoots: [root], imageWorkspaceTrusted: true, approvedImageUrls: [url] },
    }, ...(token ? [token] : []));
    const cancellation = new CancellationTokenSource();
    const accepted = once(server, 'request');
    const pending = request(base + '/hold', cancellation.token);
    const [, response] = await accepted;
    const closed = once(response, 'close');
    cancellation.cancel();
    assert.deepEqual(await pending, []);
    await closed;
    cancellation.dispose();
    const edits = await request(base + '/ok');
    assert.equal(edits[0].text, ';width:16px;height:6px;');
  });

test('completion is unique per edit and disabled independently in markup and stylesheets', async () => {
  for (const language of ['html', 'css', 'less', 'scss']) {
    const source = language === 'html' ? 'ul>li|' : '.a { m10| }';
    const items = await at(source, language, 'complete');
    assert.ok(items.length);
    assert.equal(new Set(items.map(row => JSON.stringify([row.label, row.textEdit]))).size, items.length);
    for (const settings of [{ showExpandedAbbreviation: 'never' }, { excludeLanguages: [language] }]) {
      assert.deepEqual(await at(source, language, 'complete', settings), []);
    }
  }
});

test('pinned language providers and Emmet offer complementary edits at the same position', async () => {
  const { TextDocument } = await import('vscode-languageserver-textdocument');
  const { getLanguageService } = await import('vscode-html-languageservice');
  const { getCSSLanguageService, getLESSLanguageService, getSCSSLanguageService } =
    await import('vscode-css-languageservice');
  const providers = {
    html: getLanguageService(), css: getCSSLanguageService(),
    less: getLESSLanguageService(), scss: getSCSSLanguageService(),
  };
  for (const [language, service] of Object.entries(providers)) {
    const html = language === 'html';
    for (const source of html ? ['<di', '<div>di'] : ['.a { m']) {
      const doc = TextDocument.create('file:///example.' + language, language, 1, source);
      const model = html ? service.parseHTMLDocument(doc) : service.parseStylesheet(doc);
      const native = service.doComplete(doc, doc.positionAt(source.length), model).items;
      const emmet = await at(source + '|', language, 'complete');
      assert.equal(native.some(row => row.label === (html ? 'div' : 'margin')), source !== '<div>di');
      assert.equal(emmet.some(row => row.label === (html ? 'div' : 'margin: ;')), source !== '<di');
      assert.deepEqual(await at(source + '|', language, 'complete', { showExpandedAbbreviation: 'never' }), []);
      assert.deepEqual(service.doComplete(doc, doc.positionAt(source.length), model).items.map(row => row.label),
        native.map(row => row.label));
    }
  }
});
