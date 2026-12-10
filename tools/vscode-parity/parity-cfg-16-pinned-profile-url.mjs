// Run under the pinned Code-OSS Electron browser test runner.
const assert = globalThis.require('node:assert/strict');
const { once } = globalThis.require('node:events');
const { readFile } = globalThis.require('node:fs/promises');
const { Agent, createServer } = globalThis.require('node:https');

const load = (path) => import(new URL(path, globalThis._VSCODE_FILE_ROOT).href);
const [
  { URI }, { extUri }, { Event }, { NullLogService }, { RequestService },
  { UserDataProfileImportExportService },
] = await Promise.all([
  load('vs/base/common/uri.js'),
  load('vs/base/common/resources.js'),
  load('vs/base/common/event.js'),
  load('vs/platform/log/common/log.js'),
  load('vs/platform/request/node/requestService.js'),
  load('vs/workbench/services/userDataProfile/browser/userDataProfileImportExportService.js'),
]);

suite('parity-cfg-16 pinned generic profile URL', () => {
  test('uses HTTPS GET to parse a profile, reports an HTTP error, and rejects invalid JSON', async () => {
    const directory = process.env.ALULA_CFG16_URL_TLS;
    assert.ok(directory, 'Provide the loopback fixture folder as ALULA_CFG16_URL_TLS.');
    const [cert, key] = await Promise.all([
      readFile(directory + '/loopback-test-certificate.pem'),
      readFile(directory + '/loopback-test-key.pem'),
    ]);
    const template = {
      name: 'HTTPS Profile',
      settings: JSON.stringify({ settings: '{\r\n  // URL 😀\r\n  "editor.fontSize": 21\r\n}\r\n' }),
      tasks: JSON.stringify({ tasks: '{"version":"2.0.0","tasks":[]}' }),
    };
    const requests = [];
    const server = createServer({ cert, key }, (req, res) => {
      requests.push([req.method, req.url]);
      if (req.url === '/bad') {
        res.end('{incomplete');
      } else if (req.url === '/unavailable') {
        res.writeHead(503);
        res.end('Fixture unavailable');
      } else {
        res.end(JSON.stringify(template));
      }
    });
    const agent = new Agent({ ca: cert });
    const network = new RequestService('local', {
      inspect: (key) => ({ defaultValue: key === 'http.proxyStrictSSL' ? true : undefined }),
      getValue: () => undefined,
      onDidChangeConfiguration: Event.None,
    }, { args: {} }, new NullLogService());
    const product = { urlProtocol: 'code-oss' };
    const identity = { extUri };
    const service = new UserDataProfileImportExportService(
      { createInstance: (Type) => new Type({}, identity, {}, product, {}) },
      {}, {}, {}, { activateByEvent: async () => {} },
      {}, {}, {}, {}, {},
      { request: (options, token) => network.request({ ...options, agent }, token) },
      product, identity,
    );
    try {
      server.listen(0, '127.0.0.1');
      await once(server, 'listening');
      const uri = (path) => URI.parse('https://127.0.0.1:' + server.address().port + path);

      assert.deepEqual(await service.resolveProfileTemplate(uri('/profile')), template);
      const selected = await service.resolveProfileTemplate(uri('/profile'), {
        resourceTypeFlags: { tasks: false },
      });
      assert.equal(selected.settings, template.settings);
      assert.equal(selected.tasks, undefined);
      await assert.rejects(service.resolveProfileTemplate(uri('/unavailable')), /503/);
      await assert.rejects(service.resolveProfileTemplate(uri('/bad')), /not valid/);
      assert.deepEqual(requests, [
        ['GET', '/profile'], ['GET', '/profile'], ['GET', '/unavailable'], ['GET', '/bad'],
      ]);
    } finally {
      service.dispose();
      network.dispose();
      agent.destroy();
      await new Promise((resolve) => server.close(resolve));
    }
  });
});
