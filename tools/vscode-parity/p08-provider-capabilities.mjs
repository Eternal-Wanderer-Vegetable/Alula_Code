// Compare static LSP capabilities under the same client profile. Run from the repo root.
import assert from 'node:assert/strict';
import { spawn, execFileSync } from 'node:child_process';
import { once } from 'node:events';
import { mkdtempSync, rmdirSync } from 'node:fs';
import { createRequire } from 'node:module';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';
import { repairedCapabilities } from './p08-provider-repairs.mjs';

const [, , fixed, mode] = process.argv;
if (!fixed || (mode && mode !== '--check') || process.argv.length > 4) {
  throw new Error('Usage: node tools/vscode-parity/p08-provider-capabilities.mjs <built-Code-OSS> [--check]');
}
const require = createRequire(resolve('scripts/html-language-server/package.json'));
// Resolve against the language server's lockfile, without a global npm install.
const { createMessageConnection } = require('vscode-jsonrpc/node');
const { codeOssCommit: sourceRef, typescript } = require('../tsserver-runtime.lock.json');
const ts = require('../../app/native/tsserver/typescript');
if (ts.version !== typescript.version) throw new Error(`Unexpected TypeScript version: ${ts.version}`);
const revision = execFileSync('git', ['-C', fixed, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
if (revision !== sourceRef) throw new Error(`Expected ${sourceRef}, got ${revision}`);

const initializationOptions = { provideFormatter: true, handledSchemaProtocols: ['file'] };
const client = {
  textDocument: {
    completion: { completionItem: { snippetSupport: true } },
    colorProvider: { dynamicRegistration: false },
    diagnostic: {},
    publishDiagnostics: { versionSupport: true },
    typeHierarchy: { dynamicRegistration: false },
  },
};

async function providers(file, ...args) {
  const root = mkdtempSync(join(tmpdir(), 'p08-'));
  const child = spawn(process.execPath, [resolve(file), ...args], {
    cwd: root, stdio: ['pipe', 'pipe', 'inherit'], windowsHide: true,
  });
  const exited = once(child, 'close');
  const rpc = createMessageConnection(child.stdout, child.stdin);
  const timer = setTimeout(() => child.kill(), 15_000);
  const closed = new Promise((_, reject) => rpc.onClose(() => reject(new Error(`Closed: ${file}`))));
  rpc.listen();
  try {
    const params = {
      processId: process.pid,
      rootUri: pathToFileURL(root).href,
      capabilities: client,
      initializationOptions,
    };
    const { capabilities } = await Promise.race([rpc.sendRequest('initialize', params), closed]);
    await rpc.sendNotification('initialized', {});
    await Promise.race([rpc.sendRequest('shutdown'), closed]);
    await rpc.sendNotification('exit');
    const [code] = await exited;
    if (code !== 0) throw new Error(`Abnormal exit from ${file} (${code})`);
    return Object.keys(capabilities).filter(k => k.endsWith('Provider')
      && capabilities[k] !== false && capabilities[k] != null).sort();
  } finally {
    clearTimeout(timer);
    rpc.dispose();
    if (child.exitCode == null && child.signalCode == null) child.kill();
    await exited.finally(() => rmdirSync(root));
  }
}

const results = {};
for (const [id, adapter] of Object.entries({
  html: 'server', css: 'stylesheet_server', json: 'json_server',
  markdown: 'markdown_server', php: 'php_server', emmet: 'emmet_server',
})) {
  const alula = await providers(`scripts/html-language-server/${adapter}.mjs`);
  // The reference extension registers these directly. It has no corresponding LSP handshake.
  if (['php', 'emmet'].includes(id)) {
    results[id] = { alula };
    continue;
  }
  const entry = id === 'markdown'
    ? 'node_modules/vscode-markdown-languageserver/dist/node/workerMain.js'
    : `server/out/node/${id}ServerMain.js`;
  const upstream = await providers(join(fixed, 'extensions', `${id}-language-features`, entry), '--stdio');
  results[id] = {
    shared: upstream.filter(k => alula.includes(k)),
    upstreamOnly: upstream.filter(k => !alula.includes(k)),
    alulaOnly: alula.filter(k => !upstream.includes(k)),
  };
}
// tsserver speaks its own protocol. Do not count these names as LSP providers.
const hierarchy = Object.values(ts.server.protocol.CommandTypes).filter(c => /hierarchy/i.test(c));
const tsserver = { version: ts.version, hierarchy };
const report = { sourceRef, initializationOptions, client, results, tsserver };
if (mode === '--check') {
  const snapshot = require(resolve('docs/diagnostics/2026-12-12-p08/p08-provider-capabilities.json'));
  assert.deepStrictEqual(report, repairedCapabilities(snapshot));
  console.log('P08 provider declarations match the baseline with verified repairs.');
} else {
  console.log(JSON.stringify(report, null, 2));
}
