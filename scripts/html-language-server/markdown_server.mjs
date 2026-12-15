import { realpath } from 'node:fs/promises';
import { setImmediate as yieldToRequests } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import MarkdownIt from 'markdown-it';
import {
  createConnection, LSPErrorCodes, ResponseError, TextDocuments, TextDocumentSyncKind,
} from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { createLanguageService, githubSlugifier } from 'vscode-markdown-languageservice';
import { URI } from 'vscode-uri';
import { createMarkdownWorkspace, markdownExtensions, markdownLanguages } from './markdown_workspace.mjs';

const tokenizer = new MarkdownIt({ html: true });
const parser = {
  slugifier: githubSlugifier,
  async tokenize(document) {
    let text = document.getText();
    // Keep the source offsets while excluding a leading YAML preamble.
    const preamble = /^---[ \t]*\r?\n[\s\S]*?^---[ \t]*(?:\r?\n|$)/m.exec(text);
    if (preamble?.index === 0) {
      text = preamble[0].replace(/[^\r\n]/g, ' ') + text.slice(preamble[0].length);
    }
    return tokenizer.parse(text, {});
  },
};
const logger = { log() {} };

if (process.argv[2] === '--verify') {
  const service = createLanguageService({
    workspace: createMarkdownWorkspace([], [], () => true),
    parser,
    logger,
  });
  if (typeof service.getFileReferences !== 'function' || tokenizer.parse('# Title', {}).length !== 3) {
    throw new Error('The Markdown language service is incomplete');
  }
  service.dispose();
  process.exit(0);
}

// The initialize root stays authoritative after releasing Windows' cwd lock.
if (process.platform === 'win32') {
  process.chdir(fileURLToPath(new URL('.', import.meta.url)));
}

const connection = createConnection(process.stdin, process.stdout);
const documents = new TextDocuments(TextDocument);
let roots;
let revision = 0;
let stopping = false;
let activeQueries = 0;
let searching = false;

connection.onInitialize(async params => {
  const root = URI.parse(params.rootUri);
  if (root.scheme !== 'file') throw new Error('Expected a local Markdown workspace folder');
  const physicalPath = await realpath(root.fsPath);
  roots = [{ uri: root, physicalPath }];
  const additionalRoots = process.argv[2] ? JSON.parse(process.argv[2]) : [];
  for (const folder of new Set(additionalRoots)) {
    const uri = URI.file(folder);
    if (uri.toString() === root.toString()) continue;
    try {
      roots.push({ uri, physicalPath: await realpath(uri.fsPath) });
    } catch (error) {
      if (!['ENOENT', 'ENOTDIR', 'EACCES', 'EPERM'].includes(error.code)) throw error;
    }
  }
  return {
    capabilities: {
      positionEncoding: 'utf-16',
      textDocumentSync: TextDocumentSyncKind.Incremental,
      documentSymbolProvider: true,
      documentLinkProvider: { resolveProvider: false },
      definitionProvider: true,
      referencesProvider: true,
      experimental: { markdownFileReferences: true },
    },
  };
});
documents.onDidChangeContent(() => { revision++; });
documents.onDidClose(() => { revision++; });
connection.onShutdown(() => { stopping = true; });

function cancelled() {
  return new ResponseError(LSPErrorCodes.RequestCancelled, 'Markdown request cancelled');
}

async function request(uri, token, search, action) {
  if (!documents.get(uri) || stopping) return null;
  if (activeQueries >= 4 || (search && searching)) {
    throw new ResponseError(LSPErrorCodes.ServerCancelled, 'Markdown workspace request limit reached');
  }
  activeQueries++;
  if (search) searching = true;
  const requestedRevision = revision;
  const current = () => !stopping && !token.isCancellationRequested && revision === requestedRevision;
  let service;
  try {
    // Let queued didChange, didClose and cancellation notifications win
    // before allocating a snapshot or starting disk work.
    await yieldToRequests();
    if (!current()) throw cancelled();
    const workspace = createMarkdownWorkspace(roots,
      documents.all().filter(doc => markdownLanguages.has(doc.languageId)), current);
    const document = await workspace.openMarkdownDocument(URI.parse(uri));
    if (!current()) throw cancelled();
    if (!document) return null;
    service = createLanguageService({ workspace, parser, logger, markdownFileExtensions: markdownExtensions });
    const result = await action(service, document, current);
    if (!current()) throw cancelled();
    if (workspace.exhausted) throw new Error('Markdown workspace snapshot exceeds its file or byte limit');
    return result;
  } finally {
    service?.dispose();
    if (search) searching = false;
    activeQueries--;
  }
}

connection.onDocumentSymbol((params, token) =>
  request(params.textDocument.uri, token, false, (service, doc) =>
    service.getDocumentSymbols(doc, { includeLinkDefinitions: true }, token)));

connection.onDefinition((params, token) =>
  request(params.textDocument.uri, token, false, (service, doc) =>
    service.getDefinition(doc, params.position, token)));

connection.onReferences((params, token) =>
  request(params.textDocument.uri, token, true, (service, doc) =>
    service.getReferences(doc, params.position, params.context, token)));

connection.onRequest('markdown/getReferencesToFileInWorkspace', (params, token) =>
  request(params.uri, token, true, (service, doc) => service.getFileReferences(URI.parse(doc.uri), token)));

connection.onDocumentLinks((params, token) =>
  request(params.textDocument.uri, token, false, async (service, doc, current) => {
    const links = await service.getDocumentLinks(doc, token);
    const result = [];
    for (const link of links.slice(0, 1024)) {
      if (!current()) break;
      const resolved = await service.resolveDocumentLink(link, token) ?? link;
      if (!resolved.target) continue;
      const target = URI.parse(resolved.target);
      if (target.scheme === 'file') {
        result.push({ range: resolved.range, target: target.toString() });
      } else if (target.scheme === 'https' || target.scheme === 'http') {
        result.push({ range: resolved.range, target: target.toString(true) });
      }
    }
    return result;
  }));

documents.listen(connection);
connection.listen();
