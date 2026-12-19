import assert from 'node:assert/strict';
import { once } from 'node:events';
import { mkdtemp, readdir, rm, writeFile } from 'node:fs/promises';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { createRemoteSchemas } from './json_remote_schema.mjs';

test('proxy setup preserves exclusions and bypasses local IPv4 and IPv6 schema URLs', async t => {
  const original = process.env.no_proxy;
  t.after(() => {
    if (original === undefined) delete process.env.no_proxy;
    else process.env.no_proxy = original;
  });
  for (const bypass of ['internal.example,example.org:8080', '*']) {
    process.env.no_proxy = bypass;
    let configured;
    const provider = createRemoteSchemas({
      enabled: true, trusted: true, proxySupport: 'override', proxy: 'http://127.0.0.1:8123',
    }, [], () => {}, {
      configureProxy: env => { configured = env; return () => {}; },
      request: async () => new Response('true'),
    });
    try {
      assert.equal(await provider.getContent('http://[::1]/test'), 'true');
      assert.equal(configured.no_proxy, configured.NO_PROXY);
      assert.equal(configured.no_proxy, bypass === '*' ? '*' : bypass + ',localhost,127.0.0.1,[::1]');
      assert.equal(configured.HTTPS_PROXY, 'http://127.0.0.1:8123');
      assert.equal(process.env.no_proxy, bypass);
    } finally {
      provider.close();
    }
  }
});

test('controlled HTTP records first, repeat, update, redirect and corrupt cache reads', async t => {
  const directory = await mkdtemp(path.join(tmpdir(), 'alula-schema-http-'));
  const requests = [];
  let version = 1;
  const server = createServer((req, res) => {
    requests.push([req.url, req.headers['if-none-match'] ?? null]);
    if (req.url === '/start') {
      res.writeHead(302, { location: '/folder/main.json' }).end();
      return;
    }
    const etag = '"v' + version + '"';
    if (req.headers['if-none-match'] === etag) {
      res.writeHead(304).end();
    } else {
      res.writeHead(200, { etag }).end(JSON.stringify({ const: version }));
    }
  });
  server.listen(0, '127.0.0.1');
  t.after(async () => {
    server.closeAllConnections();
    await new Promise(resolve => server.close(resolve));
    await rm(directory, { recursive: true, force: true });
  });
  await once(server, 'listening');
  const start = 'http://127.0.0.1:' + server.address().port + '/start';
  const options = { enabled: true, trusted: true, proxySupport: 'off', cacheDirectory: directory };
  let invalidations = 0;
  const provider = createRemoteSchemas(options, [], () => invalidations++);
  t.after(() => provider.close());

  assert.deepEqual(await Promise.all([provider.getContent(start), provider.getContent(start)]),
    ['{"const":1}', '{"const":1}']);
  assert.equal(provider.resolveRelativePath('next.json#/enum', start),
    new URL('/folder/next.json#/enum', start).href);
  assert.equal(await provider.getContent(start), '{"const":1}');
  version++;
  assert.equal(await provider.getContent(start), '{"const":2}');
  assert.deepEqual(requests, [
    ['/start', null], ['/folder/main.json', null],
    ['/start', null], ['/folder/main.json', '"v1"'],
    ['/start', null], ['/folder/main.json', '"v1"'],
  ]);

  const [slot] = await readdir(directory);
  assert.match(slot, /^slot-[a-f0-9]{2}\.json$/);
  await writeFile(path.join(directory, slot), '{"corrupt":');
  assert.equal(await provider.getContent(start), '{"const":2}');
  assert.deepEqual(requests.slice(-2), [['/start', null], ['/folder/main.json', null]]);

  await writeFile(path.join(directory, 'generation'), 'clear-1');
  for (let attempt = 0; !invalidations && attempt < 50; attempt++) {
    await new Promise(resolve => setTimeout(resolve, 10));
  }
  assert.equal(invalidations, 1);
  assert.equal(await provider.getContent(start), '{"const":2}');
  assert.deepEqual(requests.slice(-2), [['/start', null], ['/folder/main.json', null]]);

  const before = requests.length;
  const disabled = createRemoteSchemas({ ...options, enabled: false }, [], () => {});
  const restricted = createRemoteSchemas({ ...options, trusted: false }, [], () => {});
  await assert.rejects(disabled.getContent(start), { code: 4 });
  await assert.rejects(restricted.getContent(start), { code: 1 });
  assert.equal(requests.length, before);
  disabled.close();
  restricted.close();
  console.log('HTTP trace (path, If-None-Match): ' + JSON.stringify(requests));
});

test('domain boundaries, redirect checks, and SchemaStore freshness are applied before use', async t => {
  const directory = await mkdtemp(path.join(tmpdir(), 'alula-schema-trust-'));
  t.after(() => rm(directory, { recursive: true, force: true }));
  const visits = [];
  const options = {
    enabled: true, trusted: true, cacheDirectory: directory,
    domains: {
      'https://*.trusted.example/private': false,
      'https://*.trusted.example/schemas': true,
      'https://json.schemastore.org/': true,
    },
  };
  const associated = 'https://association.example/exact.json';
  const provider = createRemoteSchemas(options, [{ uri: associated }], () => {}, {
    configureProxy: () => () => {},
    request: async url => {
      visits.push(url.href);
      if (url.pathname === '/schemas/redirect') {
        return new Response(null, { status: 302, headers: { location: 'https://untrusted.example/schema' } });
      }
      return new Response('true', { headers: { etag: '"public"' } });
    },
  });
  t.after(() => provider.close());
  const store = 'https://json.schemastore.org/cached.json';
  assert.equal(await provider.getContent(store), 'true');
  assert.equal(await provider.getContent(store), 'true');
  assert.equal(await provider.getContent('https://trusted.example/schemas/child'), 'true');
  assert.equal(await provider.getContent(associated), 'true');
  for (const url of [
    'https://trusted.example/schemas-other/schema',
    'https://untrusted.example/schemas',
    'https://trusted.example/private/schema',
    'https://sub.trusted.example/schemas/redirect',
    associated + '?other=true',
  ]) await assert.rejects(provider.getContent(url), { code: 2 });
  assert.deepEqual(visits, [
    store, 'https://trusted.example/schemas/child', associated,
    'https://sub.trusted.example/schemas/redirect',
  ]);
});

test('offline, timeout, HTTP, malformed, oversized and close paths settle', async t => {
  const routes = new Map();
  const server = createServer((req, res) => {
    routes.set(req.url, res);
    if (req.url === '/invalid') res.end('{oops');
    if (req.url === '/large') res.end(' '.repeat(1024 * 1024 + 1));
    if (req.url === '/missing') res.writeHead(404).end();
  });
  server.listen(0, '127.0.0.1');
  await once(server, 'listening');
  const origin = 'http://127.0.0.1:' + server.address().port;
  const settings = { enabled: true, trusted: true, proxySupport: 'off' };
  const provider = createRemoteSchemas(settings, [], () => {}, { timeoutMs: 1000 });
  t.after(() => {
    provider.close();
    if (server.listening) {
      server.closeAllConnections();
      server.close();
    }
  });
  await assert.rejects(provider.getContent(origin + '/invalid'), /Invalid remote JSON schema/);
  await assert.rejects(provider.getContent(origin + '/large'), /exceeds 1 MiB/);
  await assert.rejects(provider.getContent(origin + '/missing'), /HTTP 404/);
  await assert.rejects(provider.getContent(origin + '/timeout'), /timed out/);
  const pending = provider.getContent(origin + '/close');
  const cancelled = assert.rejects(pending, /cancelled/);
  for (let attempt = 0; !routes.has('/close') && attempt < 100; attempt++) {
    await new Promise(resolve => setTimeout(resolve, 5));
  }
  assert.ok(routes.has('/close'));
  const disconnected = once(routes.get('/close'), 'close');
  provider.close();
  await cancelled;
  await disconnected;
  server.closeAllConnections();
  await new Promise(resolve => server.close(resolve));

  const offline = createRemoteSchemas(settings, [], () => {});
  t.after(() => offline.close());
  await assert.rejects(offline.getContent(origin + '/offline'), /Failed to download/);
});

test('rotating the session admits later schemas while downloads and disk slots stay bounded', async t => {
  const directory = await mkdtemp(path.join(tmpdir(), 'alula-schema-limit-'));
  t.after(() => rm(directory, { recursive: true, force: true }));
  let active = 0;
  let peak = 0;
  const provider = createRemoteSchemas({
    enabled: true, trusted: true, cacheDirectory: directory,
  }, [], () => {}, {
    configureProxy: () => () => {},
    request: async () => {
      active++;
      peak = Math.max(peak, active);
      await new Promise(resolve => setTimeout(resolve, 5));
      active--;
      return new Response('true', { headers: { etag: '"bounded"' } });
    },
  });
  t.after(() => provider.close());
  const uri = index => 'http://127.0.0.1/schema-' + index;
  const values = await Promise.all(Array.from({ length: 128 }, (_, index) =>
    provider.getContent(uri(index))));
  assert.ok(values.every(value => value === 'true'));
  assert.equal(peak, 16);
  assert.equal(provider.refreshNeeded, true);
  await assert.rejects(provider.getContent(uri(128)), /Too many remote JSON schemas/);
  provider.resetResolved();
  assert.equal(provider.refreshNeeded, false);
  assert.equal(await provider.getContent(uri(128)), 'true');
  const slots = (await readdir(directory)).filter(file => file.startsWith('slot-'));
  assert.ok(slots.length > 0 && slots.length <= 64);
});
