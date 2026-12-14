import { open, opendir, realpath, stat } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createConnection, TextDocuments, TextDocumentSyncKind } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { getCSSLanguageService } from 'vscode-css-languageservice';
import { FileType, getLanguageService, newHTMLDataProvider } from 'vscode-html-languageservice';
import { URI, Utils } from 'vscode-uri';
import { getDocumentRegions } from './embedded_regions.mjs';
import {
  resolveScriptCompletion, scriptCompletions, scriptDiagnostics, verifyEmbeddedJavaScript,
} from './embedded_javascript.mjs';

if (process.argv[2] === '--verify') {
  verifyEmbeddedJavaScript();
  process.exit(0);
}

const connection = createConnection(process.stdin, process.stdout);
const documents = new TextDocuments(TextDocument);
const maximumSources = 32;
const maximumSourceBytes = 1024 * 1024;
const modelCache = new Map();
const embeddedCache = new Map();
const defaultOptions = Object.freeze({});
const validationTimers = new Map();
const dataProblems = new Map();
const embeddedProblems = new Map();
const optionsByDocument = new Map();
const dataCache = new Map();
const problemsByDocument = new Map();
let workspacePath;
let workspaceUri;
let service;
let cssService;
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
  const serviceOptions = { clientCapabilities: params.capabilities, fileSystemProvider };
  service = getLanguageService(serviceOptions);
  cssService = getCSSLanguageService(serviceOptions);
  return {
    capabilities: {
      positionEncoding: 'utf-16',
      textDocumentSync: TextDocumentSyncKind.Incremental,
      ...(params.capabilities.textDocument?.completion?.completionItem?.snippetSupport
        ? { completionProvider: { resolveProvider: true, triggerCharacters: ['.', ':', '<', '"', '=', '/'] } }
        : {}),
      hoverProvider: true,
      colorProvider: true,
      linkedEditingRangeProvider: true,
      documentFormattingProvider: true,
      documentRangeFormattingProvider: true,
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

function embeddedModel(doc) {
  const cached = embeddedCache.get(doc.uri);
  if (cached?.version === doc.version) return cached;
  if (embeddedCache.size >= 10) embeddedCache.delete(embeddedCache.keys().next().value);
  const model = { version: doc.version, regions: getDocumentRegions(service, doc) };
  embeddedCache.set(doc.uri, model);
  return model;
}

function embeddedStyles(model) {
  if (!model.css) {
    const css = model.regions.getEmbeddedDocument('css');
    model.css = { css, stylesheet: cssService.parseStylesheet(css) };
  }
  return model.css;
}

function inEmbeddedMode(model, languageId, range) {
  return model.regions.getLanguageAtPosition(range.start) === languageId &&
    model.regions.getLanguageRanges(range).every(region => region.languageId === languageId);
}

function publishProblems(doc, version) {
  if (documents.get(doc.uri) !== doc || doc.version !== version) return;
  const settings = optionsByDocument.get(doc.uri) ?? defaultOptions;
  const custom = dataProblems.get(doc.uri);
  const embedded = embeddedProblems.get(doc.uri);
  const diagnostics = [
    ...(custom?.settings === settings ? custom.diagnostics : []),
    ...(embedded?.version === version && embedded.settings === settings ? embedded.diagnostics : []),
  ];
  const state = JSON.stringify([version, diagnostics]);
  if (problemsByDocument.get(doc.uri) === state) return;
  problemsByDocument.set(doc.uri, state);
  return connection.sendDiagnostics({ uri: doc.uri, version, diagnostics });
}

function scheduleValidation(doc) {
  clearTimeout(validationTimers.get(doc.uri));
  const version = doc.version;
  const timer = setTimeout(async () => {
    validationTimers.delete(doc.uri);
    if (documents.get(doc.uri) !== doc || doc.version !== version) return;
    const settings = optionsByDocument.get(doc.uri) ?? defaultOptions;
    const diagnostics = [];
    try {
      if (doc.languageId === 'html') {
        const model = embeddedModel(doc);
        const languages = model.regions.getLanguagesInDocument();
        if (languages.includes('css') && settings.validate?.styles !== false) {
          const { css, stylesheet } = embeddedStyles(model);
          diagnostics.push(...cssService.doValidation(css, stylesheet, settings.css)
            .filter(problem => inEmbeddedMode(model, 'css', problem.range)));
        }
        for (const languageId of ['javascript', 'typescript']) {
          if (!languages.includes(languageId) || settings.validate?.scripts === false ||
              (languageId === 'typescript' && settings.validate)) continue;
          for (const script of model.regions.getEmbeddedDocuments(languageId)) {
            diagnostics.push(...scriptDiagnostics(script)
              .filter(problem => inEmbeddedMode(model, languageId, problem.range)));
          }
        }
      }
    } catch (error) {
      connection.console.error(`HTML diagnostics for ${doc.uri}: ${error.message}`);
    }
    embeddedProblems.set(doc.uri, { version, settings, diagnostics });
    try {
      await publishProblems(doc, version);
    } catch (error) {
      connection.console.error(`HTML failed to publish diagnostics for ${doc.uri}: ${error.message}`);
    }
  }, 250);
  validationTimers.set(doc.uri, timer);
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
  const version = doc.version;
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
    if (documents.get(doc.uri) === doc && doc.version === version &&
        (optionsByDocument.get(doc.uri) ?? defaultOptions) === settings) {
      dataProblems.set(doc.uri, {
        settings,
        diagnostics: errors.map(message => ({
          range: { start: { line: 0, character: 0 }, end: { line: 0, character: 0 } },
          severity: 2,
          source: 'HTML',
          message,
        })),
      });
      await publishProblems(doc, version);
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
  scheduleValidation(doc);
  void runWithData(doc, options, () => {}).catch(error => connection.console.error(error.message));
});

documents.onDidChangeContent(({ document }) => scheduleValidation(document));
documents.onDidClose(({ document }) => {
  clearTimeout(validationTimers.get(document.uri));
  validationTimers.delete(document.uri);
  dataProblems.delete(document.uri);
  embeddedProblems.delete(document.uri);
  embeddedCache.delete(document.uri);
  modelCache.delete(document.uri);
  optionsByDocument.delete(document.uri);
  if (problemsByDocument.delete(document.uri)) {
    void connection.sendDiagnostics({ uri: document.uri, diagnostics: [] });
  }
});

connection.onCompletion(({ textDocument, position }) => {
  const doc = documents.get(textDocument.uri);
  if (!doc) return null;
  const settings = optionsByDocument.get(doc.uri) ?? defaultOptions;
  const model = embeddedModel(doc);
  const languageId = model.regions.getLanguageAtPosition(position);
  if (languageId === 'css') {
    const { css, stylesheet } = embeddedStyles(model);
    return cssService.doComplete2(css, position, stylesheet, contextFor(doc.uri), settings.css?.completion);
  }
  if (languageId === 'javascript' || languageId === 'typescript') {
    return scriptCompletions(model.regions.getEmbeddedDocument(languageId), position);
  }
  if (languageId !== 'html') return { isIncomplete: true, items: [] };
  return runWithData(doc, settings, () => service.doComplete2(
    doc, position, parsedDocument(doc), contextFor(doc.uri), {
      ...settings.suggest,
      hideAutoCompleteProposals: settings.autoClosingTags === true,
      attributeDefaultValue: settings.attributeDefaultValue ?? 'doublequotes',
    },
  ));
});

connection.onCompletionResolve(item => {
  const { languageId, uri, version, offset } = item.data ?? {};
  if (languageId !== 'javascript' && languageId !== 'typescript') return item;
  const doc = documents.get(uri);
  if (!doc || doc.version !== version || !Number.isSafeInteger(offset) || offset < 0) return item;
  return resolveScriptCompletion(embeddedModel(doc).regions.getEmbeddedDocument(languageId), item);
});

connection.onDocumentColor(({ textDocument }) => {
  const doc = documents.get(textDocument.uri);
  if (!doc) return [];
  const model = embeddedModel(doc);
  if (!model.regions.getLanguagesInDocument().includes('css')) return [];
  const { css, stylesheet } = embeddedStyles(model);
  return cssService.findDocumentColors(css, stylesheet)
    .filter(color => inEmbeddedMode(model, 'css', color.range));
});

connection.onColorPresentation(({ textDocument, color, range }) => {
  const doc = documents.get(textDocument.uri);
  if (!doc) return [];
  const model = embeddedModel(doc);
  if (!inEmbeddedMode(model, 'css', range)) return [];
  const { css, stylesheet } = embeddedStyles(model);
  return cssService.getColorPresentations(css, stylesheet, color, range);
});

connection.onHover(({ textDocument, position }) => {
  const doc = documents.get(textDocument.uri);
  if (!doc) return null;
  const settings = optionsByDocument.get(doc.uri) ?? defaultOptions;
  const model = embeddedModel(doc);
  if (model.regions.getLanguageAtPosition(position) === 'css') {
    const { css, stylesheet } = embeddedStyles(model);
    return cssService.doHover(css, position, stylesheet, settings.css?.hover);
  }
  return runWithData(doc, settings, () =>
    service.doHover(doc, position, parsedDocument(doc), settings.hover));
});

connection.onDocumentLinks(({ textDocument }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? service.findDocumentLinks(doc, contextFor(doc.uri)) : [];
});

connection.languages.onLinkedEditingRange(({ textDocument, position }) => {
  const doc = documents.get(textDocument.uri);
  if (!doc || position.character === 0) return null;
  const ranges = service.findLinkedEditingRanges(doc, position, parsedDocument(doc));
  return ranges ? { ranges } : null;
});

connection.onRequest('html/autoInsert', ({ textDocument, position, kind }) => {
  const doc = documents.get(textDocument.uri);
  if (!doc || kind !== 'autoClose') return null;
  const settings = optionsByDocument.get(doc.uri) ?? {};
  if (settings.autoClosingTags === false) return null;
  const preceding = doc.getText().charAt(doc.offsetAt(position) - 1);
  if (preceding !== '>' && preceding !== '/') return null;
  return service.doTagComplete(doc, position, parsedDocument(doc));
});

function insideCharacter(text, offset) {
  const unit = text.charCodeAt(offset);
  return (unit >= 0xdc00 && unit <= 0xdfff) ||
    (text[offset] === '\n' && text[offset - 1] === '\r');
}

function trimFormattingEdit(doc, edit) {
  const original = doc.getText(edit.range);
  const replacement = edit.newText;
  if (original === replacement) return null;
  const limit = Math.min(original.length, replacement.length);
  let prefix = 0;
  while (prefix < limit && original[prefix] === replacement[prefix]) prefix++;
  if (insideCharacter(original, prefix) || insideCharacter(replacement, prefix)) prefix--;
  let suffix = 0;
  while (suffix < limit - prefix &&
    original[original.length - 1 - suffix] === replacement[replacement.length - 1 - suffix]) {
    suffix++;
  }
  if (insideCharacter(original, original.length - suffix) ||
    insideCharacter(replacement, replacement.length - suffix)) suffix--;

  const offset = doc.offsetAt(edit.range.start);
  return {
    range: {
      start: doc.positionAt(offset + prefix),
      end: doc.positionAt(offset + original.length - suffix),
    },
    newText: replacement.slice(prefix, replacement.length - suffix),
  };
}

function formatHtml(doc, range, options) {
  const configuration = optionsByDocument.get(doc.uri)?.format ?? {};
  if (configuration.enable === false) return [];
  const content = doc.getText();
  const endOffset = doc.offsetAt(range.end);
  if (range.end.character === 0 && range.end.line > 0 && endOffset !== content.length) {
    const previousLine = doc.offsetAt({ line: range.end.line - 1, character: 0 });
    let end = endOffset;
    while (end > previousLine && (content[end - 1] === '\r' || content[end - 1] === '\n')) {
      end--;
    }
    range = { start: range.start, end: doc.positionAt(end) };
  }

  // The HTML formatter leaves script content for the embedded formatter.
  const contentUnformatted = configuration.contentUnformatted
    ? configuration.contentUnformatted + ',script' : 'script';
  const edits = service.format(doc, range, { ...configuration, ...options, contentUnformatted });
  if (options.insertFinalNewline && endOffset === content.length &&
      !TextDocument.applyEdits(doc, edits).endsWith('\n')) {
    const end = doc.positionAt(content.length);
    edits.push({ range: { start: end, end }, newText: '\n' });
  }
  // The formatter returns broad replacements. Keep unchanged boundaries so
  // the editor can map a range selection through the actual changed text.
  return edits.map((edit) => trimFormattingEdit(doc, edit)).filter(Boolean);
}

connection.onDocumentFormatting(({ textDocument, options }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? formatHtml(doc, {
    start: { line: 0, character: 0 },
    end: doc.positionAt(doc.getText().length),
  }, options) : [];
});

connection.onDocumentRangeFormatting(({ textDocument, range, options }) => {
  const doc = documents.get(textDocument.uri);
  return doc ? formatHtml(doc, range, options) : [];
});

documents.listen(connection);
connection.listen();
