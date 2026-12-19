import { open, realpath } from 'node:fs/promises';
import path from 'node:path';
import { setImmediate as yieldToRequests } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';
import { createConnection, LSPErrorCodes, ResponseError, TextDocuments, TextDocumentSyncKind } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { getCSSLanguageService } from 'vscode-css-languageservice';
import { getLanguageService, newHTMLDataProvider } from 'vscode-html-languageservice';
import { URI } from 'vscode-uri';
import { trimFormattingEdit } from './formatting_edits.mjs';
import { within, workspaceDocumentContext, workspaceFileSystem } from './workspace_files.mjs';
import { onDocument } from './document_requests.mjs';
import { getDocumentRegions, limitFolds } from './embedded_regions.mjs';
import {
  resolveScriptCompletion, scriptCompletions, scriptDiagnostics, scriptHighlights, scriptLocations,
  scriptFolds, scriptRename, scriptSelection, scriptSignatureHelp, scriptSymbols, verifyEmbeddedJavaScript,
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
let scriptsEnabled;
let embeddedCssEnabled;
let activeProviders;
let configureQueue = Promise.resolve();

function contextFor(uri) {
  return workspaceDocumentContext(uri, workspaceUri);
}

let foldingRangeLimit;
connection.onInitialize(async params => {
  foldingRangeLimit = params.capabilities.textDocument?.foldingRange?.rangeLimit ?? Number.MAX_VALUE;
  workspaceUri = params.rootUri ? URI.parse(params.rootUri) : undefined;
  workspacePath = workspaceUri?.scheme === 'file'
    ? await realpath(fileURLToPath(workspaceUri.toString())) : undefined;
  const serviceOptions = {
    clientCapabilities: params.capabilities,
    fileSystemProvider: workspaceFileSystem(workspacePath),
  };
  scriptsEnabled = params.initializationOptions?.embeddedLanguages?.javascript !== false;
  embeddedCssEnabled = params.initializationOptions?.embeddedLanguages?.css !== false;
  service = getLanguageService(serviceOptions);
  cssService = getCSSLanguageService(serviceOptions);
  return {
    capabilities: {
      positionEncoding: 'utf-16',
      textDocumentSync: TextDocumentSyncKind.Incremental,
      ...(params.capabilities.textDocument?.completion?.completionItem?.snippetSupport
        ? { completionProvider: { resolveProvider: true, triggerCharacters: ['.', ':', '<', '"', '=', '/'] } }
        : {}),
      definitionProvider: true,
      documentHighlightProvider: true,
      documentSymbolProvider: true,
      foldingRangeProvider: true,
      selectionRangeProvider: true,
      renameProvider: true,
      referencesProvider: true,
      signatureHelpProvider: { triggerCharacters: ['('] },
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
          if (!scriptsEnabled || !languages.includes(languageId) || settings.validate?.scripts === false ||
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
    if (!scriptsEnabled) return { isIncomplete: false, items: [] };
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
  if (!scriptsEnabled || (languageId !== 'javascript' && languageId !== 'typescript')) return item;
  const doc = documents.get(uri);
  if (!doc || doc.version !== version || !Number.isSafeInteger(offset) || offset < 0) return item;
  return resolveScriptCompletion(embeddedModel(doc).regions.getEmbeddedDocument(languageId), item);
});

// One dispatch boundary for all position-based embedded requests. Yield before
// touching the projection so cancellation, changes and closes can take effect.
function atPosition(empty, provide) {
  return async (params, token) => {
    const { textDocument, position } = params;
    const doc = documents.get(textDocument.uri);
    if (!doc) return empty;
    const version = doc.version;
    await yieldToRequests();
    if (token.isCancellationRequested) return new ResponseError(LSPErrorCodes.RequestCancelled, 'Request cancelled');
    if (documents.get(doc.uri) !== doc || doc.version !== version) return empty;
    // offsetAt clamps invalid positions to a possibly unrelated symbol.
    const actual = doc.positionAt(doc.offsetAt(position));
    if (actual.line !== position.line || actual.character !== position.character) return empty;
    const model = embeddedModel(doc);
    const language = model.regions.getLanguageAtPosition(position);
    if ((!scriptsEnabled && (language === 'javascript' || language === 'typescript')) ||
        (!embeddedCssEnabled && language === 'css')) return empty;
    return provide(doc, model, language, params);
  };
}

function forScript(empty, provide) {
  return atPosition(empty, (_, model, language, { position }) => {
    if (language !== 'javascript' && language !== 'typescript') return empty;
    return provide(model.regions.getEmbeddedDocument(language), position, model);
  });
}

function scriptTargets(references) {
  return forScript([], (script, position, model) =>
    scriptLocations(script, position, references)
      .filter(location => inEmbeddedMode(model, script.languageId, location.range)));
}

connection.onDefinition(scriptTargets(false));
connection.onReferences(scriptTargets(true));
connection.onSignatureHelp(forScript(null, scriptSignatureHelp));

connection.onDocumentHighlight(atPosition([], (doc, model, language, { position }) => {
  if (language === 'html') return service.findDocumentHighlights(doc, position, parsedDocument(doc));
  if (language === 'css') {
    const { css, stylesheet } = embeddedStyles(model);
    return cssService.findDocumentHighlights(css, position, stylesheet)
      .filter(entry => inEmbeddedMode(model, language, entry.range));
  }
  if (language === 'javascript' || language === 'typescript') {
    return scriptHighlights(model.regions.getEmbeddedDocument(language), position)
      .filter(entry => inEmbeddedMode(model, language, entry.range));
  }
  return [];
}));

connection.onFoldingRanges(onDocument(documents, null, doc => {
  const ranges = service.getFoldingRanges(doc, {});
  const model = embeddedModel(doc);
  // Bucket by containing block once. Re-scanning every fold for each script
  // or style tag becomes quadratic on pages with many embedded fragments.
  const blocks = model.regions.getLanguageRanges().filter(region =>
    !region.attributeValue && region.languageId && region.languageId !== 'html');
  const groups = new Map();
  for (const id of new Set(blocks.map(block => block.languageId))) {
    let folds;
    if (id === 'css' && embeddedCssEnabled) {
      folds = cssService.getFoldingRanges(embeddedStyles(model).css, {});
    } else if (scriptsEnabled && (id === 'javascript' || id === 'typescript')) {
      folds = scriptFolds(model.regions.getEmbeddedDocument(id));
    } else {
      continue;
    }
    for (const fold of folds) {
      let low = 0;
      let high = blocks.length;
      while (low < high) {
        const mid = (low + high) >>> 1;
        if (blocks[mid].end.line <= fold.endLine) low = mid + 1;
        else high = mid;
      }
      const block = blocks[low];
      if (block?.languageId !== id || fold.startLine < block.start.line) continue;
      if (!groups.has(block)) groups.set(block, []);
      groups.get(block).push(fold);
    }
  }
  for (const block of blocks) {
    for (const fold of groups.get(block) ?? []) ranges.push(fold);
  }
  return limitFolds(ranges, foldingRangeLimit);
}));

connection.onSelectionRanges(onDocument(documents, [], (doc, { positions }) => {
  const model = embeddedModel(doc);
  const scripts = new Map();
  return positions.map(position => {
    const host = service.getSelectionRanges(doc, [position])[0];
    const language = model.regions.getLanguageAtPosition(position);
    let inner;
    if (language === 'css' && embeddedCssEnabled) {
      const { css, stylesheet } = embeddedStyles(model);
      inner = cssService.getSelectionRanges(css, [position], stylesheet)[0];
    } else if (scriptsEnabled && (language === 'javascript' || language === 'typescript')) {
      if (!scripts.has(language)) scripts.set(language, model.regions.getEmbeddedDocument(language));
      inner = scriptSelection(scripts.get(language), position);
    } else if (language === 'html') {
      // The pinned provider includes the host range twice in HTML mode.
      return { range: host.range, parent: host };
    }
    if (!inner) return host;
    const start = doc.offsetAt(host.range.start);
    const end = doc.offsetAt(host.range.end);
    let top = inner;
    while (top.parent) {
      const left = doc.offsetAt(top.parent.range.start);
      const right = doc.offsetAt(top.parent.range.end);
      if (left < start || right > end || (left === start && right === end)) break;
      top = top.parent;
    }
    top.parent = host;
    return inner;
  });
}));

connection.onDocumentSymbol(async ({ textDocument }, token) => {
  const doc = documents.get(textDocument.uri);
  if (!doc) return [];
  const version = doc.version;
  const model = embeddedModel(doc);
  const symbols = [];
  // Keep the upstream mode order and flat SymbolInformation representation.
  for (const language of model.regions.getLanguagesInDocument()) {
    await yieldToRequests();
    if (token.isCancellationRequested) return new ResponseError(LSPErrorCodes.RequestCancelled, 'Request cancelled');
    if (documents.get(doc.uri) !== doc || doc.version !== version) return [];
    let entries;
    if (language === 'html') {
      entries = service.findDocumentSymbols(doc, parsedDocument(doc));
    } else if (language === 'css' && embeddedCssEnabled) {
      const { css, stylesheet } = embeddedStyles(model);
      entries = cssService.findDocumentSymbols(css, stylesheet).filter(symbol => symbol.name !== '__');
    } else if (scriptsEnabled && (language === 'javascript' || language === 'typescript')) {
      entries = scriptSymbols(model.regions.getEmbeddedDocument(language));
    }
    for (const entry of entries ?? []) symbols.push(entry);
  }
  return symbols;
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

connection.onRenameRequest(atPosition(null, (doc, model, language, { position, newName }) => {
  if (typeof newName !== 'string') return null;
  if (language === 'html') return service.doRename(doc, position, newName, parsedDocument(doc));
  if (language !== 'javascript' && language !== 'typescript') return null;
  const edits = scriptRename(model.regions.getEmbeddedDocument(language), position, newName);
  if (!edits?.every(edit => inEmbeddedMode(model, language, edit.range))) return null;
  return { changes: { [doc.uri]: edits } };
}));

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
