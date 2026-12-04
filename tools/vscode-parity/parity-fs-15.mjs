import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, readdir, rename, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Pass the checkout root of the compiled Code-OSS reference');
const checkout = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(), pinned);
await import(pathToFileURL(join(checkout, 'out', 'bootstrap-esm.js')).href);
const load = (module) => import(pathToFileURL(join(checkout, 'out', module)).href);
const { URI } = await load('vs/base/common/uri.js');
const { NullLogService } = await load('vs/platform/log/common/log.js');
const { FileService } = await load('vs/platform/files/common/fileService.js');
const { FileChangeType } = await load('vs/platform/files/common/files.js');
const { coalesceEvents } = await load('vs/platform/files/common/watcher.js');
const { DiskFileSystemProvider } = await load('vs/platform/files/node/diskFileSystemProvider.js');

const log = new NullLogService();
const provider = new DiskFileSystemProvider(log);
const service = new FileService(log);
const registration = service.registerProvider('file', provider);
const temp = await mkdtemp(join(tmpdir(), 'code-oss-fs-15-'));
const first = join(temp, 'first');
const second = join(temp, 'second');
const folder = join(first, 'nested', 'deep');
const moved = join(first, 'moved');
const existing = join(folder, 'existing.txt');
const unrelated = join(first, 'unrelated.txt');
const report = (name) => console.log('PASS', process.platform, name);
const batches = [];
const events = service.onDidFilesChange((event) => batches.push(event));
const contains = (path, ...types) => batches.some((event) => event.contains(URI.file(path), ...types));

async function waitFor(predicate, message) {
  for (let attempt = 0; attempt < 100 && !predicate(); attempt++) await delay(75);
  assert(predicate(), message);
}

async function ready(root) {
  const marker = join(root, 'ready.txt');
  for (let attempt = 0; attempt < 50 && !contains(marker); attempt++) {
    await writeFile(marker, String(attempt));
    await delay(100);
  }
  assert(contains(marker), 'recursive watcher subscribed');
  batches.length = 0;
}

try {
  await mkdir(folder, { recursive: true });
  await mkdir(second);
  await writeFile(existing, 'original');
  await writeFile(unrelated, 'unchanged');
  const watch = service.watch(URI.file(first), { recursive: true, excludes: [] });
  try {
    await ready(first);
    await writeFile(existing, 'updated');
    await waitFor(() => contains(existing, FileChangeType.UPDATED), 'nested modification');
    assert(!contains(unrelated, FileChangeType.UPDATED, FileChangeType.ADDED));
    report('nested update targets only the affected model');

    batches.length = 0;
    const created = join(folder, 'new', 'leaf', 'new.txt');
    await mkdir(join(folder, 'new', 'leaf'), { recursive: true });
    await writeFile(created, '0');
    for (let edit = 1; edit <= 24; edit++) await writeFile(created, String(edit));
    await waitFor(() => batches.some((event) => event.affects(URI.file(folder))), 'nested create burst');
    assert.deepEqual((await readdir(folder)).sort(), ['existing.txt', 'new']);
    const updates = Array.from({ length: 25 }, () => ({
      resource: URI.file(created),
      type: FileChangeType.UPDATED,
    }));
    assert.equal(coalesceEvents(updates).length, 1);
    report('recursive create / burst and same-path coalescing');

    batches.length = 0;
    const source = join(first, 'nested');
    await rename(source, moved);
    await waitFor(() => contains(existing, FileChangeType.DELETED) &&
      batches.some((event) => event.affects(URI.file(moved), FileChangeType.ADDED)), 'directory move endpoints');
    assert(!contains(unrelated, FileChangeType.DELETED));
    assert.deepEqual(await readdir(join(moved, 'deep', 'new', 'leaf')), ['new.txt']);
    report('directory move reports old descendants and the destination');

    batches.length = 0;
    await rm(moved, { recursive: true });
    const movedFile = join(moved, 'deep', 'existing.txt');
    await waitFor(() => contains(movedFile, FileChangeType.DELETED), 'directory deletion covers descendants');
    assert(!contains(unrelated, FileChangeType.DELETED));
    assert.deepEqual((await readdir(first)).sort(), ['ready.txt', 'unrelated.txt']);
    report('recursive delete leaves the unrelated file');
  } finally {
    watch.dispose();
  }

  batches.length = 0;
  const nextWatch = service.watch(URI.file(second), { recursive: true, excludes: [] });
  try {
    await ready(second);
    const oldEvent = join(first, 'old-root-only.txt');
    const newEvent = join(second, 'active-root.txt');
    await writeFile(oldEvent, 'old');
    await writeFile(newEvent, 'new');
    await waitFor(() => contains(newEvent), 'new root delivers changes');
    assert(!contains(oldEvent));
    report('root switch releases the old watch');
  } finally {
    nextWatch.dispose();
  }
} finally {
  events.dispose();
  registration.dispose();
  service.dispose();
  provider.dispose();
  await rm(temp, { recursive: true, force: true });
}
