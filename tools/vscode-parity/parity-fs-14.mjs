import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { chmod, mkdir, mkdtemp, readFile, readdir, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Pass the checkout root of the compiled Code-OSS reference');
const checkout = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(), pinned);
const load = (module) => import(pathToFileURL(join(checkout, 'out', module)).href);
const { URI } = await load('vs/base/common/uri.js');
const { VSBuffer } = await load('vs/base/common/buffer.js');
const { NullLogService } = await load('vs/platform/log/common/log.js');
const { FileService } = await load('vs/platform/files/common/fileService.js');
const { DiskFileSystemProvider } = await load('vs/platform/files/node/diskFileSystemProvider.js');
const { FileOperationResult, FilePermission, FileType, toFileSystemProviderErrorCode } =
  await load('vs/platform/files/common/files.js');

const log = new NullLogService();
const provider = new DiskFileSystemProvider(log);
const service = new FileService(log);
const registration = service.registerProvider('file', provider);
const root = await mkdtemp(join(tmpdir(), 'code-oss-fs-14-'));
const folder = join(root, 'folder');
const target = join(root, '文档 #.txt');
const missing = join(root, 'missing');
const original = Buffer.from('\uFEFF😀\r\noriginal');
const replacement = VSBuffer.fromString('\uFEFF😀\r\nreplacement');
const atomic = { atomic: { postfix: '.fs14-temp' } };
const report = (name) => console.log(`PASS ${process.platform} ${name}`);

try {
  await mkdir(folder);
  await writeFile(target, original);
  const stat = await provider.stat(URI.file(target));
  assert.equal(stat.type, FileType.File);
  assert.equal(stat.size, original.length);
  assert(stat.mtime > 0);
  const rows = new Map(await provider.readdir(URI.file(root)));
  assert.equal(rows.get('folder'), FileType.Directory);
  assert.equal(rows.get(basename(target)), FileType.File);
  assert.deepEqual(await provider.readFile(URI.file(target)), original);
  await service.writeFile(URI.file(target), replacement, atomic);
  assert.deepEqual(await readFile(target), Buffer.from(replacement.buffer));
  report('stat / list / read / atomic write');

  const providerCode = (code) => (error) => toFileSystemProviderErrorCode(error) === code;
  await assert.rejects(provider.stat(URI.file(missing)), providerCode('EntryNotFound'));
  await assert.rejects(provider.readdir(URI.file(missing)), providerCode('EntryNotFound'));
  await assert.rejects(provider.readFile(URI.file(missing)), providerCode('EntryNotFound'));
  report('missing');

  await writeFile(target, original);
  try {
    await chmod(target, 0o444);
    assert((await provider.stat(URI.file(target))).permissions & FilePermission.Locked);
    if (process.platform === 'win32' || process.getuid() !== 0) {
      const writeOptions = process.platform === 'win32' ? atomic : undefined;
      const expected = process.platform === 'win32'
        ? FileOperationResult.FILE_PERMISSION_DENIED : FileOperationResult.FILE_WRITE_LOCKED;
      await assert.rejects(service.writeFile(URI.file(target), replacement, writeOptions),
        (error) => error.fileOperationResult === expected);
      assert.deepEqual(await readFile(target), original);
      report('read-only / original bytes');
    }
    if (process.platform !== 'win32') {
      // The disk provider reports Locked, which FileService treats differently
      // from Readonly. POSIX rename can replace this file via a writable parent.
      await service.writeFile(URI.file(target), replacement, atomic);
      assert.deepEqual(await readFile(target), Buffer.from(replacement.buffer));
      report('POSIX atomic replacement of Locked file');
    }
  } finally {
    await chmod(target, 0o644);
  }

  if (process.platform !== 'win32' && process.getuid() !== 0) {
    const hidden = join(folder, 'hidden.txt');
    await writeFile(hidden, original);
    try {
      await chmod(folder, 0o000);
      await assert.rejects(provider.stat(URI.file(hidden)), providerCode('NoPermissions'));
      await assert.rejects(provider.readdir(URI.file(folder)), providerCode('NoPermissions'));
      await assert.rejects(provider.readFile(URI.file(hidden)), providerCode('NoPermissions'));
      await assert.rejects(service.writeFile(URI.file(hidden), replacement, atomic),
        (error) => error.fileOperationResult === FileOperationResult.FILE_PERMISSION_DENIED);
    } finally {
      await chmod(folder, 0o700);
    }
    assert.deepEqual(await readFile(hidden), original);
    report('permission denied / original bytes');
  } else if (process.platform === 'win32') {
    const account = execFileSync('whoami', ['/user', '/fo', 'csv', '/nh'], { encoding: 'utf8' });
    const sid = account.match(/S-1-[\d-]+/)[0];
    execFileSync('icacls', [target, '/deny', `*${sid}:(RD,WD)`]);
    try {
      await assert.rejects(provider.readFile(URI.file(target)), providerCode('NoPermissions'));
      // Direct write checks the existing file ACL. Alula also checks it
      // before staging an atomic write.
      await assert.rejects(service.writeFile(URI.file(target), replacement),
        (error) => error.fileOperationResult === FileOperationResult.FILE_PERMISSION_DENIED);
    } finally {
      execFileSync('icacls', [target, '/remove:d', `*${sid}`]);
    }
    assert.deepEqual(await readFile(target), original);
    report('permission denied / original bytes');
  } else {
    console.log(`SKIP ${process.platform} permission denial as root`);
  }

  await writeFile(target, original);
  const staging = target + atomic.atomic.postfix;
  await mkdir(staging);
  const before = (await readdir(root)).sort();
  await assert.rejects(service.writeFile(URI.file(target), replacement, atomic));
  assert.deepEqual(await readFile(target), original);
  assert.deepEqual((await readdir(root)).sort(), before);
  report('atomic staging failure / original bytes');

  const watched = join(root, 'watched.txt');
  const afterStop = join(root, 'after-stop.txt');
  let seen = false;
  let seenAfterStop = false;
  const events = service.onDidFilesChange((event) => {
    seen ||= event.contains(URI.file(watched));
    seenAfterStop ||= event.contains(URI.file(afterStop));
  });
  const watch = service.watch(URI.file(root));
  try {
    for (let attempt = 0; attempt < 40 && !seen; attempt++) {
      await writeFile(watched, String(attempt));
      await delay(125);
    }
    assert(seen, 'watch reported the external file change');
    watch.dispose();
    await writeFile(afterStop, 'ignored');
    await delay(500);
    assert.equal(seenAfterStop, false);
    report('watch / stop');
  } finally {
    watch.dispose();
    events.dispose();
  }
} finally {
  registration.dispose();
  service.dispose();
  provider.dispose();
  await rm(root, { recursive: true, force: true });
}
