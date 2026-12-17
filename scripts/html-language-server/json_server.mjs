import {
  activationFixes, extensionAssociations, extensionCompletions,
  extensionDiagnostics, extensionSchema, localization,
} from './extension_editing.mjs';
import { createHash } from 'node:crypto';
import { realpath } from 'node:fs/promises';
import { fileURLToPath } from 'node:url';
import { onDocument } from './document_requests.mjs';
import { createConnection, TextDocuments, TextDocumentSyncKind } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { getLanguageService } from 'vscode-json-languageservice';
import { URI, Utils } from 'vscode-uri';
import { packageSchemas, projectConfigurationSchemas } from './configuration_schemas.mjs';
import { createLocalSchemaFiles } from './json_schema_files.mjs';
import { createRemoteSchemas } from './json_remote_schema.mjs';

if (process.argv[2] === '--verify') {
  if (typeof getLanguageService({}).doValidation !== 'function') {
    throw new Error('The JSON language service is incomplete');
  }
  process.exit(0);
}

// Windows holds a process's working directory open. Resolve workspace files
// from the initialized root without holding a settings or workspace folder.
if (process.platform === 'win32') {
  process.chdir(fileURLToPath(new URL('.', import.meta.url)));
}

const connection = createConnection(process.stdin, process.stdout);
const documents = new TextDocuments(TextDocument);
const defaultSettings = Object.freeze({});
const maximumCachedSchemaResources = 128;
const settingsByDocument = new Map();
const configurationServices = new Map();
const models = new Map();
const pendingValidation = new Map();
const queuedValidation = new Set();
const pendingSchemaChanges = new Set();
const published = new Map();
let workspace;
let capabilities;
let provider;
let revision = 0;
let schemaQueue = Promise.resolve();
let schemaRefreshQueued = false;
let closed = false;

function enqueueSchema(operation) {
  const next = schemaQueue.then(operation);
  schemaQueue = next.then(() => {}, () => {});
  return next;
}

function expandMatch(pattern, folder) {
  if (!folder) return pattern;
  const exclusion = pattern.startsWith('!') ? '!' : '';
  const value = pattern.slice(exclusion.length);
  const variable = '$' + '{workspaceFolder}/';
  if (!value.startsWith(variable)) return pattern;
  const prefix = URI.parse(folder).path
    .replace(/^\/[A-Z]:/, drive => drive.toLowerCase())
    .replace(/[#?]/g, value => encodeURIComponent(value))
    .replace(/\/$/, '')
    // The schema service's glob parser preserves hexadecimal regex escapes.
    .replace(/[*?{}[\],\\]/g, value => '\\x' + value.charCodeAt(0).toString(16));
  return exclusion + prefix + '/' + value.slice(variable.length);
}

function schemaConfigurations(entries) {
  if (!Array.isArray(entries)) return [];
  return entries.slice(0, 32).flatMap((entry, index) => {
    if (!entry || typeof entry !== 'object') return [];
    const schema = entry.schema;
    const hasSchema = typeof schema === 'boolean' ||
      (schema && typeof schema === 'object' && !Array.isArray(schema));
    const uri = typeof entry.url === 'string' && entry.url
      ? entry.url
      : hasSchema
        ? typeof schema?.id === 'string'
          ? schema.id
          : 'vscode://schemas/custom/' + index
        : undefined;
    if (!uri) return [];
    const folder = typeof entry.workspaceFolder === 'string' ? entry.workspaceFolder : undefined;
    const fileMatch = Array.isArray(entry.fileMatch)
      ? entry.fileMatch.filter(pattern => typeof pattern === 'string')
        .map(pattern => expandMatch(pattern, folder))
      : undefined;
    return [{
      uri,
      fileMatch,
      folderUri: typeof entry.folderUri === 'string' ? entry.folderUri : undefined,
      ...(hasSchema ? { schema } : {}),
    }];
  });
}

function invalidateSchemas(uris) {
  if (closed || !uris.length) return;
  for (const uri of uris) {
    if (pendingSchemaChanges.size === 128) break;
    pendingSchemaChanges.add(uri);
  }
  revision++;
  if (schemaRefreshQueued) return;
  schemaRefreshQueued = true;
  void enqueueSchema(() => {
    schemaRefreshQueued = false;
    if (closed) return;
    // Resolving references can mutate the native schema tree. Reset cached
    // schemas between operations so combined and explicit schemas see the same values.
    for (const uri of pendingSchemaChanges) provider.service.resetSchema(uri);
    pendingSchemaChanges.clear();
    for (const doc of documents.all()) scheduleValidation(doc);
  }).catch(error => connection.console.error(error.message));
}

function configureSchemas(configuration, force = false) {
  const schemas = [
    ...packageSchemas(configuration.packageSchemas !== false),
    ...extensionAssociations(),
    ...schemaConfigurations(configuration.schemas),
  ];
  const key = JSON.stringify([schemas, configuration.remoteSchemas]);
  if (!force && provider?.key === key) return;
  provider?.close();
  const files = createLocalSchemaFiles(workspace, schemas, invalidateSchemas);
  const remote = createRemoteSchemas(configuration.remoteSchemas, schemas, () => {
    if (closed) return;
    configureSchemas(configuration, true);
    for (const doc of documents.all()) scheduleValidation(doc);
  });
  const service = getLanguageService({
    schemaRequestService: uri => /^https?:/i.test(uri)
      ? remote.getContent(uri) : Promise.resolve(extensionSchema(uri) ?? files.getContent(uri)),
    workspaceContext: {
      resolveRelativePath(reference, source) {
        if (/^https?:/i.test(source)) return remote.resolveRelativePath(reference, source) ?? reference;
        return Utils.resolvePath(Utils.dirname(URI.parse(source)), reference).toString();
      },
    },
    clientCapabilities: capabilities,
  });
  service.configure({ validate: true, allowComments: true, schemas: structuredClone(schemas) });
  provider = {
    key, service, schemas, remote, resources: new Set(),
    close() {
      files.close();
      remote.close();
    },
  };
  revision++;
}

connection.onInitialize(async params => {
  if (!params.rootUri) throw new Error('The JSON language service requires a workspace folder');
  workspace = await realpath(fileURLToPath(params.rootUri));
  capabilities = params.capabilities;
  configureSchemas(defaultSettings);
  return {
    capabilities: {
      positionEncoding: 'utf-16',
      textDocumentSync: TextDocumentSyncKind.Incremental,
      ...(capabilities.textDocument?.completion?.completionItem?.snippetSupport
        ? { completionProvider: { resolveProvider: false, triggerCharacters: ['"', ':'] } }
        : {}),
      hoverProvider: true,
      colorProvider: {},
      documentLinkProvider: {},
      definitionProvider: true,
      documentSymbolProvider: true,
      foldingRangeProvider: true,
      selectionRangeProvider: true,
      referencesProvider: true,
      codeActionProvider: { codeActionKinds: ['quickfix'] },
      documentFormattingProvider: true,
      documentRangeFormattingProvider: true,
    },
  };
});

function parsedDocument(doc, service) {
  const cached = models.get(doc.uri);
  if (cached?.version === doc.version) return cached.model;
  const model = service.parseJSONDocument(doc);
  if (models.size >= 10) models.delete(models.keys().next().value);
  models.set(doc.uri, { version: doc.version, model });
  return model;
}

function prepareSchema(doc, service) {
  const model = parsedDocument(doc, service);
  if (service !== provider.service) return model;
  const ids = service.getLanguageStatus(doc, model).schemas;
  const resource = ids.length > 1 ? doc.uri : ids[0];
  const newResource = resource && !provider.resources.has(resource);
  if (provider.remote.refreshNeeded ||
    (newResource && provider.resources.size === maximumCachedSchemaResources)) {
    // Rotate native schema handles and their redirect bases between operations.
    service.configure({
      validate: true, allowComments: true, schemas: structuredClone(provider.schemas),
    });
    provider.resources.clear();
    provider.remote.resetResolved();
  }
  if (resource) provider.resources.add(resource);
  return model;
}

function documentState(uri) {
  const document = documents.get(uri);
  if (closed || !document || !['json', 'jsonc', 'snippets'].includes(document.languageId)) {
    return null;
  }
  const settings = settingsByDocument.get(uri) ?? defaultSettings;
  const version = document.version;
  const generation = revision;
  return {
    document,
    settings,
    version,
    service: configurationServices.get(settings.configurationKey) ?? provider.service,
    current: () => documents.get(uri) === document && document.version === version &&
      revision === generation && (settingsByDocument.get(uri) ?? defaultSettings) === settings,
  };
}

function scheduleValidation(doc) {
  clearTimeout(pendingValidation.get(doc.uri));
  const timer = setTimeout(() => {
    pendingValidation.delete(doc.uri);
    if (queuedValidation.has(doc.uri)) return;
    queuedValidation.add(doc.uri);
    void enqueueSchema(async () => {
      queuedValidation.delete(doc.uri);
      await validate(doc.uri);
    }).catch(error => connection.console.error(error.message));
  }, 170);
  pendingValidation.set(doc.uri, timer);
}

function configurationKey(configuration) {
  const { key, uri, schema, kind, contributions } = configuration ?? {};
  if (typeof key !== 'string' || key.length > 128 ||
    typeof uri !== 'string' || !uri.startsWith('vscode://schemas/') ||
    (!['tasks', 'launch', 'snippets', 'global-snippets'].includes(kind) &&
      (!schema || typeof schema !== 'object' || Array.isArray(schema)))) return undefined;
  // Windows sharing a root can observe the same profile revision at different times.
  const digest = createHash('sha256').update(JSON.stringify([uri, schema, kind, contributions])).digest('hex');
  const identity = key + ':' + digest;
  if (!configurationServices.has(identity)) {
    const service = getLanguageService({ clientCapabilities: capabilities });
    service.configure({
      validate: true, allowComments: true,
      schemas: projectConfigurationSchemas(kind, uri, schema, contributions),
    });
    configurationServices.set(identity, service);
  }
  return identity;
}

function pruneConfigurationServices() {
  const active = new Set([...settingsByDocument.values()].map(settings => settings.configurationKey));
  for (const key of configurationServices.keys()) {
    if (!active.has(key)) configurationServices.delete(key);
  }
}

async function validate(uri) {
  const state = documentState(uri);
  if (!state) return;
  const { document, settings, service, version } = state;
  const jsonc = document.languageId === 'jsonc';
  const settingsSchema = settings.configurationKey !== undefined;
  let diagnostics = settings.validate === false || document.getText().length === 0
    ? []
    : await service.doValidation(document, prepareSchema(document, service), {
      comments: jsonc || settingsSchema ? 'ignore' : 'error',
      trailingCommas: settingsSchema ? 'ignore' : jsonc ? 'warning' : 'error',
    });
  if (!state.current()) return;
  if (settings.remoteSchemas?.enabled === false) {
    diagnostics = diagnostics.filter(diagnostic => !(Number.isInteger(diagnostic.code) && diagnostic.code >= 65536));
  }
  diagnostics = diagnostics.concat(extensionDiagnostics(document));
  const signature = JSON.stringify([version, diagnostics]);
  if (published.get(uri) === signature) return;
  published.set(uri, signature);
  await connection.sendDiagnostics({ uri, version, diagnostics });
}

connection.onDidChangeConfiguration(({ settings }) => {
  const document = typeof settings?.uri === 'string' ? documents.get(settings.uri) : undefined;
  if (!document) return;
  const previous = provider;
  const { configurationSchema, ...configuration } = settings.json ?? defaultSettings;
  const key = configurationKey(configurationSchema);
  settingsByDocument.set(document.uri, { ...configuration, configurationKey: key });
  pruneConfigurationServices();
  if (!key) configureSchemas(configuration);
  if (provider === previous) scheduleValidation(document);
  else for (const doc of documents.all()) scheduleValidation(doc);
});

connection.onDidChangeWatchedFiles(({ changes }) =>
  invalidateSchemas(changes.map(change => change.uri)));
connection.onNotification('json/schemaContent', uri => {
  if (typeof uri === 'string' && /^https?:/i.test(uri)) invalidateSchemas([uri]);
});

documents.onDidChangeContent(({ document }) => scheduleValidation(document));
documents.onDidClose(({ document }) => {
  const uri = document.uri;
  clearTimeout(pendingValidation.get(uri));
  pendingValidation.delete(uri);
  settingsByDocument.delete(uri);
  pruneConfigurationServices();
  models.delete(uri);
  if (published.delete(uri)) void connection.sendDiagnostics({ uri, diagnostics: [] });
  if (documents.all().length === 0) {
    provider.close();
    provider = undefined;
    configureSchemas(defaultSettings);
  }
});

function readSchemaFeature(uri, token, request) {
  const state = documentState(uri);
  if (!state) return null;
  const current = () => !closed && state.current() && !token.isCancellationRequested;
  return enqueueSchema(async () => {
    if (!current()) return null;
    const { document, service } = state;
    const result = await request(service, document, prepareSchema(document, service));
    return current() ? result : null;
  });
}

connection.onDocumentColor(async ({ textDocument }, token) =>
  await readSchemaFeature(textDocument.uri, token, (service, doc, model) => {
    const key = doc.languageId === 'jsonc' ? 'jsoncColorDecoratorLimit' : 'jsonColorDecoratorLimit';
    const limit = settingsByDocument.get(doc.uri)?.[key];
    const resultLimit = Math.trunc(Math.max(0, limit || Number.MAX_VALUE));
    return service.findDocumentColors(doc, model, { resultLimit });
  }) ?? []);

// Both operations are local to the parsed document. In particular, a $ref
// should never cause a schema or target URL to be fetched for navigation.
connection.onColorPresentation(onDocument(documents, [], (doc, { color, range }) => {
  const state = documentState(doc.uri);
  if (!state) return [];
  const { service } = state;
  return service.getColorPresentations(doc, parsedDocument(doc, service), color, range);
}));

connection.onDocumentLinks(onDocument(documents, [], doc => {
  const state = documentState(doc.uri);
  if (!state) return [];
  const { service } = state;
  return service.findLinks(doc, parsedDocument(doc, service));
}));

connection.onFoldingRanges(onDocument(documents, null, doc => {
  const key = doc.languageId === 'jsonc' ? 'jsoncFoldingLimit' : 'jsonFoldingLimit';
  const configured = settingsByDocument.get(doc.uri)?.[key];
  const limit = configured || capabilities.textDocument?.foldingRange?.rangeLimit || Number.MAX_VALUE;
  return provider.service.getFoldingRanges(doc, { rangeLimit: Math.trunc(Math.max(0, limit)) });
}));

connection.onSelectionRanges(onDocument(documents, [], (doc, { positions }) => {
  const service = provider.service;
  return service.getSelectionRanges(doc, positions, parsedDocument(doc, service));
}));

connection.onDocumentSymbol(onDocument(documents, [], doc => {
  if (closed) return [];
  // An outline only needs syntax. Avoid schema resolution or any network I/O.
  const service = provider.service;
  const model = parsedDocument(doc, service);
  const limit = settingsByDocument.get(doc.uri)?.resultLimit;
  const options = { resultLimit: Math.trunc(Math.max(0, limit || Number.MAX_VALUE)) };
  return capabilities.textDocument?.documentSymbol?.hierarchicalDocumentSymbolSupport
    ? service.findDocumentSymbols2(doc, model, options)
    : service.findDocumentSymbols(doc, model, options);
}));

connection.onCompletion(({ textDocument, position }, token) =>
  readSchemaFeature(textDocument.uri, token, async (service, doc, model) =>
    extensionCompletions(doc, position, await service.doComplete(doc, position, model))));

async function packageLocations(params, token, mode) {
  const state = documentState(params.textDocument.uri);
  if (!state || token.isCancellationRequested) return [];
  const results = await localization(state.document, params.position, [workspace], documents, mode,
    params.context?.includeDeclaration);
  return state.current() && !token.isCancellationRequested ? results : [];
}

connection.onDefinition((params, token) => packageLocations(params, token, 'definition'));
connection.onReferences((params, token) => packageLocations(params, token, 'references'));
connection.onCodeAction(({textDocument, range, context}, token) => {
  const state = documentState(textDocument.uri);
  if (!state || token.isCancellationRequested || context.only?.every(kind => kind !== 'quickfix')) return [];
  return activationFixes(state.document, range);
});

connection.onHover(({ textDocument, position }, token) =>
  readSchemaFeature(textDocument.uri, token, (service, doc, model) =>
    service.doHover(doc, position, model)));

function formatJson(textDocument, range, options) {
  const state = documentState(textDocument.uri);
  if (!state || state.settings.format === false) return [];
  const { document, service } = state;
  const target = range ?? {
    start: { line: 0, character: 0 },
    end: document.positionAt(document.getText().length),
  };
  const edits = service.format(document, target, {
    ...options,
    keepLines: state.settings.keepLines === true,
  });
  return edits.length <= 10000 ? edits : [{
    range: {
      start: { line: 0, character: 0 },
      end: document.positionAt(document.getText().length),
    },
    newText: TextDocument.applyEdits(document, edits),
  }];
}

connection.onDocumentFormatting(({ textDocument, options }) =>
  formatJson(textDocument, undefined, options));
connection.onDocumentRangeFormatting(({ textDocument, range, options }) =>
  formatJson(textDocument, range, options));

connection.onShutdown(() => {
  closed = true;
  revision++;
  provider?.close();
  queuedValidation.clear();
  pendingSchemaChanges.clear();
  for (const timer of pendingValidation.values()) clearTimeout(timer);
  pendingValidation.clear();
  settingsByDocument.clear();
  configurationServices.clear();
  models.clear();
  published.clear();
});

documents.listen(connection);
connection.listen();
