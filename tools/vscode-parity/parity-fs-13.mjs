import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { chmod, lstat, mkdir, mkdtemp, readFile, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Pass the checkout root of the compiled Code-OSS reference');
const checkout = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(), pinned);
const load = (module) => import(pathToFileURL(join(checkout, 'out', module)).href);
const { URI } = await load('vs/base/common/uri.js');
const { extUriBiasedIgnorePathCase: identity } = await load('vs/base/common/resources.js');
const windows = process.platform === 'win32';
const vectors = JSON.parse(await readFile(new URL('../../app/test/fixtures/parity-fs-13.json', import.meta.url), 'utf8'));

for (const { name, platform, path, uri, candidate, equal } of vectors) {
  if (platform !== (windows ? 'windows' : 'posix')) continue;
  const reference = URI.file(path);
  assert.equal(reference.toString(), uri, name);
  assert(identity.isEqual(URI.file(URI.parse(uri).fsPath), reference), name);
  if (process.platform !== 'darwin') {
    assert.equal(identity.isEqual(reference, URI.file(candidate)), equal, name);
  }
  console.log(`PASS ${process.platform} ${name}`);
}

if (!windows) {
  const { DiskFileSystemProvider } = await load('vs/platform/files/node/diskFileSystemProvider.js');
  const { NullLogService } = await load('vs/platform/log/common/log.js');
  const { FileType, toFileSystemProviderErrorCode } = await load('vs/platform/files/common/files.js');
  const provider = new DiskFileSystemProvider(new NullLogService());
  const temp = await mkdtemp(join(tmpdir(), 'code-oss-fs-13-'));
  try {
    const target = join(temp, '中文 100%25 #.txt');
    const link = join(temp, 'alias.txt');
    const directory = join(temp, 'directory');
    await writeFile(target, 'original');
    await symlink(target, link);
    await mkdir(directory);
    await symlink(directory, join(temp, 'directory-link'));
    const rows = new Map(await provider.readdir(URI.file(temp)));
    assert.equal(rows.get('directory-link'), FileType.Directory | FileType.SymbolicLink);
    assert.notEqual(identity.isEqual(URI.file(link), URI.file(target)), true);
    assert.equal(new TextDecoder().decode(await provider.readFile(URI.file(link))), 'original');
    await provider.writeFile(URI.file(link), new TextEncoder().encode('updated'), {
      create: false, overwrite: true, unlock: false, atomic: { postfix: '.tmp' },
    });
    assert((await lstat(link)).isSymbolicLink());
    assert.equal(await readFile(target, 'utf8'), 'updated');
    console.log(`PASS ${process.platform} directory links, link read and save`);

    if (process.getuid() !== 0) {
      try {
        await chmod(directory, 0);
        await assert.rejects(provider.readdir(URI.file(directory)),
          (error) => toFileSystemProviderErrorCode(error) === 'NoPermissions');
        await assert.rejects(provider.readFile(URI.file(join(directory, 'hidden.txt'))),
          (error) => toFileSystemProviderErrorCode(error) === 'NoPermissions');
        console.log(`PASS ${process.platform} inaccessible directory is a permission error`);
      } finally {
        await chmod(directory, 0o700);
      }
    } else {
      console.log('SKIP permission probe as root');
    }
  } finally {
    provider.dispose();
    await rm(temp, { recursive: true, force: true });
  }
}
