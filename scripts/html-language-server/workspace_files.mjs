import { open, opendir, realpath, stat } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { FileType } from 'vscode-html-languageservice';
import { URI, Utils } from 'vscode-uri';

export function within(candidate, parent) {
  const relative = path.relative(parent, candidate);
  return relative === '' || (!path.isAbsolute(relative) &&
    relative !== '..' && !relative.startsWith('..' + path.sep));
}

function fileType(info) {
  if (info.isDirectory()) return FileType.Directory;
  if (info.isFile()) return FileType.File;
  if (info.isSymbolicLink()) return FileType.SymbolicLink;
  return FileType.Unknown;
}

export function workspaceFileSystem(workspacePath) {
  async function workspaceFile(uri) {
    const candidate = await realpath(fileURLToPath(uri));
    if (!workspacePath || !within(candidate, workspacePath)) {
      throw new Error('Path is outside the workspace folder');
    }
    return candidate;
  }

  return {
    async stat(uri) {
      try {
        const info = await stat(await workspaceFile(uri));
        return { type: fileType(info), ctime: info.ctimeMs, mtime: info.mtimeMs, size: info.size };
      } catch {
        return { type: FileType.Unknown, ctime: 0, mtime: 0, size: -1 };
      }
    },
    async getContent(uri) {
      const file = await open(await workspaceFile(uri), 'r');
      try {
        const info = await file.stat();
        if (!info.isFile() || info.size > 1024 * 1024) {
          throw new Error('Expected a regular workspace file up to 1 MiB');
        }
        const buffer = Buffer.alloc(info.size + 1);
        const { bytesRead } = await file.read(buffer, 0, buffer.length, 0);
        if (bytesRead > info.size) throw new Error('Workspace file changed while being read');
        return buffer.toString('utf8', 0, bytesRead);
      } finally {
        await file.close();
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
}

export function workspaceDocumentContext(uri, workspaceUri) {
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
