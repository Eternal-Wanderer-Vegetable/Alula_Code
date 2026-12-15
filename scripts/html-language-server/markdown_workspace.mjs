import { opendir } from 'node:fs/promises';
import path from 'node:path';
import { FileType } from 'vscode-html-languageservice';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { URI } from 'vscode-uri';
import { within, workspaceFileSystem } from './workspace_files.mjs';

export const markdownExtensions = [
  'md', 'mkd', 'mdwn', 'mdown', 'markdown', 'markdn', 'mdtxt', 'mdtext', 'workbook',
];
export const markdownLanguages = new Set(['markdown', 'prompt', 'instructions', 'chatagent', 'skill']);
const markdownSuffixes = new Set(markdownExtensions.map(extension => '.' + extension));
const maximumDocumentBytes = 1024 * 1024;
const maximumScanFiles = 2048;
const maximumScanBytes = 24 * 1024 * 1024;
const maximumDirectoryEntries = 50000;
const noEvent = () => ({ dispose() {} });

function fileKey(uri) {
  return process.platform === 'win32' ? uri.fsPath.toLowerCase() : uri.fsPath;
}

function inRoot(uri, root) {
  return uri.scheme === 'file' && uri.authority === root.authority &&
    !uri.query && !uri.fragment && !uri.fsPath.includes('\0') &&
    within(uri.fsPath, root.fsPath);
}

function fitsDocument(text) {
  return Buffer.byteLength(text, 'utf8') <= maximumDocumentBytes;
}

// A request owns its text and parser cache. Reopening or editing a document
// replaces the next snapshot, and unopened text is read from disk on demand.
export function createMarkdownWorkspace(roots, openDocuments, current) {
  const folders = roots.map(({ uri, physicalPath }) => ({
    uri, files: workspaceFileSystem(physicalPath),
  })).sort((a, b) => b.uri.fsPath.length - a.uri.fsPath.length);
  const fileSystemFor = resource =>
    folders.find(folder => inRoot(resource, folder.uri))?.files;
  const open = new Map(openDocuments.map(doc => [fileKey(URI.parse(doc.uri)), doc]));
  const loaded = new Map();
  let bytes = 0;
  let exhausted = false;

  function reserve(text) {
    bytes += Buffer.byteLength(text, 'utf8');
    exhausted ||= bytes > maximumScanBytes;
    return !exhausted;
  }

  async function load(resource, live, files) {
    if (!current() || exhausted) return undefined;
    if (live) {
      const text = live.getText();
      if (!fitsDocument(text)) return undefined;
      if (!reserve(text)) return undefined;
      return TextDocument.create(live.uri, live.languageId, live.version, text);
    }
    let text;
    try {
      text = (await files.getContent(resource.toString())).replace(/^\uFEFF/, '');
    } catch {
      return undefined;
    }
    if (!current()) return undefined;
    if (!reserve(text)) return undefined;
    return TextDocument.create(resource.toString(), 'markdown', 0, text);
  }

  function openMarkdownDocument(resource) {
    const files = fileSystemFor(resource);
    if (!files) return Promise.resolve(undefined);
    const key = fileKey(resource);
    if (!loaded.has(key)) {
      const live = open.get(key);
      if (!live && !markdownSuffixes.has(path.extname(resource.fsPath).toLowerCase())) {
        return Promise.resolve(undefined);
      }
      if (loaded.size >= maximumScanFiles) {
        exhausted = true;
        return Promise.resolve(undefined);
      }
      // Defer until the Promise is installed, including a live document hit.
      loaded.set(key, Promise.resolve().then(() => load(resource, live, files)));
    }
    return loaded.get(key);
  }

  return {
    workspaceFolders: roots.map(root => root.uri),
    get exhausted() { return exhausted; },
    onDidChangeMarkdownDocument: noEvent,
    onDidCreateMarkdownDocument: noEvent,
    onDidDeleteMarkdownDocument: noEvent,
    hasMarkdownDocument(resource) {
      return loaded.has(fileKey(resource));
    },
    openMarkdownDocument,
    async getAllMarkdownDocuments() {
      const directories = roots.map(root => root.uri.fsPath);
      const visited = new Set();
      const seen = new Set();
      const result = [];
      let entries = 0;

      async function add(resource) {
        const key = fileKey(resource);
        if (seen.has(key)) return;
        seen.add(key);
        const doc = await openMarkdownDocument(resource);
        if (exhausted) throw new Error('Markdown workspace snapshot exceeds its file or byte limit');
        if (doc) result.push(doc);
      }

      while (current() && directories.length > 0) {
        const candidate = directories.pop();
        const key = fileKey(URI.file(candidate));
        if (visited.has(key)) continue;
        visited.add(key);
        let directory;
        try {
          directory = await opendir(candidate);
        } catch (error) {
          if (['ENOENT', 'ENOTDIR', 'EACCES', 'EPERM'].includes(error.code)) continue;
          throw error;
        }
        for await (const entry of directory) {
          if (!current()) return [];
          if (++entries > maximumDirectoryEntries) {
            throw new Error('Markdown workspace scan exceeds its directory entry limit');
          }
          const candidate = path.join(directory.path, entry.name);
          if (entry.isDirectory() && !entry.name.startsWith('.') && entry.name !== 'node_modules') {
            directories.push(candidate);
          } else if (entry.isFile() && markdownSuffixes.has(path.extname(entry.name).toLowerCase())) {
            await add(URI.file(candidate));
          }
        }
      }
      for (const doc of open.values()) {
        if (!current()) return [];
        await add(URI.parse(doc.uri));
      }
      return result;
    },
    async stat(resource) {
      const files = fileSystemFor(resource);
      if (!current() || !files) return undefined;
      const live = open.get(fileKey(resource));
      if (live) return { isDirectory: false };
      const info = await files.stat(resource.toString());
      if (info.type === FileType.File || info.type === FileType.Directory) {
        return { isDirectory: info.type === FileType.Directory };
      }
      return undefined;
    },
    async readDirectory(resource) {
      const files = fileSystemFor(resource);
      if (!current() || !files) return [];
      return (await files.readDirectory(resource.toString()))
        .map(([name, type]) => [name, { isDirectory: type === FileType.Directory }]);
    },
  };
}
