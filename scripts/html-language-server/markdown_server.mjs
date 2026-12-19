import { watch } from 'node:fs';
import path from 'node:path';
import { extensionMarkdown, markdownIssues } from './extension_editing.mjs';
import { realpath } from 'node:fs/promises';
import { setImmediate as yieldToRequests } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import MarkdownIt from 'markdown-it';
import {
  CancellationToken, createConnection, DocumentHighlightRequest, LSPErrorCodes, ResponseError,
  TextDocuments, TextDocumentSyncKind,
} from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import {
  createLanguageService, githubSlugifier, RenameNotSupportedAtLocationError,
} from 'vscode-markdown-languageservice';
import { URI } from 'vscode-uri';
import { projectMarkdownMoves } from './markdown_file_moves.mjs';
import { markdownLinkOptions } from './markdown_link_options.mjs';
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
const linkOptions = new Map();
const defaultLinks = markdownLinkOptions();
const maximumQueries = 4;
const organizeLinks = 'source.organizeLinkDefinitions';
const actionDocuments = new WeakMap();
let nextDocumentId = 0;
let roots;
let revision = 0;
let stopping = false;
let activeQueries = 0;
let searching = false;
let queuedSymbolSearch;
let validationTimer;
let validationPending = false;
let validating = false;
let dynamicHighlights;
let registeringHighlights = false;
let highlightRegistration;

connection.onInitialize(async params => {
  dynamicHighlights = params.capabilities?.textDocument?.documentHighlight?.dynamicRegistration !== false;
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
      workspaceSymbolProvider: true,
      codeActionProvider: {
        resolveProvider: true,
        codeActionKinds: [organizeLinks, 'quickfix', 'refactor'],
      },
      foldingRangeProvider: true,
      selectionRangeProvider: true,
      ...(!dynamicHighlights ? { documentHighlightProvider: true } : {}),
      documentLinkProvider: { resolveProvider: false },
      completionProvider: { triggerCharacters: ['.', '/', '#'] },
      hoverProvider: true,
      definitionProvider: true,
      referencesProvider: true,
      renameProvider: { prepareProvider: true },
      experimental: { markdownFileReferences: true, markdownFileMoves: true },
    },
  };
});
function scheduleValidation() {
  if (!validationPending || stopping || validating || validationTimer ||
      activeQueries >= maximumQueries) return;
  validationTimer = setTimeout(validateDocuments, 120);
}

const manifestWatchers = new Map();

function updateManifestWatchers() {
  const folders = new Set(documents.all().filter(extensionMarkdown)
    .map(doc => path.dirname(fileURLToPath(doc.uri))).slice(0, 32));
  for (const [folder, watcher] of manifestWatchers) {
    if (folders.has(folder)) continue;
    watcher.close();
    manifestWatchers.delete(folder);
  }
  for (const folder of folders) {
    if (manifestWatchers.has(folder)) continue;
    try {
      const watcher = watch(folder, { persistent:false }, (_, name) => {
        if (!name || name === 'package.json') invalidateLinks();
      });
      watcher.on('error', () => {
        watcher.close();
        manifestWatchers.delete(folder);
      });
      manifestWatchers.set(folder, watcher);
    } catch { /* The directory may have been removed while the editor was open. */ }
  }
}

function invalidateLinks() {
  revision++;
  if (documents.all().some(extensionMarkdown) || [...linkOptions.values()].some(options => options.validateLinks)) {
    validationPending = true;
    scheduleValidation();
  }
}

async function publishDiagnostics(uri, version, diagnostics) {
  try {
    await connection.sendDiagnostics({ uri, version, diagnostics });
  } catch (error) {
    if (!stopping) connection.console.warn('Unable to publish Markdown diagnostics: ' + error.message);
  }
}

async function validateDocuments() {
  validationTimer = undefined;
  if (stopping || activeQueries >= maximumQueries) return;
  validationPending = false;
  validating = true;
  const batchRevision = revision;
  try {
    for (const document of documents.all()) {
      if (stopping || batchRevision !== revision) break;
      const options = linkOptions.get(document.uri);
      if (!options?.validateLinks && !extensionMarkdown(document)) continue;
      if (activeQueries >= maximumQueries) {
        validationPending = true;
        break;
      }
      const version = document.version;
      try {
        const diagnostics = options?.validateLinks ? await request(document.uri, CancellationToken.None, false,
          (service, doc) => service.computeDiagnostics(doc, options.diagnostics, CancellationToken.None)) : [];
        const images = await markdownIssues(document, roots.map(root => root.physicalPath), tokenizer);
        if (!stopping && batchRevision === revision && documents.get(document.uri) === document) {
          await publishDiagnostics(document.uri, version, [...(diagnostics ?? []), ...images]);
        }
      } catch (error) {
        if (!stopping && error.code !== LSPErrorCodes.RequestCancelled) {
          connection.console.warn('Markdown link validation failed: ' + error.message);
        }
      }
    }
  } finally {
    validating = false;
    scheduleValidation();
  }
}

// Registration applies to the client. Requests still check each resource's
// setting, including after configuration changes in a multi-root workspace.
async function updateHighlightRegistration() {
  if (!dynamicHighlights || stopping || registeringHighlights) return;
  const enabled = [...linkOptions.values()].some(options => options.occurrencesHighlight);
  if (!enabled) {
    highlightRegistration?.dispose();
    highlightRegistration = undefined;
  } else if (!highlightRegistration) {
    registeringHighlights = true;
    try {
      highlightRegistration = await connection.client.register(
        DocumentHighlightRequest.type, { documentSelector: null },
      );
    } catch (error) {
      if (!stopping) connection.console.warn('Markdown highlight registration failed: ' + error.message);
      return;
    } finally {
      registeringHighlights = false;
    }
    // The last enabled document might have closed while the client replied.
    if (!stopping) await updateHighlightRegistration();
  }
}

documents.onDidOpen(updateManifestWatchers);
documents.onDidChangeContent(invalidateLinks);
documents.onDidClose(({ document }) => {
  const previous = linkOptions.get(document.uri);
  linkOptions.delete(document.uri);
  void updateHighlightRegistration();
  updateManifestWatchers();
  invalidateLinks();
  if ((previous?.validateLinks || extensionMarkdown(document)) && !stopping) {
    void publishDiagnostics(document.uri, undefined, []);
  }
});

connection.onDidChangeConfiguration(async ({ settings }) => {
  const doc = documents.get(settings?.uri);
  const markdown = settings?.markdown;
  if (!doc || !markdown || stopping) return;
  if (markdown.refresh === true) {
    invalidateLinks();
    return;
  }
  const previous = linkOptions.get(doc.uri);
  const options = markdownLinkOptions(markdown);
  linkOptions.set(doc.uri, options);
  void updateHighlightRegistration();
  invalidateLinks();
  if (previous?.validateLinks && !options.validateLinks) {
    await publishDiagnostics(doc.uri, doc.version, []);
  }
});

connection.onShutdown(() => {
  stopping = true;
  queuedSymbolSearch?.(false);
  clearTimeout(validationTimer);
  for (const watcher of manifestWatchers.values()) watcher.close();
  manifestWatchers.clear();
});

function cancelled() {
  return new ResponseError(LSPErrorCodes.RequestCancelled, 'Markdown request cancelled');
}

async function request(uri, token, search, action, project) {
  if ((uri !== undefined && !documents.get(uri)) || stopping) return null;
  if (activeQueries >= maximumQueries || (search && searching)) {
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
    const document = uri === undefined ? undefined : await workspace.openMarkdownDocument(URI.parse(uri));
    const projection = project ? await project(workspace) : undefined;
    if (!current()) throw cancelled();
    if (uri !== undefined && !document) return null;
    if (projection && !projection.moves.length) return { documentChanges: [] };
    const options = linkOptions.get(uri) ?? defaultLinks;
    service = createLanguageService({
      workspace: projection?.workspace ?? workspace, parser, logger,
      markdownFileExtensions: markdownExtensions,
      preferredMdPathExtensionStyle: options.preferredMdPathExtensionStyle,
    });
    const result = await action(service, document, current, projection);
    if (!current()) throw cancelled();
    if (workspace.exhausted) throw new Error('Markdown workspace snapshot exceeds its file or byte limit');
    return result;
  } finally {
    service?.dispose();
    if (search) {
      searching = false;
      queuedSymbolSearch?.(true);
    }
    activeQueries--;
    scheduleValidation();
  }
}

connection.onCodeAction(({ textDocument, range, context }, token) =>
  request(textDocument.uri, token, false, (service, doc) => {
    if (!context.only?.some(kind => kind === 'source' || kind.startsWith('source.'))) {
      return service.getCodeActions(doc, range, context, token);
    }
    const live = documents.get(doc.uri);
    if (!live) return [];
    if (!actionDocuments.has(live)) actionDocuments.set(live, ++nextDocumentId);
    return [{
      title: 'Organize link definitions',
      kind: organizeLinks,
      data: { uri: doc.uri, version: doc.version, document: actionDocuments.get(live) },
    }];
  }));

connection.onCodeActionResolve(async (action, token) => {
  if (action.kind !== organizeLinks) return action;
  const { uri, version, document } = action.data ?? {};
  const live = documents.get(uri);
  if (!live || version !== live.version || !document || actionDocuments.get(live) !== document) {
    return action;
  }
  return request(uri, token, false, async (service, doc) => {
    const edits = await service.organizeLinkDefinitions(doc, { removeUnused: true }, token);
    // VS Code clamps a one-past-last-line position to EOF and uses the
    // model's EOL. The Rust edit validator needs exact UTF-16 positions.
    const text = doc.getText();
    const eof = doc.positionAt(text.length);
    const eol = /\r?\n/.exec(text)?.[0] ?? '\n';
    const position = p => p.line === doc.lineCount && p.character === 0 ? eof : p;
    const changes = edits.map(({ range, newText }) => ({
      range: { start: position(range.start), end: position(range.end) },
      newText: newText.replace(/\r?\n/g, eol),
    }));
    return { ...action, edit: { changes: { [uri]: changes } } };
  });
});

connection.onSelectionRanges(({ textDocument, positions }, token) =>
  documents.get(textDocument.uri)
    ? request(textDocument.uri, token, false, (service, doc) => service.getSelectionRanges(doc, positions, token))
    : []);

connection.onFoldingRanges(({ textDocument }, token) =>
  documents.get(textDocument.uri)
    ? request(textDocument.uri, token, false, (service, doc) => service.getFoldingRanges(doc, token))
    : []);

// The editor-lsp decoder rejects a response larger than its 2,000-symbol
// budget. Keep the original traversal order, including dirty snapshots.
connection.onWorkspaceSymbol(async ({ query }, token) => {
  // A cancelled search may still be releasing its snapshot when Ctrl+T
  // sends the next query. Keep only the newest waiting request.
  if (searching) {
    const before = revision;
    queuedSymbolSearch?.(false);
    const ready = await new Promise(resolve => {
      const finish = available => {
        clearTimeout(timer);
        subscription.dispose();
        if (queuedSymbolSearch === finish) queuedSymbolSearch = undefined;
        resolve(available);
      };
      const timer = setTimeout(() => finish(false), 750);
      const subscription = token.onCancellationRequested(() => finish(false));
      queuedSymbolSearch = finish;
    });
    if (!ready || token.isCancellationRequested || revision !== before) throw cancelled();
  }
  return request(undefined, token, true, async service =>
    (await service.getWorkspaceSymbols(query, token)).slice(0, 2000));
});

connection.onDocumentSymbol((params, token) =>
  request(params.textDocument.uri, token, false, (service, doc) =>
    service.getDocumentSymbols(doc, { includeLinkDefinitions: true }, token)));

connection.onDocumentHighlight(({ textDocument, position }, token) => {
  const doc = documents.get(textDocument.uri);
  if (!doc || !linkOptions.get(doc.uri)?.occurrencesHighlight) return null;
  const actual = doc.positionAt(doc.offsetAt(position));
  if (actual.line !== position.line || actual.character !== position.character) return [];
  return request(doc.uri, token, false, (service, snapshot) =>
    service.getDocumentHighlights(snapshot, position, token));
});

// getHover produces a media description from the destination. It never
// loads the asset or follows the target URL.
connection.onHover(({ textDocument, position }, token) =>
  request(textDocument.uri, token, false, (service, doc) => service.getHover(doc, position, token)));

connection.onDefinition((params, token) =>
  request(params.textDocument.uri, token, false, (service, doc) =>
    service.getDefinition(doc, params.position, token)));

connection.onCompletion((params, token) => {
  const uri = params.textDocument.uri;
  const options = linkOptions.get(uri) ?? defaultLinks;
  if (!options.suggestPaths) return [];
  return request(uri, token, true, (service, doc) =>
    service.getCompletionItems(doc, params.position, {
      ...params.context,
      includeWorkspaceHeaderCompletions: options.includeWorkspaceHeaderCompletions,
    }, token));
});

connection.onReferences((params, token) =>
  request(params.textDocument.uri, token, true, (service, doc) =>
    service.getReferences(doc, params.position, params.context, token)));

connection.onRequest('markdown/getReferencesToFileInWorkspace', (params, token) =>
  request(params.uri, token, true, (service, doc) => service.getFileReferences(URI.parse(doc.uri), token)));

connection.onPrepareRename((params, token) =>
  request(params.textDocument.uri, token, true, async (service, doc) => {
    try {
      return await service.prepareRename(doc, params.position, token);
    } catch (error) {
      if (error instanceof RenameNotSupportedAtLocationError) return null;
      throw error;
    }
  }));

connection.onRenameRequest((params, token) =>
  request(params.textDocument.uri, token, true, (service, doc) =>
    service.getRenameEdit(doc, params.position, params.newName, token)));

connection.onRequest('workspace/willRenameFiles', (params, token) =>
  request(undefined, token, true, async (service, _, _current, projection) => {
    const result = await service.getRenameFilesInWorkspaceEdit(projection.moves, token);
    return result && projection.restoreEditPaths(result.edit);
  }, workspace => projectMarkdownMoves(workspace, params)));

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
