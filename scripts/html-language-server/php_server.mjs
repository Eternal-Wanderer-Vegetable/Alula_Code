import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { CompletionItemKind, createConnection, TextDocuments, TextDocumentSyncKind } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';

const { entries } = JSON.parse(readFileSync(new URL('./php_symbols.json', import.meta.url), 'utf8'));
const byName = new Map();
for (const entry of entries) {
  if (!byName.has(entry[0])) byName.set(entry[0], entry);
}
const categories = {
  variable: CompletionItemKind.Variable,
  function: CompletionItemKind.Function,
  constant: CompletionItemKind.Field,
  keyword: CompletionItemKind.Keyword,
};
// PHP's pinned language configuration includes the dollar sign in words.
const wordPattern = /(-?\d*\.\d\w*)|([^-~!@#%^&*()=+\[{\]}\\|;:'",.<>/?\s\x60]+)/g;
const maximumDocumentScan = 512 * 1024;
const maximumCallScan = 64 * 1024;
const maximumLocalCandidates = 256;

if (process.argv[2] === '--verify') {
  if (entries.length !== 1636 || byName.get('strlen')?.[1] !== 'function' ||
      byName.get('$_SERVER')?.[1] !== 'variable' || !byName.has('__FILE__')) {
    throw new Error('The PHP symbol catalog is incomplete');
  }
  process.exit(0);
}

if (process.platform === 'win32') {
  // Release the workspace directory handle while the worker is alive.
  process.chdir(fileURLToPath(new URL('.', import.meta.url)));
}

const connection = createConnection(process.stdin, process.stdout);
const documents = new TextDocuments(TextDocument);
const disabled = new Set();

connection.onInitialize(() => ({
  capabilities: {
    positionEncoding: 'utf-16',
    textDocumentSync: TextDocumentSyncKind.Incremental,
    completionProvider: { triggerCharacters: ['>', '$'] },
    hoverProvider: true,
    signatureHelpProvider: { triggerCharacters: ['(', ','] },
  },
}));

connection.onDidChangeConfiguration(({ settings }) => {
  const uri = settings?.uri;
  if (!documents.get(uri)) return;
  if (settings.php?.basic === false) disabled.add(uri);
  else disabled.delete(uri);
});
documents.onDidClose(({ document }) => disabled.delete(document.uri));

function sourceFor(params, token) {
  const uri = params.textDocument.uri;
  const doc = documents.get(uri);
  return !disabled.has(uri) && doc?.languageId === 'php' && !token.isCancellationRequested
    ? doc
    : undefined;
}

function wordAt(doc, position) {
  const line = position.line;
  const text = doc.getText({ start: { line, character: 0 }, end: { line: line + 1, character: 0 } })
    .replace(/\r?\n$/, '');
  let word;
  for (const match of text.matchAll(wordPattern)) {
    if (match.index > position.character) break;
    if (position.character <= match.index + match[0].length) {
      word = match;
      break;
    }
  }
  const start = word ? { line, character: word.index } : position;
  const end = word ? { line, character: word.index + word[0].length } : position;
  return { text, prefix: word?.[0] ?? '', range: { start, end } };
}

connection.onCompletion((params, token) => {
  const doc = sourceFor(params, token);
  if (!doc) return [];
  const { text, prefix, range } = wordAt(doc, params.position);
  const column = params.position.character;
  if (params.context?.triggerCharacter === '>' &&
      (column < 2 || text.slice(column - 2, column) !== '->')) return [];
  const beforeWord = range.start.character;
  if ('php'.startsWith(prefix) && beforeWord >= 2 &&
      text.slice(beforeWord - 2, beforeWord) === '<?') {
    return [{
      label: '<?php',
      kind: CompletionItemKind.Class,
      textEdit: {
        range: { start: { line: params.position.line, character: beforeWord - 2 }, end: params.position },
        newText: '<?php',
      },
    }];
  }

  const result = [];
  const seen = new Set();
  function add(name, kind, documentation, detail, builtIn = false) {
    if (!builtIn && seen.has(name)) return;
    seen.add(name);
    result.push({
      label: name, kind: categories[kind],
      ...(documentation && { documentation }),
      ...(detail && { detail }),
      textEdit: { range, newText: name },
    });
  }
  for (const [name, kind, documentation, detail] of entries) {
    if (name.startsWith(prefix)) add(name, kind, documentation, detail, true);
  }
  const input = doc.getText();
  const excerpt = input.length <= maximumDocumentScan ? input : input.slice(0, maximumDocumentScan);
  const limit = result.length + maximumLocalCandidates;
  if (prefix.startsWith('$')) {
    for (const [name] of excerpt.matchAll(/\$[a-zA-Z_\x7f-\xff][a-zA-Z0-9_\x7f-\xff]*/g)) {
      if (result.length >= limit) break;
      add(name, 'variable');
    }
  }
  for (const [, name] of excerpt.matchAll(/function\s+([a-zA-Z_\x7f-\xff][a-zA-Z0-9_\x7f-\xff]*)\s*\(/g)) {
    if (result.length >= limit) break;
    add(name, 'function');
  }
  return result;
});

connection.onHover((params, token) => {
  const doc = sourceFor(params, token);
  if (!doc) return null;
  const { prefix, range } = wordAt(doc, params.position);
  const entry = byName.get(prefix);
  if (!entry?.[2]) return null;
  const [, , description, signature] = entry;
  return {
    range,
    contents: [
      description.replace(/[\\\x60*_{}[\]()#+\-.!]/g, '\\$&'),
      { language: 'php', value: prefix + (signature ?? '') },
    ],
  };
});

function callAt(text) {
  let parentheses = 0;
  let brackets = 0;
  let braces = 0;
  let parameter = 0;
  for (let i = text.length - 1; i >= 0; i--) {
    const char = text[i];
    if (char === ')') parentheses++;
    if (char === '(' && --parentheses < 0) {
      const name = /[a-zA-Z0-9_\u0080-\uffff]+\s*$/.exec(text.slice(0, i))?.[0].trim();
      return name ? { name, parameter } : undefined;
    }
    if (char === ']') brackets++;
    if (char === '[') brackets--;
    if (char === '}') braces++;
    if (char === '{') braces--;
    if (char === ',' && !parentheses && !brackets && !braces) parameter++;
    if (char === '"' || char === "'") {
      while (--i >= 0 && text[i] !== char) {
        // Skip argument delimiters inside a quoted value.
      }
    }
  }
  return undefined;
}

connection.onSignatureHelp((params, token) => {
  const doc = sourceFor(params, token);
  if (!doc) return null;
  const offset = doc.offsetAt(params.position);
  const call = callAt(doc.getText().slice(Math.max(0, offset - maximumCallScan), offset));
  if (!call) return null;
  const entry = byName.get(call.name);
  if (!entry?.[3] || !['function', 'keyword'].includes(entry[1])) return null;
  const [, , documentation, signature] = entry;
  const argumentsText = signature.slice(0, signature.lastIndexOf(')') + 1);
  const parameters = [...argumentsText.matchAll(/\w*\s+&?\$[\w_.]+|void/g)]
    .map(match => ({ label: match[0], documentation: '' }));
  return {
    signatures: [{ label: call.name + argumentsText, documentation, parameters }],
    activeSignature: 0,
    ...(parameters.length > 0 && { activeParameter: Math.min(call.parameter, parameters.length - 1) }),
  };
});

documents.listen(connection);
connection.listen();
