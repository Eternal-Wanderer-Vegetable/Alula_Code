import { open, realpath } from 'node:fs/promises';
import path from 'node:path';
import { onDocument } from './document_requests.mjs';
import { fileURLToPath } from 'node:url';
import { createConnection, TextDocuments, TextDocumentSyncKind } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { URI } from 'vscode-uri';
import { trimFormattingEdit } from './formatting_edits.mjs';
import { workspaceDocumentContext, workspaceFileSystem } from './workspace_files.mjs';
import {
  prepareStylesheetRename, renameStylesheetTarget, stylesheetReferences,
} from './stylesheet_navigation.mjs';
import {
  getCSSLanguageService, getLESSLanguageService, getSCSSLanguageService, newCSSDataProvider,
} from 'vscode-css-languageservice';

if (process.argv[2] === '--verify') process.exit(0);

const connection = createConnection(process.stdin, process.stdout);
const documents = new TextDocuments(TextDocument);
const maximumSources = 32;
const maximumSourceBytes = 1024 * 1024;
const defaultSettings = Object.freeze({});
const settingsByDocument = new Map();
const stylesheets = new Map();
const fileCache = new Map();
const pendingValidation = new Map();
const publishedDiagnostics = new Map();
let workspace;
let workspaceUri;
let services;
let activeProviders;
let providerQueue = Promise.resolve();

let foldingRangeLimit;
connection.onInitialize(async params => {
  foldingRangeLimit = params.capabilities.textDocument?.foldingRange?.rangeLimit ?? Number.MAX_VALUE;
  workspaceUri = params.rootUri ? URI.parse(params.rootUri) : undefined;
  workspace = workspaceUri?.scheme === 'file'
    ? await realpath(fileURLToPath(workspaceUri.toString())) : undefined;
  const options = {
    clientCapabilities: params.capabilities,
    fileSystemProvider: workspaceFileSystem(workspace),
  };
  services = {
    css: getCSSLanguageService(options),
    scss: getSCSSLanguageService(options),
    less: getLESSLanguageService(options),
  };
  return {
    capabilities: {
      positionEncoding: 'utf-16',
      textDocumentSync: TextDocumentSyncKind.Incremental,
      ...(params.capabilities.textDocument?.completion?.completionItem?.snippetSupport
        ? { completionProvider: { resolveProvider: false, triggerCharacters: ['/', '-', ':'] } }
        : {}),
      hoverProvider: true,
      codeActionProvider: { codeActionKinds: ['quickfix'] },
      definitionProvider: true,
      documentHighlightProvider: true,
      documentSymbolProvider: true,
      foldingRangeProvider: true,
      selectionRangeProvider: true,
      referencesProvider: true,
      renameProvider: { prepareProvider: true },
      documentLinkProvider: { resolveProvider: false },
      documentFormattingProvider: true,
      documentRangeFormattingProvider: true,
      colorProvider: {},
    },
  };
});

function parsedStylesheet(doc, service) {
  const previous = stylesheets.get(doc.uri);
  if (previous?.version === doc.version) return previous.stylesheet;
  if (stylesheets.size >= 10) stylesheets.delete(stylesheets.keys().next().value);
  const stylesheet = service.parseStylesheet(doc);
  stylesheets.set(doc.uri, { version: doc.version, stylesheet });
  return stylesheet;
}

async function loadData(source) {
  const name = typeof source === 'string' ? source : source?.name;
  const base = typeof source === 'string' ? workspace : source?.base;
  if (!name || typeof name !== 'string' || path.isAbsolute(name) ||
      /^[\w][\w\d+.-]*:/.test(name) || typeof base !== 'string' || !path.isAbsolute(base)) {
    throw new Error('Expected a relative CSS data file in a workspace configuration directory');
  }
  const directory = await realpath(base);
  const filePath = await realpath(path.resolve(directory, name));
  const relative = path.relative(directory, filePath);
  if (relative === '..' || relative.startsWith('..' + path.sep) || path.isAbsolute(relative)) {
    throw new Error('CSS data file is outside its configuration directory');
  }
  const file = await open(filePath, 'r');
  try {
    const info = await file.stat();
    if (!info.isFile() || info.size > maximumSourceBytes) {
      throw new Error('Expected a regular CSS data file up to 1 MiB');
    }
    const stamp = [info.ino, info.size, info.mtimeMs, info.ctimeMs].join(':');
    const previous = fileCache.get(filePath);
    if (previous?.stamp === stamp) return previous.provider;
    const bytes = Buffer.alloc(info.size + 1);
    const { bytesRead } = await file.read(bytes, 0, bytes.length, 0);
    if (bytesRead > info.size) throw new Error('CSS data changed while being read');
    const data = JSON.parse(bytes.toString('utf8', 0, bytesRead).replace(/^\uFEFF/, ''));
    const version = data?.version ?? 1;
    if (!data || typeof data !== 'object' || Array.isArray(data) || ![1, 1.1].includes(version) ||
        ['properties', 'atDirectives', 'pseudoClasses', 'pseudoElements'].some(key =>
          data[key] !== undefined && (!Array.isArray(data[key]) ||
            data[key].some(entry => typeof entry?.name !== 'string')))) {
      throw new Error('Invalid CSS custom data schema');
    }
    const provider = newCSSDataProvider({ ...data, version });
    if (fileCache.size >= maximumSources) fileCache.delete(fileCache.keys().next().value);
    fileCache.set(filePath, { stamp, provider });
    return provider;
  } finally {
    await file.close();
  }
}

async function refreshProviders(settings) {
  const sources = Array.isArray(settings.customData) ? settings.customData : [];
  const providers = [];
  const errors = [];
  if (sources.length > maximumSources) errors.push('Too many CSS custom data sources');
  for (const source of sources.slice(0, maximumSources)) {
    try {
      providers.push(await loadData(source));
    } catch (error) {
      const name = typeof source === 'string' ? source : source?.name;
      errors.push(`CSS custom data ${name}: ${error.message}`);
    }
  }
  if (!activeProviders || providers.length !== activeProviders.length ||
      providers.some((provider, index) => provider !== activeProviders[index])) {
    for (const service of Object.values(services)) service.setDataProviders(true, providers);
    activeProviders = providers;
  }
  return errors;
}

function withStylesheet(doc, action) {
  const service = services[doc.languageId];
  if (!service) return null;
  const version = doc.version;
  const settings = settingsByDocument.get(doc.uri) ?? defaultSettings;
  const current = () => documents.get(doc.uri) === doc && doc.version === version &&
    (settingsByDocument.get(doc.uri) ?? defaultSettings) === settings;
  const next = providerQueue.then(async () => {
    if (!current()) return null;
    const errors = await refreshProviders(settings);
    if (!current()) return null;
    const stylesheet = parsedStylesheet(doc, service);
    const diagnostics = [
      ...errors.map(message => ({
        range: { start: { line: 0, character: 0 }, end: { line: 0, character: 0 } },
        severity: 2,
        source: 'CSS',
        message,
      })),
      ...service.doValidation(doc, stylesheet, settings),
    ];
    const state = JSON.stringify([version, diagnostics]);
    if (publishedDiagnostics.get(doc.uri) !== state) {
      publishedDiagnostics.set(doc.uri, state);
      await connection.sendDiagnostics({ uri: doc.uri, version, diagnostics });
    }
    if (!current() || !action) return null;
    const result = await action(service, stylesheet, settings);
    return current() ? result : null;
  });
  providerQueue = next.then(() => {}, () => {});
  return next;
}

function scheduleValidation(doc) {
  clearTimeout(pendingValidation.get(doc.uri));
  const timer = setTimeout(() => {
    pendingValidation.delete(doc.uri);
    void Promise.resolve(withStylesheet(doc)).catch(error => connection.console.error(error.message));
  }, 250);
  pendingValidation.set(doc.uri, timer);
}

connection.onDidChangeConfiguration(({ settings }) => {
  const doc = typeof settings?.uri === 'string' ? documents.get(settings.uri) : undefined;
  if (!doc) return;
  settingsByDocument.set(doc.uri, settings.stylesheet ?? defaultSettings);
  scheduleValidation(doc);
});

documents.onDidChangeContent(({ document }) => scheduleValidation(document));
documents.onDidClose(({ document }) => {
  const uri = document.uri;
  clearTimeout(pendingValidation.get(uri));
  pendingValidation.delete(uri);
  settingsByDocument.delete(uri);
  stylesheets.delete(uri);
  if (publishedDiagnostics.delete(uri)) void connection.sendDiagnostics({ uri, diagnostics: [] });
});

connection.onCompletion(({ textDocument, position }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? withStylesheet(doc, (service, sheet, settings) =>
    service.doComplete(doc, position, sheet, settings.completion)) : null;
});

connection.onHover(({ textDocument, position }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? withStylesheet(doc, (service, sheet, settings) =>
    service.doHover(doc, position, sheet, settings.hover)) : null;
});

// The CSS service uses the client's diagnostics to identify the rule and
// range to fix. Do not substitute unrelated diagnostics from validation.
connection.onCodeAction(onDocument(documents, [], (doc, { range, context }) =>
  withStylesheet(doc, (service, sheet) => service.doCodeActions2(doc, range, context, sheet))));

connection.onFoldingRanges(onDocument(documents, null, doc => {
  return Object.hasOwn(services, doc.languageId)
    ? services[doc.languageId].getFoldingRanges(doc, { rangeLimit: foldingRangeLimit }) : [];
}));

connection.onSelectionRanges(onDocument(documents, [], (doc, { positions }) => {
  if (!Object.hasOwn(services, doc.languageId)) return [];
  const service = services[doc.languageId];
  return service.getSelectionRanges(doc, positions, parsedStylesheet(doc, service));
}));

connection.onDocumentSymbol(onDocument(documents, [], doc => {
  if (!Object.hasOwn(services, doc.languageId)) return [];
  const service = services[doc.languageId];
  return service.findDocumentSymbols2(doc, parsedStylesheet(doc, service));
}));

connection.onDocumentHighlight(onDocument(documents, [], (doc, { position }) => {
  if (!Object.hasOwn(services, doc.languageId)) return [];
  const actual = doc.positionAt(doc.offsetAt(position));
  if (actual.line !== position.line || actual.character !== position.character) return [];
  // Like the CSS server, use the dialect's AST directly. Highlighting does not
  // need to refresh custom data or trigger another round of diagnostics.
  const service = services[doc.languageId];
  return service.findDocumentHighlights(doc, position, parsedStylesheet(doc, service));
}));

connection.onDefinition(({ textDocument, position }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? withStylesheet(doc, (service, sheet) =>
    service.findDefinition(doc, position, sheet)) : null;
});

connection.onReferences(({ textDocument, position, context }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? withStylesheet(doc, (service, sheet) =>
    stylesheetReferences(doc, position, service, sheet, context?.includeDeclaration !== false)) : [];
});

connection.onPrepareRename(({ textDocument, position }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? withStylesheet(doc, (service, sheet) =>
    prepareStylesheetRename(doc, position, service, sheet)) : null;
});

connection.onRenameRequest(({ textDocument, position, newName }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? withStylesheet(doc, (service, sheet) =>
    renameStylesheetTarget(doc, position, newName, service, sheet)) : null;
});

connection.onDocumentLinks(({ textDocument }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? withStylesheet(doc, (service, sheet) =>
    service.findDocumentLinks2(doc, sheet, workspaceDocumentContext(doc.uri, workspaceUri))) : [];
});

function formatStylesheet(textDocument, range, options) {
  const doc = documents.get(textDocument.uri);
  if (!doc) return [];
  return withStylesheet(doc, (service, _stylesheet, settings) => {
    const configuration = settings.format ?? {};
    if (configuration.enable === false) return [];
    const target = range ?? {
      start: { line: 0, character: 0 },
      end: doc.positionAt(doc.getText().length),
    };
    const edits = service.format(doc, target, { ...configuration, ...options });
    return edits.map(edit => trimFormattingEdit(doc, edit)).filter(Boolean);
  });
}

connection.onDocumentFormatting(({ textDocument, options }) =>
  formatStylesheet(textDocument, undefined, options));

connection.onDocumentRangeFormatting(({ textDocument, range, options }) =>
  formatStylesheet(textDocument, range, options));

connection.onDocumentColor(({ textDocument }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? withStylesheet(doc, (service, sheet) =>
    service.findDocumentColors(doc, sheet)) : [];
});

connection.onColorPresentation(({ textDocument, range, color }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? withStylesheet(doc, (service, sheet) =>
    service.getColorPresentations(doc, sheet, color, range)) : [];
});

documents.listen(connection);
connection.listen();
