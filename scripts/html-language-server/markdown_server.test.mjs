import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import {
  CancellationTokenSource, createMessageConnection, LSPErrorCodes, StreamMessageReader, StreamMessageWriter,
} from 'vscode-languageserver/node';
import { URI } from 'vscode-uri';

const worker = fileURLToPath(new URL('./markdown_server.mjs', import.meta.url));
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
