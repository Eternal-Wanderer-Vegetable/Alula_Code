import path from 'node:path';
import picomatch from 'picomatch';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { URI } from 'vscode-uri';
import { within } from './workspace_files.mjs';

function fileUri(value, roots) {
  const uri = typeof value === 'string' ? URI.parse(value) : undefined;
  if (uri?.scheme !== 'file' || uri.query || uri.fragment || uri.fsPath.includes('\0') ||
      !roots.some(root => uri.authority === root.authority && within(uri.fsPath, root.fsPath) &&
        path.relative(root.fsPath, uri.fsPath) !== '')) {
    throw new Error('Markdown move is outside the workspace');
  }
  return URI.file(path.resolve(uri.fsPath));
}

function inside(resource, parent) {
  return resource.scheme === 'file' && resource.authority === parent.authority &&
    within(resource.fsPath, parent.fsPath);
}

function relocate(resource, from, to) {
  return URI.file(path.join(to.fsPath, path.relative(from.fsPath, resource.fsPath)));
}

// The upstream API reads paths and text as they would exist after the move.
// Project that view while the disk and open document identities are still intact.
export async function projectMarkdownMoves(workspace, params) {
  if (!Array.isArray(params?.files) || params.files.length > 256) {
    throw new Error('Expected up to 256 Markdown moves');
  }
  const include = Array.isArray(params.include) ? params.include : [];
  const matches = picomatch(include.filter(pattern => typeof pattern === 'string'));
  const moves = [];
  const allMoves = [];
  for (const entry of params.files) {
    const oldUri = fileUri(entry?.oldUri, workspace.workspaceFolders);
    const newUri = fileUri(entry?.newUri, workspace.workspaceFolders);
    if (inside(newUri, oldUri) || inside(oldUri, newUri) ||
        allMoves.some(move => [oldUri, newUri].some(uri =>
          [move.oldUri, move.newUri].some(other => inside(uri, other) || inside(other, uri))))) {
      throw new Error('Overlapping Markdown move paths');
    }
    const info = await workspace.stat(oldUri);
    if (!info) throw new Error('Markdown move source is unavailable');
    const move = { oldUri, newUri };
    allMoves.push(move);
    const nativePath = newUri.fsPath.split(path.sep).join('/');
    if (matches(nativePath) || (info.isDirectory && params.includeDirectories === true)) {
      moves.push(move);
    }
  }

  function original(resource) {
    const destination = allMoves.find(move => inside(resource, move.newUri));
    if (destination) return relocate(resource, destination.newUri, destination.oldUri);
    if (allMoves.some(move => inside(resource, move.oldUri))) return undefined;
    return resource;
  }

  const relocatedDocuments = new Map();
  function rebind(doc, resource) {
    if (!doc || doc.uri === resource.toString()) return doc;
    if (!relocatedDocuments.has(doc.uri)) {
      relocatedDocuments.set(doc.uri,
        TextDocument.create(resource.toString(), doc.languageId, doc.version, doc.getText()));
    }
    return relocatedDocuments.get(doc.uri);
  }

  return {
    moves,
    workspace: {
      ...workspace,
      hasMarkdownDocument(resource) {
        const source = original(resource);
        return source !== undefined && workspace.hasMarkdownDocument(source);
      },
      async openMarkdownDocument(resource) {
        const source = original(resource);
        return source && rebind(await workspace.openMarkdownDocument(source), resource);
      },
      async getAllMarkdownDocuments() {
        return (await workspace.getAllMarkdownDocuments()).flatMap(doc => {
          const resource = URI.parse(doc.uri);
          const source = allMoves.find(move => inside(resource, move.oldUri));
          if (source) return [rebind(doc, relocate(resource, source.oldUri, source.newUri))];
          return allMoves.some(move => inside(resource, move.newUri)) ? [] : [doc];
        });
      },
      async stat(resource) {
        const source = original(resource);
        return source && workspace.stat(source);
      },
      async readDirectory(resource) {
        const source = original(resource);
        return source ? workspace.readDirectory(source) : [];
      },
    },
    restoreEditPaths(edit) {
      return {
        documentChanges: edit.documentChanges.map(change => {
          const resource = original(URI.parse(change.textDocument.uri));
          if (!resource) throw new Error('Markdown rename returned an invalid text target');
          return { ...change, textDocument: { ...change.textDocument, uri: resource.toString() } };
        }),
      };
    },
  };
}
