import { watch } from 'node:fs';
import { realpath } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { URI } from 'vscode-uri';
import { within, workspaceFileSystem } from './workspace_files.mjs';

const maximumSchemaFiles = 64;
const maximumSchemaUris = 128;

function filePath(uri) {
  try {
    return fileURLToPath(uri);
  } catch {
    return undefined;
  }
}

function pathKey(value) {
  return process.platform === 'win32' ? value.toLowerCase() : value;
}

export function createLocalSchemaFiles(workspace, schemas, invalidate) {
  const explicitFiles = new Set(schemas.flatMap(({ uri, schema }) => {
    const location = schema === undefined ? filePath(uri) : undefined;
    return location ? [pathKey(location)] : [];
  }));
  const allowed = new Set([workspace]);
  const watched = new Map();
  const sources = new Map();
  const trackedUris = new Set();
  let closed = false;

  function watchDirectory(directory) {
    const key = pathKey(directory);
    if (watched.has(key)) return;
    const notify = name => {
      const file = name == null ? undefined : pathKey(path.join(directory, name));
      const changed = [];
      for (const [location, source] of sources) {
        if (source.directory === key && (file === undefined || file === location)) {
          changed.push(...source.uris);
        }
      }
      if (!closed && changed.length) invalidate(changed);
    };
    const watcher = watch(directory, { persistent: false }, (_, name) => notify(name));
    watcher.on('error', () => {
      watcher.close();
      watched.delete(key);
      notify(null);
    });
    watched.set(key, watcher);
  }

  async function read(uri) {
    const requested = filePath(uri);
    if (!requested) throw new Error('Expected a local file URI for this schema');
    if (closed) throw new Error('The schema configuration has been replaced');
    const directory = await realpath(path.dirname(requested));
    if (closed) throw new Error('The schema configuration has been replaced');
    if (explicitFiles.has(pathKey(requested))) allowed.add(directory);
    const allowedRoot = [...allowed].find(root => within(directory, root));
    if (!allowedRoot) {
      throw new Error('Schema is outside the workspace and explicitly configured schema directories');
    }

    const file = path.join(directory, path.basename(requested));
    const key = pathKey(file);
    let source = sources.get(key);
    if ((!source && sources.size >= maximumSchemaFiles) ||
        (!trackedUris.has(uri) && trackedUris.size >= maximumSchemaUris)) {
      throw new Error('Too many local schema files in this workspace');
    }
    if (!source) {
      source = { directory: pathKey(directory), uris: new Set() };
      sources.set(key, source);
    }
    source.uris.add(uri);
    trackedUris.add(uri);
    watchDirectory(directory);
    const content = await workspaceFileSystem(allowedRoot).getContent(URI.file(file).toString());
    return content.replace(/^\uFEFF/, '');
  }

  return {
    async getContent(uri) {
      try {
        return await read(uri);
      } catch (error) {
        if (error.code === 'ENOENT') throw new Error('Schema not found: ' + uri);
        throw error;
      }
    },
    close() {
      closed = true;
      for (const watcher of watched.values()) watcher.close();
      watched.clear();
      sources.clear();
      trackedUris.clear();
      allowed.clear();
    },
  };
}
