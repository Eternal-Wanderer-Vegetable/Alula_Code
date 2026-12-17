// Compare the pinned desktop JSON content request with Alula's schema client.
// The only servers and proxy targets in this process are temporary loopback ports.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { once } from 'node:events';
import fs from 'node:fs';
import http from 'node:http';
import https from 'node:https';
import { createRequire } from 'node:module';
import { connect } from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import tls from 'node:tls';
import { compileFunction } from 'node:vm';
import { createRemoteSchemas } from '../../scripts/html-language-server/json_remote_schema.mjs';

assert.ok(process.argv[2], 'Usage: node tools/vscode-parity/p08-json-network.mjs <compiled Code-OSS>');
const ref = path.resolve(process.argv[2]);
const sha = execFileSync('git', ['-C', ref, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
assert.equal(sha, '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
for (const name of Object.keys(process.env)) {
  if (/^(?:https?|all|no)_proxy$/i.test(name)) delete process.env[name];
}
const root = fs.mkdtempSync(path.join(tmpdir(), 'alula-json-network-'));
const log = { trace() {}, debug() {}, info() {}, warn() {}, error() {} };
const endpoints = [];
const sockets = new Set();
const hits = [];
const body = '{"const":"schema"}';
const credentials = 'Basic ' + Buffer.from('probe:local').toString('base64');

async function listen(server, address) {
  server.on('connection', socket => {
    sockets.add(socket);
    socket.on('close', () => sockets.delete(socket));
  });
  server.listen(0, address);
  await once(server, 'listening');
  endpoints.push(server);
  return (address.includes(':') ? '[' + address + ']' : address) + ':' + server.address().port;
}

// Load the checkout's compiled, private request callback and its actual trust,
// cache and HTTP modules without starting the editor or its extension host.
function fixedClient() {
  const directory = path.join(ref, 'extensions/json-language-features/client/out');
  const require = createRequire(path.join(directory, 'jsonClient.js'));
  const { URI } = require('vscode-uri');
  const { ResponseError } = require('vscode-jsonrpc');
  const { createProxyResolver, createHttpPatch, LogLevel } = require('@vscode/proxy-agent');
  const read = file => fs.readFileSync(path.join(directory, file), 'utf8');
  function region(source, start, end) {
    const from = source.indexOf(start);
    const to = source.indexOf(end, from);
    assert.ok(from !== -1 && to > from, 'missing pinned client code ' + start);
    return source.slice(from, to);
  }
  function load(file, overrides) {
    const mod = { exports: {} };
    compileFunction(fs.readFileSync(file, 'utf8'), ['module', 'exports', 'require'], { filename: file })(
      mod, mod.exports, id => overrides[id] ?? require(id));
    return mod.exports;
  }
  const client = read('jsonClient.js');
  const handler = region(client, 'client.onRequest(VSCodeContentRequest.type,', 'await client.start();');
  const trusted = region(client, 'async function isTrusted(url)', 'async function configureTrustedDomains');
  const service = region(read('node/jsonClientMain.js'), 'const retryTimeoutInHours', '// Annotate');
  const factory = compileFunction(
    service + '\nreturn async (context, settings) => {\n' +
    'const runtime = { schemaRequests: await getSchemaRequestService(context, log) };\n' +
    'const schemaRequestAliases = new Map(), schemaDownloadEnabled = settings.enabled;\n' +
    'const getSchemaAssociations = async () => [], getSettings = () => ({});\n' +
    'const trustedDomains = settings.domains, VSCodeContentRequest = {}, SettingIds = {};\n' +
    'let getContent; const client = {onRequest: (_, callback) => getContent = callback};\n' +
    trusted + '\n' + handler + '\nreturn {getContent,close() {}};\n}',
    ['path', 'import_fs', 'import_vscode', 'import_vscode_languageclient', 'import_schemaCache',
      'import_urlMatch', 'import_request_light', 'log']);
  return settings => {
    const vscode = {
      Uri: URI, LogLevel, l10n: { t: text => text },
      env: { appName: 'Code - OSS', appHost: 'desktop' },
      workspace: { isTrusted: settings.trusted },
    };
    const params = {
      env: {}, log, getLogLevel: () => LogLevel.Off,
      getProxyURL: () => settings.proxy, getProxySupport: () => settings.proxySupport,
      addCertificatesV1: () => false, addCertificatesV2: () => false,
      isUseHostProxyEnabled: () => false, proxyResolveTelemetry() {},
      lookupProxyAuthorization: async () => settings.authenticate ? credentials : undefined,
    };
    const { resolveProxyWithRequest } = createProxyResolver(params);
    const patched = module => ({ ...module, ...createHttpPatch(params, module, resolveProxyWithRequest) });
    const requests = load(require.resolve('request-light'), { http: patched(http), https: patched(https) });
    const urlMatch = load(path.join(directory, 'utils/urlMatch.js'), { vscode });
    const state = new Map();
    const context = {
      globalState: { get: (key, fallback) => state.get(key) ?? fallback, update: (key, value) => state.set(key, value) },
      globalStorageUri: URI.file(settings.cacheDirectory),
    };
    return factory(path, fs, vscode, { ResponseError }, require('./node/schemaCache'),
      urlMatch, requests, log)(context, settings);
  };
}

async function run() {
  const cert = path.join(root, 'loopback.crt');
  const key = path.join(root, 'loopback.key');
  const config = path.join(root, 'test.ini');
  fs.writeFileSync(config, '[req]\ndistinguished_name=dn\n[dn]\n');
  execFileSync('openssl', ['req', '-config', config, '-x509', '-newkey', 'rsa:2048', '-nodes', '-days', '1',
    '-subj', '/CN=127.0.0.2', '-addext', 'subjectAltName=IP:127.0.0.2,DNS:localhost',
    '-keyout', key, '-out', cert], { stdio: 'pipe' });
  const certificate = fs.readFileSync(cert, 'utf8');
  // Node's proxy tunnel may negotiate against localhost for literal IPs.
  // Trust is process-local and only installed after the negative test below.
  const ssl = { cert: certificate, key: fs.readFileSync(key) };
  let held;
  function serve(req, res) {
    assert.equal(req.headers['proxy-authorization'], undefined);
    assert.equal(req.headers.authorization, undefined);
    hits.push({ path: req.url, etag: req.headers['if-none-match'] });
    res.setHeader('Connection', 'close');
    if (req.url === '/slow') {
      held(res);
      return;
    }
    if (req.url === '/redirect') {
      res.writeHead(302, { location: 'https://' + secure + '/schema' }).end();
    } else if (req.headers['if-none-match'] === '"version-one"') {
      res.writeHead(304).end();
    } else {
      res.writeHead(200, { etag: '"version-one"' }).end(body);
    }
  }
  const local = await listen(http.createServer(serve), '127.0.0.1');
  const local6 = await listen(http.createServer(serve), '::1');
  const origin = await listen(http.createServer(serve), '127.0.0.2');
  const secure = await listen(https.createServer(ssl, serve), '127.0.0.2');
  const allowed = new Set([local, origin, secure]);
  let requireAuth = false;
  const gateway = http.createServer((req, res) => {
    if (req.method !== 'GET' || ![origin, local].some(host => req.url.startsWith('http://' + host + '/'))) {
      res.writeHead(403).end();
      return;
    }
    hits.push({ tunnel: true });
    const forward = http.get(req.url, { agent: false, headers: {
      ...(req.headers['if-none-match'] && { 'If-None-Match': req.headers['if-none-match'] }),
    } }, reply => {
      res.writeHead(reply.statusCode, reply.headers);
      reply.pipe(res);
    });
    forward.on('error', () => res.destroy());
    res.on('close', () => forward.destroy());
  });
  gateway.on('connect', (req, socket, head) => {
    if (!allowed.has(req.url)) return socket.destroy();
    const authenticated = req.headers['proxy-authorization'] === credentials;
    hits.push({ tunnel: true, authenticated });
    if (requireAuth && !authenticated) {
      socket.end('HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm="fixture"\r\nContent-Length: 0\r\n\r\n');
      return;
    }
    const [address, port] = req.url.split(':');
    const forward = connect(Number(port), address, () => {
      socket.write('HTTP/1.1 200 Connection Established\r\n\r\n');
      if (head.length) forward.write(head);
      socket.pipe(forward).pipe(socket);
    });
    socket.on('close', () => forward.destroy());
    socket.on('error', () => forward.destroy());
    forward.on('error', () => socket.destroy());
  });
  const gatewayHost = await listen(gateway, '127.0.0.1');
  const fixed = fixedClient();
  const clients = {
    fixed,
    alula: settings => createRemoteSchemas({
      ...settings, proxy: settings.authenticate ? 'http://probe:local@' + gatewayHost : settings.proxy,
    }, [], () => {}),
  };
  console.log(JSON.stringify({ sha, node: process.version }));
  const expected = {
    untrusted: [1, []],
    disabled: [4, []],
    denied: [2, []],
    local: [body, ['/schema']],
    local6: [body, ['/schema']],
    override: [body, ['proxy', '/schema']],
    off: [body, ['/schema']],
    'unknown-certificate': [5, ['proxy']],
    https: [body, ['proxy', '/schema']],
    redirect: [body, ['proxy', '/redirect', 'proxy', '/schema']],
    challenge: [5, ['proxy']],
    authenticated: [body, ['proxy+auth', '/schema']],
    cache: [body, ['proxy', '/schema', 'proxy', '/schema:etag']],
    cancel: [body, ['proxy', '/slow']],
  };
  async function check(name, target, options = {}) {
    for (const [client, create] of Object.entries(clients)) {
      hits.length = 0;
      requireAuth = !!options.requireAuth;
      const settings = {
        enabled: true, trusted: true, proxy: 'http://' + gatewayHost, proxySupport: 'override',
        domains: { ['http://' + origin]: true, ['https://' + secure]: true },
        cacheDirectory: path.join(root, client, name), ...options,
      };
      const schema = await create(settings);
      const results = [];
      try {
        for (let i = 0; i < (options.count ?? 1); i++) {
          const arrived = Promise.withResolvers();
          held = arrived.resolve;
          const token = { isCancellationRequested: false };
          const pending = schema.getContent(target, token).catch(error => error.code ?? String(error));
          if (options.cancel) {
            const response = await Promise.race([arrived.promise,
              pending.then(value => assert.fail('request finished before hold: ' + value))]);
            const closed = once(response, 'close');
            token.isCancellationRequested = true;
            schema.close();
            // The fixed JSON content handler ignores a cancelled token. Let
            // its held response finish. Alula must close the request itself.
            if (client === 'fixed') response.end(body);
            await closed;
            assert.equal(response.writableEnded, client === 'fixed');
          }
          results.push(await pending);
        }
      } finally {
        schema.close();
      }
      const routes = hits.map(hit => hit.tunnel ? (hit.authenticated ? 'proxy+auth' : 'proxy')
        : hit.path + (hit.etag ? ':etag' : ''));
      console.log(JSON.stringify({ client, name, routes, results }));
      const [result, route] = expected[name];
      assert.deepEqual(routes, route, client + ' ' + name);
      assert.deepEqual(results, Array(options.count ?? 1).fill(
        client === 'alula' && options.cancel ? 5 : result), client + ' ' + name);
    }
  }
  const httpsUrl = 'https://' + secure + '/schema';
  await check('untrusted', httpsUrl, { trusted: false });
  await check('disabled', httpsUrl, { enabled: false });
  await check('denied', httpsUrl, { domains: {} });
  await check('local', 'http://' + local + '/schema');
  await check('local6', 'http://' + local6 + '/schema');
  await check('override', 'http://' + origin + '/schema');
  await check('off', 'http://' + origin + '/schema', { proxySupport: 'off' });
  await check('unknown-certificate', httpsUrl);
  tls.setDefaultCACertificates([certificate]);
  await check('https', httpsUrl);
  await check('redirect', 'http://' + origin + '/redirect');
  await check('challenge', httpsUrl, { requireAuth: true });
  await check('authenticated', httpsUrl, { requireAuth: true, authenticate: true });
  await check('cache', httpsUrl, { count: 2 });
  await check('cancel', 'http://' + origin + '/slow', { cancel: true });
}

const deadline = setTimeout(() => { console.error('Loopback probe timed out'); process.exit(1); }, 30000);
try {
  await run();
} finally {
  clearTimeout(deadline);
  for (const server of endpoints) server.close();
  for (const socket of sockets) socket.destroy();
  fs.rmSync(root, { recursive: true, force: true, maxRetries: 3 });
}
// The pinned proxy agent arms a ten-minute telemetry timer.
process.exit(0);
