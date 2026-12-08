import { execFileSync } from 'node:child_process';
import { realpathSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { setTimeout as delay } from 'node:timers/promises';
import { pathToFileURL } from 'node:url';
import { parseArgs } from 'node:util';

const { values: { source, port, output, 'settings-schema': settingsSchema, 'settings-search': settingsSearch } } = parseArgs({
  options: { source: { type: 'string' }, port: { type: 'string' }, output: { type: 'string' }, 'settings-schema': { type: 'boolean' }, 'settings-search': { type: 'boolean' } },
});
if (!source || !/^\d+$/.test(port ?? '') || !output) {
  throw new Error('Usage: node capture-cfg-01.mjs --source <pinned checkout> --port <local CDP port> --output <snapshot.ndjson> [--settings-schema|--settings-search]');
}
const git = (...args) => execFileSync('git', ['-C', source, ...args], { encoding: 'utf8' }).trim();
const commit = git('rev-parse', 'HEAD');
const tree = git('rev-parse', 'HEAD^{tree}');
if (commit !== '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e' || tree !== '1eda2e0b7d26792acb7ded9945676df13e36c18b') {
  throw new Error('The reference must use the fixed Code - OSS source tree.');
}

async function readRegistry(settingsSchema, settingsSearch) {
  const load = relative => import(new URL('../../../' + relative, location.href).href);
  const { Registry } = await load('platform/registry/common/platform.js');
  const { Extensions } = await load('platform/configuration/common/configurationRegistry.js');
  const { isWindows, isMacintosh, isLinux } = await load('base/common/platform.js');
  const { default: product } = await load('platform/product/common/product.js');
  if (!document.querySelector('.monaco-workbench')) return null;
  const registry = Registry.as(Extensions.Configuration);
  const properties = registry.getConfigurationProperties();
  if (properties['git.enabled']?.source?.id !== 'vscode.git'
      || properties['debug.javascript.autoAttachFilter']?.source?.id !== 'ms-vscode.js-debug') return null;

  const serializeSource = value => value instanceof Map
    ? Object.fromEntries([...value].map(([key, entry]) => [key, entry?.id ?? null]))
    : value?.id ?? null;
  const metadataFields = [
    'type', 'default', 'defaultDefaultValue', 'scope', 'tags', 'restricted',
    'deprecationMessage', 'markdownDeprecationMessage', 'deprecationMessageSeverity',
    'deprecationMessageShowInSettings', 'ignoreSync', 'disallowSyncIgnore',
    'disallowConfigurationDefault', 'minimum', 'maximum', 'pattern',
  ];
  if (settingsSchema) {
    metadataFields.push('enum', 'const', 'anyOf', 'oneOf', 'allOf', 'items',
      'properties', 'additionalProperties', 'patternProperties', 'required', 'included');
  }
  if (settingsSearch) metadataFields.push('description', 'markdownDescription', 'keywords');
  function typeExpression(value) {
    if (value.type) return value.type;
    if (value.$ref) return { $ref: value.$ref };
    for (const operator of ['anyOf', 'oneOf', 'allOf']) {
      if (value[operator]) return { [operator]: value[operator].map(typeExpression) };
    }
    if (value.enum) return { enum: value.enum };
    if (Object.hasOwn(value, 'const')) return { const: value.const };
    return null;
  }

  const settings = [];
  for (const [visible, schemas] of [[true, properties], [false, registry.getExcludedConfigurationProperties()]]) {
    for (const [key, schema] of Object.entries(schemas)) {
      const metadata = Object.fromEntries(metadataFields
        .filter(field => Object.hasOwn(schema, field) && schema[field] !== undefined)
        .map(field => [field, schema[field]]));
      if (!schema.type) metadata.typeExpression = typeExpression(schema);
      if (schema.policy?.name) metadata.policy = schema.policy.name;
      if (schema.policyReference?.name) metadata.policyReference = schema.policyReference.name;
      if (schema.experiment) metadata.experiment = schema.experiment;
      if (schema.agentsWindow) metadata.agentsWindow = schema.agentsWindow;
      settings.push({
        kind: 'setting', key, visible, owner: schema.source?.id ?? null,
        defaultSource: serializeSource(schema.defaultValueSource), ...metadata,
      });
    }
  }
  const overrides = Array.from(registry.getConfigurationDefaultsOverrides(), ([key, entry]) => ({
    kind: 'override', key, value: entry.value, source: serializeSource(entry.source),
  }));
  const os = isWindows ? 'win32' : isMacintosh ? 'darwin' : isLinux ? 'linux' : 'unknown';
  return { os, version: product.version, settings, overrides };
}

async function evaluate(target) {
  const peer = new URL(target.webSocketDebuggerUrl);
  if (peer.protocol !== 'ws:' || peer.hostname !== '127.0.0.1' || peer.port !== port) {
    throw new Error('CDP must use the requested loopback socket.');
  }
  const socket = new WebSocket(peer);
  try {
    return await new Promise((resolve, reject) => {
      const timeout = setTimeout(() => reject(new Error('CDP evaluation timed out')), 15000);
      function finish(callback, value) {
        clearTimeout(timeout);
        callback(value);
      }
      socket.addEventListener('error', () => finish(reject, new Error('CDP connection failed')), { once: true });
      socket.addEventListener('open', () => socket.send(JSON.stringify({
        id: 1, method: 'Runtime.evaluate',
        params: { expression: `(${readRegistry})(${Boolean(settingsSchema)},${Boolean(settingsSearch)})`, awaitPromise: true, returnByValue: true },
      })), { once: true });
      socket.addEventListener('message', event => {
        const message = JSON.parse(event.data);
        if (message.id !== 1) return;
        const error = message.error?.message ?? message.result?.exceptionDetails?.exception?.description;
        if (error) finish(reject, new Error(error));
        else finish(resolve, message.result.result.value);
      });
    });
  } finally {
    socket.close();
  }
}

function sortKeys(a, b) {
  return a.key < b.key ? -1 : a.key > b.key ? 1 : 0;
}

const expectedPage = pathToFileURL(join(realpathSync(source),
  'out/vs/code/electron-browser/workbench/workbench-dev.html')).pathname;
function isReferencePage(target) {
  if (target.type !== 'page' || !target.url.startsWith('vscode-file://vscode-app/')) return false;
  const actual = new URL(target.url).pathname;
  return process.platform === 'win32' ? actual.toLowerCase() === expectedPage.toLowerCase() : actual === expectedPage;
}

let previous;
for (let attempt = 0; attempt < 60; attempt += 1) {
  const response = await fetch(`http://127.0.0.1:${port}/json/list`, { signal: AbortSignal.timeout(5000) });
  if (!response.ok) throw new Error(`CDP target list returned HTTP ${response.status}`);
  const page = (await response.json()).find(isReferencePage);
  const captured = page && await evaluate(page);
  if (captured) {
    const { os, version, settings, overrides } = captured;
    if (os === 'unknown' || version !== '1.145.0') throw new Error(`Unexpected reference ${os}/${version}`);
    const header = {
      kind: 'reference', commit, tree, version, os, lane: 'desktop-with-pinned-manifests',
      ...(settingsSchema ? { schemaMetadata: true } : {}),
      ...(settingsSearch ? { searchMetadata: true } : {}),
    };
    const outputSettings = settingsSearch
      ? settings.map(({ key, visible, description, markdownDescription, keywords }) => ({
        kind: 'setting', key, visible,
        ...(description !== undefined ? { description } : {}),
        ...(markdownDescription !== undefined ? { markdownDescription } : {}),
        ...(keywords !== undefined ? { keywords } : {}),
      })).sort(sortKeys)
      : settings.sort(sortKeys);
    const serialized = [header, ...outputSettings, ...(settingsSearch ? [] : overrides.sort(sortKeys))]
      .map(line => JSON.stringify(line)).join('\n') + '\n';
    if (previous === serialized) {
      writeFileSync(output, serialized);
      console.log(settingsSearch
        ? `${os}: ${outputSettings.length} settings with search metadata`
        : `${os}: ${settings.length} settings and ${overrides.length} effective overrides`);
      process.exit(0);
    }
    previous = serialized;
  }
  await delay(1000);
}
throw new Error('Registry did not stabilize for the fixed desktop with the required manifests.');
