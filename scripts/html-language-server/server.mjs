import { open, opendir, realpath, stat } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createConnection, TextDocuments, TextDocumentSyncKind } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { FileType, getLanguageService, newHTMLDataProvider } from 'vscode-html-languageservice';
import { URI, Utils } from 'vscode-uri';

if (process.argv[2] === '--verify') process.exit(0);

const connection = createConnection(process.stdin, process.stdout);
const documents = new TextDocuments(TextDocument);
const maximumSources = 32;
const maximumSourceBytes = 1024 * 1024;
const modelCache = new Map();
const optionsByDocument = new Map();
const dataCache = new Map();
const problemsByDocument = new Map();
let workspacePath;
let workspaceUri;
let service;
let activeProviders;
let configureQueue = Promise.resolve();

function within(candidate, parent) {
  const relative = path.relative(parent, candidate);
  return relative === '' || (!path.isAbsolute(relative) &&
    relative !== '..' && !relative.startsWith('..' + path.sep));
}

async function workspaceFile(uri) {
  const candidate = await realpath(fileURLToPath(uri));
  if (!workspacePath || !within(candidate, workspacePath)) {
    throw new Error('Path is outside the HTML workspace folder');
  }
  return candidate;
}

function fileType(info) {
  if (info.isDirectory()) return FileType.Directory;
  if (info.isFile()) return FileType.File;
  if (info.isSymbolicLink()) return FileType.SymbolicLink;
  return FileType.Unknown;
}

const fileSystemProvider = {
  async stat(uri) {
    try {
      const info = await stat(await workspaceFile(uri));
      return { type: fileType(info), ctime: info.ctimeMs, mtime: info.mtimeMs, size: info.size };
    } catch {
      return { type: FileType.Unknown, ctime: 0, mtime: 0, size: 0 };
    }
  },
  async readDirectory(uri) {
    try {
      const directory = await opendir(await workspaceFile(uri));
      const entries = [];
      for await (const entry of directory) {
        entries.push([entry.name, fileType(entry)]);
        if (entries.length === 4096) break;
      }
      return entries;
    } catch {
      return [];
    }
  },
};

function contextFor(uri) {
  return {
    resolveReference(reference, base = uri) {
      if (/^[\w][\w\d+.-]*:/.test(reference)) return reference;
      if (reference.startsWith('/') && !reference.startsWith('//') && workspaceUri) {
        return Utils.resolvePath(workspaceUri, reference.slice(1)).toString(true);
      }
      if (reference.startsWith('//')) return new URL(reference, base).toString();
      const parsed = URI.parse(base);
      return Utils.resolvePath(parsed.path.endsWith('/') ? parsed : Utils.dirname(parsed), reference)
        .toString(true);
    },
  };
}

connection.onInitialize(async params => {
  workspaceUri = params.rootUri ? URI.parse(params.rootUri) : undefined;
  workspacePath = workspaceUri?.scheme === 'file'
    ? await realpath(fileURLToPath(workspaceUri.toString())) : undefined;
  service = getLanguageService({ clientCapabilities: params.capabilities, fileSystemProvider });
  return {
    capabilities: {
      positionEncoding: 'utf-16',
      textDocumentSync: TextDocumentSyncKind.Incremental,
      ...(params.capabilities.textDocument?.completion?.completionItem?.snippetSupport
        ? { completionProvider: { triggerCharacters: ['.', ':', '<', '"', '=', '/'] } }
        : {}),
      hoverProvider: true,
      documentLinkProvider: { resolveProvider: false },
    },
  };
});

function parsedDocument(doc) {
  const cached = modelCache.get(doc.uri);
  if (cached?.version === doc.version) return cached.model;
  if (modelCache.size >= 10) modelCache.delete(modelCache.keys().next().value);
  const model = service.parseHTMLDocument(doc);
  modelCache.set(doc.uri, { version: doc.version, model });
  return model;
}

async function loadData(source) {
  const name = typeof source === 'string' ? source : source?.name;
  const base = typeof source === 'string' ? workspacePath : source?.base;
  if (typeof name !== 'string' || !name || path.isAbsolute(name) ||
      /^[\w][\w\d+.-]*:/.test(name) || typeof base !== 'string' ||
      !path.isAbsolute(base)) {
    throw new Error('Expected a relative HTML data file in a workspace configuration directory');
  }
  const directory = await realpath(base);
  const filePath = await realpath(path.resolve(directory, name));
  if (!within(filePath, directory)) {
    throw new Error('HTML data file is outside its configuration directory');
  }
  const uri = URI.file(filePath).toString();
  const file = await open(filePath, 'r');
  try {
    const info = await file.stat();
    if (!info.isFile() || info.size > maximumSourceBytes) {
      throw new Error('Expected a regular HTML data file up to 1 MiB');
    }
    const mark = [info.ino, info.size, info.mtimeMs, info.ctimeMs].join(':');
    const cached = dataCache.get(filePath);
    if (cached?.mark === mark) return cached.provider;
    const bytes = Buffer.alloc(info.size + 1);
    const { bytesRead } = await file.read(bytes, 0, bytes.length, 0);
    if (bytesRead > info.size) throw new Error('HTML data file changed while being read');
    const raw = JSON.parse(bytes.toString('utf-8', 0, bytesRead).replace(/^\uFEFF/, ''));
    if (raw === null || ![1, 1.1].includes(raw.version) ||
        ['tags', 'globalAttributes', 'valueSets'].some(key =>
          raw[key] !== undefined && (!Array.isArray(raw[key]) ||
            raw[key].some(item => typeof item?.name !== 'string')))) {
      throw new Error('Invalid HTML custom data schema');
    }
    const provider = newHTMLDataProvider(uri, raw);
    if (dataCache.size >= maximumSources) dataCache.delete(dataCache.keys().next().value);
    dataCache.set(filePath, { mark, provider });
    return provider;
  } finally {
    await file.close();
  }
}

async function runWithData(doc, settings, action) {
  const next = configureQueue.then(async () => {
    const providers = [];
    const errors = [];
    const sources = Array.isArray(settings.customData) ? settings.customData : [];
    if (sources.length > maximumSources) errors.push('Too many HTML custom data sources');
    for (const source of new Set(sources.slice(0, maximumSources))) {
      try {
        providers.push(await loadData(source));
      } catch (error) {
        errors.push(`HTML custom data ${typeof source === 'string' ? source : source?.name}: ${error.message}`);
      }
    }
    const problemState = JSON.stringify([errors.length ? doc.version : null, errors]);
    if (problemState !== problemsByDocument.get(doc.uri) && documents.get(doc.uri) === doc) {
      problemsByDocument.set(doc.uri, problemState);
      await connection.sendDiagnostics({
        uri: doc.uri,
        version: doc.version,
        diagnostics: errors.map(message => ({
          range: { start: { line: 0, character: 0 }, end: { line: 0, character: 0 } },
          severity: 2,
          source: 'HTML',
          message,
        })),
      });
    }
    if (!activeProviders || providers.length !== activeProviders.length ||
        providers.some((provider, index) => provider !== activeProviders[index])) {
      service.setDataProviders(true, providers);
      activeProviders = providers;
    }
    return action();
  });
  configureQueue = next.then(() => {}, () => {});
  return next;
}

connection.onDidChangeConfiguration(({ settings }) => {
  const doc = typeof settings?.uri === 'string' ? documents.get(settings.uri) : undefined;
  if (!doc) return;
  const options = settings.html ?? {};
  optionsByDocument.set(doc.uri, options);
  void runWithData(doc, options, () => {}).catch(error => connection.console.error(error.message));
});

documents.onDidClose(({ document }) => {
  modelCache.delete(document.uri);
  optionsByDocument.delete(document.uri);
  if (problemsByDocument.delete(document.uri)) {
    void connection.sendDiagnostics({ uri: document.uri, diagnostics: [] });
  }
});

connection.onCompletion(({ textDocument, position }) => {
  const doc = documents.get(textDocument.uri);
  if (!doc) return null;
  const settings = optionsByDocument.get(doc.uri) ?? {};
  return runWithData(doc, settings, () => service.doComplete2(
    doc, position, parsedDocument(doc), contextFor(doc.uri), {
      ...settings.suggest,
      hideAutoCompleteProposals: settings.autoClosingTags === true,
      attributeDefaultValue: settings.attributeDefaultValue ?? 'doublequotes',
    },
  ));
});

connection.onHover(({ textDocument, position }) => {
  const doc = documents.get(textDocument.uri);
  if (!doc) return null;
  const settings = optionsByDocument.get(doc.uri) ?? {};
  return runWithData(doc, settings, () =>
    service.doHover(doc, position, parsedDocument(doc), settings.hover));
});

connection.onDocumentLinks(({ textDocument }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? service.findDocumentLinks(doc, contextFor(doc.uri)) : [];
});

documents.listen(connection);
connection.listen();
