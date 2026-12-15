import { createHash } from 'node:crypto';
import { watch } from 'node:fs';
import { mkdir, open, writeFile } from 'node:fs/promises';
import path from 'node:path';

export const maximumSchemaBytes = 1024 * 1024;
const maximumRecordBytes = maximumSchemaBytes * 2 + 16 * 1024;
const slotCount = 64;
const generationName = 'generation';

function digest(text) {
  return createHash('sha256').update(text).digest('hex');
}

async function readLimited(file, limit) {
  const handle = await open(file, 'r');
  try {
    const stat = await handle.stat();
    if (!stat.isFile() || stat.size > limit) return undefined;
    const buffer = Buffer.allocUnsafe(stat.size + 1);
    const { bytesRead } = await handle.read(buffer, 0, buffer.length, 0);
    if (bytesRead === stat.size) return buffer.toString('utf8', 0, bytesRead);
  } finally {
    await handle.close();
  }
}

export function createSchemaCache(directory, invalidate) {
  let watcher;
  let notification;
  let closed = false;

  async function readGeneration() {
    if (!directory) return undefined;
    try {
      const value = await readLimited(path.join(directory, generationName), 128);
      if (/^[a-z0-9-]{1,128}$/.test(value ?? '')) return value;
    } catch (error) {
      if (error.code === 'ENOENT') return 'initial';
    }
  }

  async function watchGeneration() {
    try {
      await mkdir(directory, { recursive: true });
      if (closed) return;
      const before = await readGeneration();
      if (closed) return;
      watcher = watch(directory, { persistent: false }, (_, name) => {
        if (closed || (name !== null && name !== generationName)) return;
        clearTimeout(notification);
        notification = setTimeout(async () => {
          if ((await readGeneration()) !== before && !closed) invalidate();
        }, 30);
      });
      watcher.on('error', () => watcher.close());
      if (await readGeneration() !== before && !closed) invalidate();
    } catch {
      // The remote service can still operate when persistence is unavailable.
    }
  }

  function slot(uri) {
    const index = parseInt(digest(uri).slice(0, 2), 16) % slotCount;
    return path.join(directory, 'slot-' + index.toString(16).padStart(2, '0') + '.json');
  }

  const watching = directory ? watchGeneration() : undefined;
  return {
    async generation() {
      await watching;
      return readGeneration();
    },
    async read(uri, epoch) {
      if (!epoch || closed) return undefined;
      try {
        const raw = await readLimited(slot(uri), maximumRecordBytes);
        if (!raw) return undefined;
        const { record, checksum } = JSON.parse(raw);
        if (record.uri !== uri || record.epoch !== epoch ||
          typeof record.body !== 'string' || Buffer.byteLength(record.body) > maximumSchemaBytes ||
          typeof record.etag !== 'string' || !record.etag || record.etag.length > 1024 ||
          typeof record.finalUri !== 'string' || record.finalUri.length > 4096 ||
          !Number.isSafeInteger(record.updatedAt) || record.updatedAt < 0 ||
          checksum !== digest(JSON.stringify(record))) return undefined;
        return record;
      } catch {
        return undefined;
      }
    },
    async write(uri, epoch, { body, etag, finalUri }) {
      if (!epoch || !etag || closed) return;
      try {
        await mkdir(directory, { recursive: true });
        if (closed || await readGeneration() !== epoch) return;
        const record = { uri, epoch, body, etag, finalUri, updatedAt: Date.now() };
        const raw = JSON.stringify({ record, checksum: digest(JSON.stringify(record)) });
        if (Buffer.byteLength(raw) <= maximumRecordBytes) await writeFile(slot(uri), raw);
      } catch {
        // A concurrent writer or failed write leaves a disposable cache entry.
      }
    },
    close() {
      closed = true;
      clearTimeout(notification);
      watcher?.close();
    },
  };
}
