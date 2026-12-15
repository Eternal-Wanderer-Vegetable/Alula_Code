import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdir, mkdtemp, readFile, rm, stat, writeFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import {
  CancellationTokenSource, createMessageConnection, LSPErrorCodes, StreamMessageReader, StreamMessageWriter,
} from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { URI } from 'vscode-uri';

const worker = fileURLToPath(new URL('./markdown_server.mjs', import.meta.url));

test('Markdown rename and pre-move links preserve UTF-16 text, scope, and disk',
  { timeout: 20000 }, async t => {
    const root = await mkdtemp(path.join(os.tmpdir(), 'alula-md-rename-'));
    const fixture = JSON.parse(await readFile(new URL('./fixtures/markdown_link_moves.json', import.meta.url), 'utf8'));
    const source = relative => path.join(root, relative);
    const resource = relative => uri(source(relative));
    let session;
    try {
      for (const [relative, text] of Object.entries(fixture.files)) {
        await mkdir(path.dirname(source(relative)), { recursive: true });
        await writeFile(source(relative), text);
      }
      session = await start(t, root);
      const lsp = session.connection;
      const texts = new Map(Object.entries(fixture.files).map(([name, text]) =>
        [resource(name), text.replace(/^\ufeff/, '')]));
      const guide = resource(fixture.guide);
      const chapter = resource(fixture.chapter);
      const other = resource(fixture.other);
      const originalGuide = texts.get(guide);
      const unsaved = originalGuide + '\r\n[unsaved](./manual/chapters/Target%20%E6%96%87.md#old-heading)\r\n';
      await open(lsp, source(fixture.guide), unsaved);
      await open(lsp, source(fixture.chapter), texts.get(chapter));
      texts.set(guide, unsaved);

      const prepare = (uri, { line, character }) =>
        lsp.sendRequest('textDocument/prepareRename',
          { textDocument: { uri }, position: { line, character } });
      const rename = (uri, { line, character, newName }) =>
        lsp.sendRequest('textDocument/rename',
          { textDocument: { uri }, position: { line, character }, newName });
      const move = (entry, options = {}, token) => {
        const params = {
          files: [{ oldUri: resource(entry.from), newUri: resource(entry.to) }],
          include: ['**/*.{md,png}'], includeDirectories: true, ...options,
        };
        return token
          ? lsp.sendRequest('workspace/willRenameFiles', params, token)
          : lsp.sendRequest('workspace/willRenameFiles', params);
      };
      const apply = edit => Object.fromEntries(edit.documentChanges.map(({ textDocument, edits }) => {
        const original = texts.get(textDocument.uri);
        assert.equal(typeof original, 'string', textDocument.uri);
        return [textDocument.uri,
          TextDocument.applyEdits(TextDocument.create(textDocument.uri, 'markdown', 1, original), edits)];
      }));

      const heading = await prepare(chapter, fixture.heading);
      assert.equal(heading.placeholder, 'Old Heading');
      assert.equal(await prepare(guide, { line: 2, character: 0 }), null);
      const headings = apply(await rename(chapter, fixture.heading));
      assert.match(headings[chapter], /^# Fresh Heading\r\n/);
      assert.equal(headings[guide].match(/#fresh-heading/g).length, 3);
      assert.match(headings[guide], /😀 \[chapter\]/u);
      assert.match(headings[other], /#fresh-heading/);

      const label = await prepare(guide, fixture.label);
      assert.equal(label.placeholder, 'reference label');
      const labels = apply(await rename(guide, fixture.label));
      assert.deepEqual(Object.keys(labels), [guide]);
      assert.match(labels[guide], /\[open\]\[different label\]\r\n\[different label\]:/);
      assert.match(labels[guide], /#old-heading/);

      const images = apply(await move(fixture.imageMove));
      assert.match(images[guide], /!\[scan\]\(<\.\/media\/deep\/New 图\.png>\)/u);
      assert.match(images[other], /!\[scan\]\(<\.\.\/media\/deep\/New 图\.png>\)/u);
      assert.match(images[guide], /\[unsaved\]/);
      assert.deepEqual(await move(fixture.imageMove, { include: ['**/*.md'] }), { documentChanges: [] });

      const directory = apply(await move(fixture.chapterMove));
      assert.match(directory[guide], /<\.\/archive\/deep\/chapters\/Target 文\.md#old-heading>/u);
      assert.match(directory[other], /<\.\.\/archive\/deep\/chapters\/Target 文\.md#old-heading>/u);
      assert.match(directory[chapter], /\(\.\.\/\.\.\/\.\.\/guide\.md#guide\)/);
      assert.deepEqual(await move(fixture.chapterMove, { includeDirectories: false }), { documentChanges: [] });

      const cancel = new CancellationTokenSource();
      const pending = move(fixture.imageMove, {}, cancel.token);
      cancel.cancel();
      await assert.rejects(pending, { code: LSPErrorCodes.RequestCancelled });
      cancel.dispose();
      assert.deepEqual(apply(await move(fixture.imageMove)), images);
      await assert.rejects(move({ ...fixture.imageMove, to: '../Outside.png' }), /outside the workspace/);
      assert.equal(await readFile(source(fixture.guide), 'utf8'), fixture.files[fixture.guide]);
      assert.ok(await stat(source(fixture.imageMove.from)));
      await assert.rejects(stat(source(fixture.imageMove.to)), { code: 'ENOENT' });
    } finally {
      await session?.close();
      await rm(root, { recursive: true, force: true });
    }
  });
const fileReferencesMethod = 'markdown/getReferencesToFileInWorkspace';
const uri = path => URI.file(path).toString();
const definition = (connection, source, line, character) => connection.sendRequest(
  'textDocument/definition', { textDocument: { uri: source }, position: { line, character } });

async function start(t, folder, extraRoots = []) {
  const child = spawn(process.execPath, [worker, JSON.stringify(extraRoots)],
    { cwd: folder, stdio: ['pipe', 'pipe', 'inherit'] });
  const exited = once(child, 'exit');
  const connection = createMessageConnection(
    new StreamMessageReader(child.stdout), new StreamMessageWriter(child.stdin));
  connection.listen();
  async function close() {
    child.kill();
    await exited;
    connection.dispose();
  }
  t.after(close);
  const initialization = await connection.sendRequest('initialize', {
    rootUri: uri(folder), capabilities: { general: { positionEncodings: ['utf-16'] } },
  });
  assert.equal(initialization.capabilities.positionEncoding, 'utf-16');
  assert.equal(initialization.capabilities.experimental.markdownFileReferences, true);
  await connection.sendNotification('initialized', {});
  return { connection, exited, close };
}

function open(connection, path, text) {
  return connection.sendNotification('textDocument/didOpen', {
    textDocument: { uri: uri(path), languageId: 'markdown', version: 1, text },
  });
}

test('native Markdown symbols, links, definitions and reference sets survive file and root changes',
  { timeout: 20000 }, async t => {
    const fixture = await mkdtemp(path.join(os.tmpdir(), 'alula-md-'));
    let left;
    let right;
    try {
      const leftRoot = path.join(fixture, 'left');
      const rightRoot = path.join(fixture, 'right');
      const folder = '文 档';
      const document = '同名.md';
      const escaped = encodeURIComponent(folder) + '/' + encodeURIComponent(document);
      const leftTarget = path.join(leftRoot, folder, document);
      const rightTarget = path.join(rightRoot, folder, document);
      const leftSource = path.join(leftRoot, 'guide.md');
      const rightSource = path.join(rightRoot, 'guide.md');
      const crossRoot = path.join(rightRoot, 'other.md');
      const unopened = path.join(leftRoot, 'unopened.md');
      const content = [
        '# Outline', '', '## Repeat', '', '## Repeat', '',
        '😀 [jump](./' + escaped + '#repeat-1)', '',
        '[listed][r]', '',
        '[r]: ./' + escaped + '#repeat-1', '',
        '~~~md', '# False outline', '[fake](./' + escaped + ')', '~~~', '',
      ].join('\r\n');
      const unopenedText = '\ufeff😀 [implicit](./' + escaped.slice(0, -3) + ')\r\n';
      await mkdir(path.dirname(leftTarget), { recursive: true });
      await mkdir(path.dirname(rightTarget), { recursive: true });
      await writeFile(leftTarget, '\ufeff# Repeat\r\n\r\n# Repeat\r\n');
      await writeFile(rightTarget, '# Right only\r\n\r\n# Repeat\r\n');
      await writeFile(leftSource, content);
      await writeFile(rightSource, '[right](./' + escaped + ')');
      await writeFile(crossRoot, '[cross](../left/' + escaped + '#repeat-1)');
      await writeFile(unopened, unopenedText);
      left = await start(t, leftRoot, [rightRoot]);
      right = await start(t, rightRoot);
      const lsp = left.connection;
      const other = right.connection;
      await open(lsp, leftSource, content);
      await open(other, rightTarget, '# Right only\r\n\r\n# Repeat\r\n');

      const source = uri(leftSource);
      const symbols = await lsp.sendRequest('textDocument/documentSymbol', { textDocument: { uri: source } });
      assert.deepEqual(symbols.map(symbol => symbol.name), ['# Outline', '[r]']);
      assert.deepEqual(symbols[1].selectionRange.start, { line: 10, character: 1 });
      assert.deepEqual(symbols[0].children.map(symbol => [symbol.name, symbol.selectionRange.start.line]),
        [['## Repeat', 2], ['## Repeat', 4]]);

      const jump = await definition(lsp, source, 6, 15);
      assert.equal(jump.uri, uri(leftTarget));
      assert.deepEqual(jump.range.start, { line: 2, character: 0 });
      const reference = await definition(lsp, source, 8, 9);
      assert.equal(reference.uri, source);
      assert.equal(reference.range.start.line, 10);
      assert.equal(await definition(lsp, source, 14, 15), null);
      const links = await lsp.sendRequest('textDocument/documentLink', { textDocument: { uri: source } });
      assert.deepEqual(links.map(link => [link.range.start.line, link.range.start.character]), [[6, 10], [8, 9], [10, 5]]);
      assert.equal(URI.parse(links[0].target).fragment, 'L3,1');
      assert.equal(URI.parse(links[1].target).fragment, 'L11,6');

      // The unopened target used for definitions is subsequently opened for the file command.
      await open(lsp, leftTarget, '# Repeat\r\n\r\n# Repeat\r\n');
      const find = () => lsp.sendRequest(fileReferencesMethod, { uri: uri(leftTarget) });
      const locations = refs => refs.map(ref => [uri(URI.parse(ref.uri).fsPath), ref.range.start.line, ref.range.start.character])
        .sort(([nameA, lineA], [nameB, lineB]) => nameA.localeCompare(nameB) || lineA - lineB);
      const crossReference = [uri(crossRoot), 0, 8];
      assert.deepEqual(locations(await find()),
        [[source, 6, 10], [source, 10, 5], [uri(unopened), 0, 14], crossReference]);
      assert.deepEqual(locations(await other.sendRequest(fileReferencesMethod, { uri: uri(rightTarget) })),
        [[uri(rightSource), 0, 8]]);
      const anchorReferences = await lsp.sendRequest('textDocument/references', {
        textDocument: { uri: uri(leftTarget) },
        position: { line: 2, character: 3 }, context: { includeDeclaration: false },
      });
      assert.deepEqual(locations(anchorReferences).map(([name, line]) => [name, line]),
        [[source, 6], [source, 10], [uri(crossRoot), 0]]);

      await open(lsp, crossRoot, '[cross](../left/' + escaped + '#repeat-1)');
      assert.equal((await definition(lsp, uri(crossRoot), 0, 13)).uri, uri(leftTarget));

      await lsp.sendNotification('textDocument/didChange', {
        textDocument: { uri: source, version: 2 }, contentChanges: [{ text: '# Unsaved replacement\r\n' }],
      });
      assert.deepEqual(locations(await find()), [[uri(unopened), 0, 14], crossReference]);
      await rm(unopened);
      assert.deepEqual(locations(await find()), [crossReference]);
      await lsp.sendNotification('textDocument/didClose', { textDocument: { uri: source } });
      assert.deepEqual(locations(await find()), [[source, 6, 10], [source, 10, 5], crossReference]);

      const cancellation = new CancellationTokenSource();
      const pending = lsp.sendRequest(fileReferencesMethod, { uri: uri(leftTarget) }, cancellation.token);
      cancellation.cancel();
      await assert.rejects(pending, { code: LSPErrorCodes.RequestCancelled });
      cancellation.dispose();
      assert.deepEqual(locations(await find()), [[source, 6, 10], [source, 10, 5], crossReference]);

      await lsp.sendRequest('shutdown');
      await lsp.sendNotification('exit');
      assert.deepEqual(await left.exited, [0, null]);
      assert.deepEqual(locations(await other.sendRequest(fileReferencesMethod, { uri: uri(rightTarget) })),
        [[uri(rightSource), 0, 8]]);
    } finally {
      for (const session of [left, right]) {
        if (!session) continue;
        await session.close();
      }
      await rm(fixture, { recursive: true, force: true });
    }
  });

test('native Markdown link edits and diagnostics follow settings, overlays, and disk',
  { timeout: 20000 }, async t => {
    const fixture = await mkdtemp(path.join(os.tmpdir(), 'alula-md-links-'));
    let workerConnection;
    try {
      const left = path.join(fixture, 'left');
      const right = path.join(fixture, 'right');
      await mkdir(left);
      await mkdir(right);
      const note = path.join(left, 'note.md');
      const other = path.join(right, 'note.md');
      const target = path.join(left, 'Same File.md');
      const missing = path.join(left, 'missing.md');
      const reference = '[manual]: ./Same%20File.md';
      const text = [
        '# Current', '', '😀 [file](./Same%20File.md#second)',
        '[missing](./missing.md)', '[fragment](#no-heading)',
        '[unbound][unknown]', '[ignored](ignore-this.md)',
        '[remote](https://127.0.0.1:9/path#absent)', reference,
        '[jump][manual]', '', '😀 [path](./Sa)', '![img](./Sc)',
        '[heading](<./Same File.md#Sa>)', '[label][ma]',
        '[remote-completion](https://127.0.0.1:9/pa)',
        '[duplicate]: ./Same%20File.md', '[duplicate]: ./Same%20File.md',
      ].join('\r\n');
      const source = uri(note);
      const otherSource = uri(other);
      await writeFile(target, '\ufeff# Same\r\n# Same\r\n');
      await writeFile(path.join(right, 'Same File.md'), '# Right Only\r\n');
      await writeFile(path.join(left, 'Scan Photo.png'), 'image fixture');
      await writeFile(path.join(right, 'Scratch.md'), '# Wrong root file\r\n');
      await writeFile(path.join(left, 'Special (left%name.md'), '# Escaped path target\r\n');
      workerConnection = await start(t, left, [right]);
      const lsp = workerConnection.connection;
      const publishes = new Map();
      lsp.onNotification('textDocument/publishDiagnostics', message => {
        const history = publishes.get(message.uri) ?? [];
        history.push(message);
        publishes.set(message.uri, history);
      });
      await open(lsp, note, text);
      await open(lsp, other, '# Other\r\n[missing](./missing.md)\r\n');
      const configure = (uri, markdown) => lsp.sendNotification('workspace/didChangeConfiguration',
        { settings: { uri, markdown } });
      const completions = (line, character) => lsp.sendRequest('textDocument/completion', {
        textDocument: { uri: source }, position: { line, character },
      });
      const line = index => text.split('\r\n')[index];
      async function candidate(index, marker, predicate) {
        const matches = await completions(index, line(index).indexOf(marker) + marker.length);
        const match = matches.find(predicate);
        assert.ok(match, JSON.stringify(matches));
        return match;
      }

      assert.equal(publishes.size, 0, 'validation is off by default');
      const pathItem = await candidate(11, './Sa', item => item.label.includes('Same File'));
      const pathEdit = pathItem.textEdit.replace ?? pathItem.textEdit.range;
      assert.equal(pathEdit.start.line, 11);
      assert.ok(pathItem.textEdit.newText.includes('Same%20File'), JSON.stringify(pathItem));
      assert.equal(pathEdit.start.character, line(11).indexOf('Sa'));
      const image = await candidate(12, './Sc', item => item.label.includes('Scan Photo'));
      assert.ok(image.textEdit.newText.includes('Scan%20Photo'));
      const anchor = await candidate(13, '#Sa', item => item.label === '#same-1');
      assert.equal(anchor.textEdit.newText, '#same-1');
      assert.equal(anchor.textEdit.range?.start.character ?? anchor.textEdit.replace.start.character,
        line(13).indexOf('#Sa'));
      const referenceItem = await candidate(14, '[ma', item => item.label === 'manual');
      assert.equal(referenceItem.textEdit.newText, 'manual');
      assert.deepEqual(await completions(15, line(15).indexOf('/pa') + 3), []);
      const local = await completions(11, line(11).indexOf('./Sa') + 4);
      assert.ok(!local.some(item => item.label.includes('Scratch')));
      await configure(source, { preferredMdPathExtensionStyle: 'removeExtension' });
      const withoutExtension = await candidate(11, './Sa', item => item.label === 'Same File');
      assert.equal(withoutExtension.textEdit.newText, 'Same%20File');
      await configure(source, {});
      const angleText = text + '\r\n[escaped](<./Sp>)\r\n[encoded](./Sp)\r\n[workspace](##)';
      await lsp.sendNotification('textDocument/didChange', {
        textDocument: { uri: source, version: 2 }, contentChanges: [{ text: angleText }],
      });
      const special = (await completions(18, '[escaped](<./Sp'.length))
        .find(item => item.label.includes('Special'));
      assert.ok(special, 'path containing a parenthesis and literal percent is suggested');
      assert.equal(special.textEdit.newText, 'Special (left%25name.md');
      const encoded = (await completions(19, '[encoded](./Sp'.length))
        .find(item => item.label.includes('Special'));
      assert.equal(encoded?.textEdit.newText, 'Special%20\\(left%25name.md');
      const inWorkspace = () => completions(20, '[workspace](##'.length);
      assert.ok((await inWorkspace()).some(item => item.label === '#right-only'));
      const missingCandidate = async () => (await completions(3, '[missing](./mi'.length))
        .some(item => item.label === 'missing.md');
      assert.equal(await missingCandidate(), false);

      function latest(resource) {
        return publishes.get(resource)?.at(-1)?.diagnostics ?? [];
      }
      async function waitFor(resource, after, predicate) {
        const started = Date.now();
        while (Date.now() - started < 4500) {
          if ((publishes.get(resource)?.length ?? 0) > after && predicate(latest(resource))) return;
          await new Promise(resolve => setTimeout(resolve, 15));
        }
        assert.fail('unexpected diagnostics for ' + resource + ': ' + JSON.stringify(latest(resource)));
      }
      const tracked = resource => publishes.get(resource)?.length ?? 0;
      const options = {
        'suggest.paths.includeWorkspaceHeaderCompletions': 'never',
        'validate.enabled': true,
        'validate.fileLinks.enabled': 'error',
        'validate.fragmentLinks.enabled': 'warning',
        'validate.referenceLinks.enabled': 'error',
        'validate.ignoredLinks': ['ignore-*'],
      };
      await configure(source, options);
      await configure(otherSource, { 'validate.enabled': true, 'validate.fileLinks.enabled': 'ignore' });
      await waitFor(source, 0, items => items.some(item => item.code === 'link.no-such-file'));
      await waitFor(otherSource, 0, items => items.length === 0);
      assert.ok(!(await inWorkspace()).some(item => item.label === '#right-only'));
      const diagnostic = (code, number) => latest(source)
        .find(item => item.code === code && item.range.start.line === number);
      assert.equal(diagnostic('link.no-such-header-in-file', 2)?.severity, 2);
      assert.equal(diagnostic('link.no-such-file', 3)?.severity, 1);
      assert.equal(diagnostic('link.no-such-header-in-own-file', 4)?.severity, 2);
      assert.equal(diagnostic('link.no-such-reference', 5)?.severity, 1);
      assert.ok(!latest(source).some(item => [6, 7].includes(item.range.start.line)), JSON.stringify(latest(source)));
      assert.ok(latest(source).some(item => item.code === 'link.duplicate-definition'));

      let before = tracked(source);
      await writeFile(missing, '# Found\r\n');
      await configure(source, { refresh: true });
      await waitFor(source, before, items => !items.some(item =>
        item.code === 'link.no-such-file' && item.range.start.line === 3));
      assert.equal(await missingCandidate(), true);
      const otherBefore = tracked(otherSource);
      await configure(otherSource, { 'validate.enabled': true, 'validate.fileLinks.enabled': 'warning' });
      await waitFor(otherSource, otherBefore,
        items => items.some(item => item.code === 'link.no-such-file' && item.severity === 2));
      await configure(otherSource, { 'validate.enabled': true, 'validate.fileLinks.enabled': 'ignore' });

      before = tracked(source);
      await open(lsp, target, '# Second\r\n# Same\r\n# Same\r\n');
      await waitFor(source, before, items => !items.some(item =>
        item.code === 'link.no-such-header-in-file' && item.range.start.line === 2));
      assert.match((await candidate(13, '#Sa', item => item.label === '#same-1')).textEdit.newText, /same-1/);

      before = tracked(source);
      await rm(missing);
      await configure(source, { ...options, 'validate.fileLinks.enabled': 'warning' });
      await waitFor(source, before, items => items.some(item =>
        item.code === 'link.no-such-file' && item.range.start.line === 3 && item.severity === 2));
      assert.equal(await missingCandidate(), false);
      await configure(source, { ...options, 'suggest.paths.enabled': false });
      assert.deepEqual(await completions(11, line(11).indexOf('./Sa') + 4), []);
      assert.deepEqual(latest(otherSource), []);

      before = tracked(source);
      await configure(source, {});
      await waitFor(source, before, items => items.length === 0);
      assert.ok((await completions(11, line(11).indexOf('./Sa') + 4)).length > 0);
    } finally {
      if (workerConnection) await workerConnection.close();
      await rm(fixture, { recursive: true, force: true });
    }
  });
