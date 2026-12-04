import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdir, mkdtemp, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';

const pinned = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert(process.argv[2], 'Pass the checkout root of the compiled Code-OSS reference');
const checkout = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(), pinned);
const load = (module) => import(pathToFileURL(join(checkout, 'out', module)).href);
await load('bootstrap-esm.js');
const { Emitter, Event } = await load('vs/base/common/event.js');
const { toDisposable } = await load('vs/base/common/lifecycle.js');
const { AbstractUniversalWatcherClient } = await load('vs/platform/files/common/watcher.js');
const { ParcelWatcher } = await load('vs/platform/files/node/watcher/parcel/parcelWatcher.js');

function report(name) {
  console.log('PASS', process.platform, name);
}

class InjectedWatcherClient extends AbstractUniversalWatcherClient {
  backends = [];

  createWatcher(disposables) {
    const errors = disposables.add(new Emitter());
    const backend = { errors, requests: [], disposed: false };
    disposables.add(toDisposable(() => { backend.disposed = true; }));
    this.backends.push(backend);
    return {
      onDidChangeFile: Event.None,
      onDidLogMessage: Event.None,
      onDidError: errors.event,
      setVerboseLogging: async () => {},
      watch: async (requests) => { backend.requests = requests; },
    };
  }
}

const temp = await mkdtemp(join(tmpdir(), 'code-oss-fs-16-'));
const root = join(temp, 'missing');
const request = { path: root, recursive: true, excludes: [] };
const clientLogs = [];
const client = new InjectedWatcherClient(() => {}, (log) => clientLogs.push(log), false);
const parcel = new ParcelWatcher();
const parcelLogs = [];
const parcelErrors = [];
const changes = [];
parcel.onDidLogMessage((log) => parcelLogs.push(log.message));
parcel.onDidError((error) => parcelErrors.push(error));
parcel.onDidChangeFile((batch) => changes.push(...batch));

async function waitFor(predicate, message) {
  for (let attempt = 0; attempt < 180 && !predicate(); attempt++) await delay(100);
  assert(predicate(), message);
}

try {
  client.init();
  await client.watch([request]);
  client.backends[0].errors.fire({ request, error: 'EACCES: permission denied' });
  assert.equal(client.backends.length, 1);
  assert.match(clientLogs.at(-1).message, /EACCES/);
  client.backends[0].errors.fire({ error: 'watcher transport interrupted' });
  assert.equal(client.backends.length, 2);
  assert(client.backends[0].disposed);
  assert.deepEqual(client.backends[1].requests, [request]);
  for (let attempt = 0; attempt < 6; attempt++) {
    client.backends.at(-1).errors.fire({ error: 'watcher transport interrupted' });
  }
  assert.equal(client.backends.length, 6);
  assert.match(clientLogs.at(-1).message, /gave up/);
  client.dispose();
  assert(client.backends.every((backend) => backend.disposed));
  report('request errors stay scoped; transport restart replays requests with a limit');

  // Inject the backend signal at the same entry as the native Parcel callback.
  parcel.onUnexpectedError(new Error('File system must be re-scanned'), request);
  assert(parcelLogs.some((message) => message.includes('File system must be re-scanned')));
  assert.equal(parcelErrors.length, 0);
  report('Parcel re-scan signal is logged');

  // Exercise real suspended-request polling, re-subscription, and change delivery.
  await parcel.watch([request]);
  await waitFor(() => parcel.isSuspended(request), 'missing root becomes suspended');
  // Polling must first observe the missing directory.
  await delay(5500);
  await mkdir(root);
  await waitFor(() => !parcel.isSuspended(request), 'root recreation resumes the request');
  const marker = join(root, 'marker.txt');
  const pathKey = (path) => process.platform === 'win32' ? path.toLowerCase() : path;
  const sawMarker = () => changes.some((event) => pathKey(event.resource.fsPath) === pathKey(marker));
  for (let edit = 0; edit < 80 && !sawMarker(); edit++) {
    await writeFile(marker, String(edit));
    await delay(100);
  }
  assert(sawMarker(), `resumed watcher did not deliver ${marker}: ${parcelLogs.slice(-8).join('\n')}`);
  await parcel.stop();
  changes.length = 0;
  await writeFile(marker, 'after stop');
  await delay(350);
  assert.equal(changes.length, 0);
  report('missing root suspends, resumes with real events, then stops cleanly');
} finally {
  client.dispose();
  await parcel.stop();
  parcel.dispose();
  await rm(temp, { recursive: true, force: true });
}
