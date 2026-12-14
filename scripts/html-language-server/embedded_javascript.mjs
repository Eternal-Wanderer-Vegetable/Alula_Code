// Copyright (c) Microsoft Corporation. All rights reserved.
// Licensed under the MIT License. See LICENSE-Code-OSS.txt.
// The TypeScript host and completion mapping follow the pinned HTML server.

import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import path from 'node:path';
import { CompletionItemKind, DiagnosticSeverity } from 'vscode-languageserver/node';

const require = createRequire(import.meta.url);
const libDir = path.join(path.dirname(process.execPath), 'typescript', 'lib');
const libraries = new Map();
const hosts = new Map();
const ignoredErrors = new Set([1108, 2792]);
const word = /(-?\d*\.\d\w*)|([^\x60~!@#$%^&*()\-=+\[\]{}\\|;:'",.<>/?\s]+)/g;

function loadLibrary(name) {
  if (libraries.has(name)) return libraries.get(name);
  if (name !== 'jquery' && !/^lib(?:\.[\w.-]+)?\.d\.ts$/.test(name)) return undefined;
  try {
    const file = name === 'jquery' ? new URL('./jquery.d.ts', import.meta.url) : path.join(libDir, name);
    const text = readFileSync(file, 'utf8');
    libraries.set(name, text);
    return text;
  } catch {
    return undefined;
  }
}

function typeScript() {
  return require(path.join(libDir, 'typescript.js'));
}

export function verifyEmbeddedJavaScript() {
  if (!typeScript().createLanguageService || !loadLibrary('lib.es2020.full.d.ts') || !loadLibrary('jquery')) {
    throw new Error('The embedded JavaScript runtime or library declarations are missing');
  }
}

function serviceFor(document) {
  const ts = typeScript();
  const languageId = document.languageId;
  let entry = hosts.get(languageId);
  if (!entry) {
    let current = document;
    let revision = 0;
    const read = name => name === current.uri ? current.getText() : loadLibrary(name);
    const compilerOptions = {
      allowNonTsExtensions: true,
      allowJs: true,
      lib: ['lib.es2020.full.d.ts'],
      target: ts.ScriptTarget.Latest,
      module: ts.ModuleKind.ESNext,
      moduleResolution: ts.ModuleResolutionKind.Classic,
    };
    const service = ts.createLanguageService({
      getCompilationSettings: () => compilerOptions,
      getScriptFileNames: () => [current.uri, 'jquery'],
      getScriptKind: name => name === current.uri && languageId === 'javascript' ? ts.ScriptKind.JS : ts.ScriptKind.TS,
      getScriptVersion: name => name === current.uri ? String(revision) : '1',
      getScriptSnapshot: name => {
        const text = read(name);
        return text === undefined ? undefined : ts.ScriptSnapshot.fromString(text);
      },
      getCurrentDirectory: () => '',
      getDefaultLibFileName: () => 'lib.es2020.full.d.ts',
      readFile: read,
      fileExists: name => read(name) !== undefined,
      directoryExists: name => !name.startsWith('node_modules'),
    });
    entry = {
      service,
      setDocument(next) {
        if (current.uri !== next.uri || current.version !== next.version ||
            current.getText() !== next.getText()) revision++;
        current = next;
      },
    };
    hosts.set(languageId, entry);
  }
  entry.setDocument(document);
  return entry.service;
}

const kinds = new Map([
  ['primitive type', CompletionItemKind.Keyword], ['keyword', CompletionItemKind.Keyword],
  ['const', CompletionItemKind.Variable], ['let', CompletionItemKind.Variable],
  ['var', CompletionItemKind.Variable], ['local var', CompletionItemKind.Variable],
  ['alias', CompletionItemKind.Variable], ['parameter', CompletionItemKind.Variable],
  ['property', CompletionItemKind.Field], ['getter', CompletionItemKind.Field],
  ['setter', CompletionItemKind.Field], ['function', CompletionItemKind.Function],
  ['local function', CompletionItemKind.Function], ['method', CompletionItemKind.Method],
  ['construct', CompletionItemKind.Method], ['call', CompletionItemKind.Method],
  ['index', CompletionItemKind.Method], ['enum', CompletionItemKind.Enum],
  ['enum member', CompletionItemKind.EnumMember], ['module', CompletionItemKind.Module],
  ['external module name', CompletionItemKind.Module], ['class', CompletionItemKind.Class],
  ['type', CompletionItemKind.Class], ['interface', CompletionItemKind.Interface],
  ['warning', CompletionItemKind.Text], ['script', CompletionItemKind.File],
  ['directory', CompletionItemKind.Folder], ['string', CompletionItemKind.Constant],
]);

function replacementAt(document, position) {
  const startOfLine = document.offsetAt({ line: position.line, character: 0 });
  const endOfLine = document.offsetAt({ line: position.line + 1, character: 0 });
  const offset = document.offsetAt(position) - startOfLine;
  const line = document.getText().slice(startOfLine, endOfLine);
  for (const match of line.matchAll(word)) {
    if (match.index > offset) break;
    const end = match.index + match[0].length;
    if (end >= offset) {
      return { start: document.positionAt(startOfLine + match.index), end: document.positionAt(startOfLine + end) };
    }
  }
  return { start: position, end: position };
}

export function scriptCompletions(document, position) {
  const offset = document.offsetAt(position);
  const result = serviceFor(document).getCompletionsAtPosition(document.uri, offset, {
    includeExternalModuleExports: false,
    includeInsertTextCompletions: false,
  });
  if (!result) return { isIncomplete: false, items: [] };
  const range = replacementAt(document, position);
  return {
    isIncomplete: false,
    items: result.entries.map(entry => ({
      label: entry.name, sortText: entry.sortText,
      kind: kinds.get(entry.kind) ?? CompletionItemKind.Property,
      textEdit: { range, newText: entry.name },
      data: { languageId: document.languageId, uri: document.uri, version: document.version, offset },
    })),
  };
}

export function resolveScriptCompletion(document, item) {
  const details = serviceFor(document).getCompletionEntryDetails(
    document.uri, item.data.offset, item.label, undefined, undefined, undefined, undefined,
  );
  if (!details) return item;
  const ts = typeScript();
  const { data, ...rest } = item;
  return {
    ...rest,
    detail: ts.displayPartsToString(details.displayParts),
    documentation: ts.displayPartsToString(details.documentation),
  };
}

export function scriptDiagnostics(document) {
  const ts = typeScript();
  const service = serviceFor(document);
  return [
    ...service.getSyntacticDiagnostics(document.uri),
    ...service.getSemanticDiagnostics(document.uri),
  ].filter(diagnostic => diagnostic.start !== undefined && !ignoredErrors.has(diagnostic.code))
    .map(diagnostic => ({
      range: {
        start: document.positionAt(diagnostic.start),
        end: document.positionAt(diagnostic.start + (diagnostic.length ?? 0)),
      },
      severity: DiagnosticSeverity.Error,
      source: document.languageId,
      message: ts.flattenDiagnosticMessageText(diagnostic.messageText, '\n'),
    }));
}
