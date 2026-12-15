import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, rm } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { createMessageConnection, StreamMessageReader, StreamMessageWriter } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { URI } from 'vscode-uri';

test('PHP protocol runs built-in providers without a PHP executable', { timeout: 15000 }, async () => {
  const root = await mkdtemp(path.join(os.tmpdir(), 'alula-php-'));
  const worker = fileURLToPath(new URL('./php_server.mjs', import.meta.url));
  const child = spawn(process.execPath, [worker], {
    cwd: root, stdio: ['pipe', 'pipe', 'inherit'],
    env: { ...process.env, PATH: '', Path: '' },
  });
  const exited = once(child, 'exit');
  const lsp = createMessageConnection(new StreamMessageReader(child.stdout), new StreamMessageWriter(child.stdin));
  lsp.listen();
  const uri = URI.file(path.join(root, '样本.php')).toString();
  const textDocument = { uri };
  let doc;
  let version = 0;
  async function input(marked) {
    const cursor = marked.indexOf('|');
    const text = marked.replace('|', '');
    doc = TextDocument.create(uri, 'php', ++version, text);
    if (version === 1) {
      await lsp.sendNotification('textDocument/didOpen', { textDocument: { uri, languageId: 'php', version, text } });
    } else {
      await lsp.sendNotification('textDocument/didChange', { textDocument: { uri, version }, contentChanges: [{ text }] });
    }
    return doc.positionAt(cursor);
  }
  async function request(kind, text, triggerCharacter) {
    const position = await input(text);
    return lsp.sendRequest('textDocument/' + kind, {
      textDocument, position, ...(triggerCharacter && { context: { triggerKind: 2, triggerCharacter } }),
    });
  }
  const complete = (source, trigger) => request('completion', source, trigger);
  const hover = source => request('hover', source);
  const signature = (source, trigger) => request('signatureHelp', source, trigger);
  try {
    const { capabilities } = await lsp.sendRequest('initialize', {
      rootUri: URI.file(root).toString(), capabilities: { general: { positionEncodings: ['utf-16'] } },
    });
    assert.equal(capabilities.positionEncoding, 'utf-16');
    assert.deepEqual(capabilities.completionProvider.triggerCharacters, ['>', '$']);
    assert.deepEqual(capabilities.signatureHelpProvider.triggerCharacters, ['(', ',']);
    assert.equal(capabilities.hoverProvider, true);
    assert.equal(capabilities.definitionProvider, undefined);
    await lsp.sendNotification('initialized', {});

    const [item] = await complete('\uFEFF<?php\r\n"😀"; strl|');
    assert.equal(item.label, 'strlen');
    assert.equal(item.documentation, 'Get string length');
    assert.equal(doc.getText(item.textEdit.range), 'strl');
    assert.equal(item.textEdit.range.start.character, 6);

    const [tag] = await complete('<?ph|');
    assert.equal(tag.textEdit.newText, '<?php');
    assert.equal(doc.getText(tag.textEdit.range), '<?ph');
    assert.deepEqual(await complete('<main>|', '>'), []);
    const arrow = await complete('<?php\r\n$obj->|', '>');
    assert.equal(arrow.length, 1636);
    const variables = await complete('<?php\r\n$local = 1;\r\n$_S|', '$');
    assert.equal(variables[0].label, '$_SERVER');
    assert.ok(variables.some(item => item.label === '$local'));
    const constants = await complete('<?php\r\n__FI|');
    assert.deepEqual(constants.map(entry => entry.label), ['__FILE__']);
    const user = await complete('<?php\r\nfunction local_function() {}\r\nloc|');
    assert.ok(user.some(item => item.label === 'local_function'));

    for (const sample of ['<?php\r\n// str|len', '<?php\r\n"x: 😀 str|len";', '<b>str|len</b>']) {
      const result = await hover(sample);
      assert.match(result.contents[0], /Get string length/);
      assert.deepEqual(result.contents[1], { language: 'php', value: 'strlen( string $string ): int' });
      assert.equal(doc.getText(result.range), 'strlen');
    }
    assert.match((await hover('<?php\r\n__FI|LE__')).contents[0], /full path/);
    assert.equal(await hover('<?php\r\nmy_custom_f|unction'), null);

    const nested = await signature('<?php\r\nsubstr("😀,a", strlen("a,b"), |', ',');
    assert.equal(nested.activeParameter, 2);
    assert.match(nested.signatures[0].parameters[2].label, /\$length/);
    const inner = await signature('<?php\r\nsubstr("😀", strpos("a,b", |', ',');
    assert.equal(inner.activeParameter, 1);
    assert.match(inner.signatures[0].parameters[1].label, /\$needle/);
    assert.equal(await signature('<?php\r\ncustom_fn("a", |', ','), null);

    await lsp.sendNotification('workspace/didChangeConfiguration', { settings: { uri, php: { basic: false } } });
    assert.deepEqual(await complete('<?php\r\nstrl|'), []);
    assert.equal(await hover('<?php\r\nstr|len'), null);
    assert.equal(await signature('<?php\r\nstrlen(|', '('), null);
    await lsp.sendNotification('workspace/didChangeConfiguration', { settings: { uri, php: { basic: true } } });
    assert.equal((await complete('<?php\r\nstrl|'))[0].label, 'strlen');
    await lsp.sendRequest('shutdown');
    await lsp.sendNotification('exit');
    assert.deepEqual(await exited, [0, null]);
  } finally {
    child.kill();
    await exited;
    lsp.dispose();
    await rm(root, { recursive: true, force: true });
  }
});
