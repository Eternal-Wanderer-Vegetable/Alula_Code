import { execFileSync } from 'node:child_process';
import { readFile, readdir, writeFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const [reference, port, mode = '--check', nativeExport] = process.argv.slice(2);
if (!reference || !/^\d+$/.test(port ?? '') || !['--check', '--write'].includes(mode)) {
  throw new Error('Usage: node parity-cfg-08-default-keybindings.mjs <Code-OSS checkout> <local debug port> [--check|--write] [native export directory]');
}
if (execFileSync('git', ['rev-parse', 'HEAD'], { cwd: reference, encoding: 'utf8' }).trim() !== revision) {
  throw new Error(`Expected Code-OSS at ${revision}`);
}

const extensions = [];
for (const dir of (await readdir(resolve(reference, 'extensions'), { withFileTypes: true })).filter(entry => entry.isDirectory()).sort((a, b) => a.name.localeCompare(b.name))) {
  let manifest;
  try {
    manifest = JSON.parse(await readFile(resolve(reference, 'extensions', dir.name, 'package.json'), 'utf8'));
  } catch (error) {
    if (error.code === 'ENOENT') continue;
    throw error;
  }
  if (!manifest.contributes?.keybindings || dir.name === 'copilot') continue;
  extensions.push({
    identifier: { value: `${manifest.publisher}.${manifest.name}` },
    isBuiltin: true,
    contributes: {
      keybindings: manifest.contributes.keybindings,
      commands: manifest.contributes.commands ?? [],
    },
  });
}

// Run the same US layout mappers as --export-default-keybindings against the
// renderer's registered contributions. The extension checkout manifests keep
// installed add-ons and the user's profile out of the generated result.
function capture(extensions) {
  return (async () => {
    const root = new URL('../../../', location.href);
    const load = path => import(new URL(path, root).href);
    const { KeybindingsExportContribution: exporter } = await load('workbench/contrib/keyBindingsExport/electron-browser/keybindingsExport.contribution.js');
    const [{ KeybindingsRegistry }, { KeybindingResolver }, { MenuRegistry }, { getAllUnboundCommands }, { decodeKeybinding }] = await Promise.all([
      load('platform/keybinding/common/keybindingsRegistry.js'),
      load('platform/keybinding/common/keybindingResolver.js'),
      load('platform/actions/common/actions.js'),
      load('workbench/services/keybinding/browser/unboundCommands.js'),
      load('base/common/keybindings.js'),
    ]);

    const result = {};
    for (const [platform, os, override] of [['windows', 1, 'win'], ['macOS', 2, 'mac'], ['linux', 3, 'linux']]) {
      const core = KeybindingsRegistry.getDefaultKeybindingsForOS(os);
      if (core.length < 500) throw new Error('Wait for the pinned desktop workbench to finish loading');
      const mapper = exporter._createKeyboardMapperForOS(os);
      const overriddenCommands = new Set();
      const overriddenRules = new Set();
      const identity = (command, key, when, weight, secondaryWeight) =>
        JSON.stringify([command, key.getHashCode(), when?.serialize(), weight, secondaryWeight]);
      for (const rule of KeybindingsRegistry._coreKeybindingRules) {
        const specific = rule[override];
        if (!specific) continue;
        overriddenCommands.add(rule.id);
        for (const [index, encoded] of [specific.primary, ...(specific.secondary ?? [])].entries()) {
          const key = encoded && decodeKeybinding(encoded, os);
          if (key) overriddenRules.add(identity(rule.id, key, rule.when, rule.weight, -index));
        }
      }

      const rows = [];
      const resolved = [];
      function append(item, source, platformOverride) {
        for (const binding of exporter._resolveKeybindingItemsWithMapper([item], mapper)) {
          const key = binding.resolvedKeybinding?.getUserSettingsLabel();
          if (!key) continue;
          rows.push({
            key,
            command: binding.command,
            ...(item.when ? { when: item.when.serialize() } : {}),
            ...(item.commandArgs === undefined ? {} : { args: item.commandArgs }),
            weight: item.weight1,
            secondaryWeight: item.weight2,
            source,
            ...(binding.bubble ? { bubble: true } : {}),
            ...(platformOverride ? { platformOverride: true } : {}),
          });
          resolved.push(binding);
        }
      }

      for (const item of core) {
        const override = overriddenRules.has(identity(item.command, item.keybinding, item.when, item.weight1, item.weight2));
        append(item, 'core', override);
      }
      for (const extension of extensions) {
        // Use the upstream extension handler's index/weight and restore args,
        // which the upstream documentation exporter omits.
        const items = exporter._getExtensionKeybindingsForOS([extension], os);
        const rules = [extension.contributes.keybindings].flat();
        for (const item of items) {
          const rule = rules[item.weight1 - 300];
          item.commandArgs = rule.args;
          append(item, extension.identifier.value, Boolean(rule[override]));
        }
      }

      const resolver = new KeybindingResolver(resolved, [], () => {});
      const bound = resolver.getDefaultBoundCommands();
      const unbound = new Set(getAllUnboundCommands(bound));
      for (const { contributes } of extensions) {
        for (const { command } of [contributes.commands].flat()) {
          if (!bound.has(command)) unbound.add(command);
        }
      }
      for (const id of MenuRegistry.getCommands().keys()) {
        if (overriddenCommands.has(id) && !bound.has(id)) unbound.add(id);
      }
      result[platform] = {
        bindings: rows,
        unbound: [...unbound].sort(),
        unboundPlatformOverrides: [...overriddenCommands].filter(id => !bound.has(id)).sort(),
      };
    }
    return result;
  })();
}

const targets = await (await fetch(`http://127.0.0.1:${port}/json/list`)).json();
const expectedPage = pathToFileURL(resolve(reference, 'out/vs/code/electron-browser/workbench/workbench-dev.html')).pathname;
const normalize = path => process.platform === 'win32' ? path.toLowerCase() : path;
const target = targets.find(({ url }) => url.startsWith('vscode-file://vscode-app/')
  && normalize(new URL(url).pathname) === normalize(expectedPage));
if (!target) {
  throw new Error('Open the pinned Code-OSS development workbench with an isolated profile and a loopback debugging port');
}
const sockets = new WebSocket(target.webSocketDebuggerUrl);
const captureResult = await new Promise((resolve, reject) => {
  const timeout = setTimeout(() => reject(new Error('Timed out waiting for the keybinding registry')), 30000);
  sockets.onopen = () => sockets.send(JSON.stringify({
    id: 1,
    method: 'Runtime.evaluate',
    params: { expression: `(${capture})(${JSON.stringify(extensions)})`, awaitPromise: true, returnByValue: true },
  }));
  sockets.onerror = () => reject(new Error('Cannot connect to Code-OSS'));
  sockets.onmessage = ({ data }) => {
    const message = JSON.parse(data);
    if (message.id !== 1) return;
    clearTimeout(timeout);
    const exception = message.result?.exceptionDetails?.exception?.description;
    if (exception || message.error) reject(new Error(exception ?? message.error.message));
    else resolve(message.result.result.value);
  };
}).finally(() => sockets.close());

// These commands already have handlers in the desktop workbench. Their listed
// rules use the existing logical-key and two-stroke dispatcher. Keep the other
// upstream contributions available for audit until their context/host lands.
const dispatchCommands = [
  'workbench.action.showCommands',
  'workbench.action.openSettings',
  'workbench.action.selectTheme',
  'workbench.action.quickOpen',
  'workbench.action.quickOpenView',
  'workbench.action.showAllEditors',
  'workbench.action.gotoLine',
  'workbench.action.gotoSymbol',
  'workbench.action.showAllSymbols',
  'workbench.action.toggleSidebarVisibility',
  'workbench.action.focusSideBar',
  'workbench.action.toggleAuxiliaryBar',
  'workbench.action.togglePanel',
  'workbench.action.toggleFullScreen',
  'workbench.action.toggleZenMode',
  'workbench.action.files.newUntitledFile',
  'workbench.action.files.openFile',
  'workbench.action.files.save',
  'workbench.action.files.saveAs',
  'workbench.action.closeActiveEditor',
  'workbench.action.navigateToLastEditLocation',
  'editor.detectLanguage',
  'editor.action.showHover',
  'editor.action.triggerParameterHints',
  'closeParameterHints',
  'showNextParameterHint',
  'showPrevParameterHint',
];

// Use names that fit the existing comma-separated defaultsFor API.
function dispatchKey(label) {
  return label.split(' ').map(stroke => {
    const pieces = stroke.split('+');
    const key = pieces.pop();
    const modifiers = ['ctrl', 'cmd', 'alt', 'shift'].filter(modifier => pieces.includes(modifier));
    if (modifiers.length !== pieces.length || !/^(?:[a-z0-9,]|f\d{1,2}|tab|space|escape|up|down)$/.test(key)) {
      throw new Error(`Unsupported dispatch key: ${label}`);
    }
    return [...modifiers, key === ',' ? 'comma' : key].join('+');
  }).join(' ');
}

const dartString = value => JSON.stringify(value).replaceAll('$', '\\$');
const normalizeWhen = when => when?.replace(
  /resource == 'vscode-userdata:[^']*\/User\/keybindings\.json'/g,
  "resource == 'vscode-userdata:<profile>/User/keybindings.json'",
);
const exportSuffix = { windows: 'win', macOS: 'osx', linux: 'linux' };
const fingerprint = row => JSON.stringify([row.command, row.key, normalizeWhen(row.when), row.args]);
const dart = [
  '// Generated by tools/vscode-parity/parity-cfg-08-default-keybindings.mjs.',
  '// Code-OSS data is distributed with assets/default_keybindings/LICENSE.txt.',
  '',
  `const defaultKeybindingsRevision = '${revision}';`,
  '',
  'const pinnedDefaultKeys = <String, Map<String, String>>{',
];
const conditions = new Map();
const output = new Map();
for (const [platform, catalog] of Object.entries(captureResult)) {
  for (const row of catalog.bindings) {
    if (row.when) row.when = normalizeWhen(row.when);
  }
  if (nativeExport) {
    const text = await readFile(resolve(nativeExport, `doc.keybindings.${exportSuffix[platform]}.json`), 'utf8');
    const nativeRows = JSON.parse(text.split(/\r?\n\]\r?\n/, 1)[0] + '\n]');
    const actual = catalog.bindings.map(fingerprint).sort();
    const expected = nativeRows.map(fingerprint).sort();
    if (actual.length !== expected.length || actual.some((row, index) => row !== expected[index])) {
      throw new Error(`Pinned ${platform} catalog differs from native export`);
    }
    console.log(`${platform}: all ${expected.length} rows match the native export`);
  }
  dart.push(`  '${platform}': {`);
  for (const command of dispatchCommands) {
    const rows = catalog.bindings.filter(row => row.command === command);
    if (rows.length === 0 && !catalog.unboundPlatformOverrides.includes(command)) {
      throw new Error(`Missing pinned rule for ${platform}/${command}`);
    }
    rows.sort((a, b) => b.weight - a.weight || b.secondaryWeight - a.secondaryWeight);
    const keys = new Set();
    for (const row of rows) {
      const when = row.when === 'true' ? undefined : row.when;
      if (row.args !== undefined || conditions.has(command) && conditions.get(command) !== when) {
        throw new Error(`Different conditions or arguments for projected rule ${platform}/${command}`);
      }
      conditions.set(command, when);
      keys.add(dispatchKey(row.key));
      row.dispatched = true;
    }
    if (keys.size) dart.push(`    ${dartString(command)}: ${dartString([...keys].join(','))},`);
  }
  dart.push('  },');
  const lines = [
    '{',
    `  "revision": "${revision}",`,
    `  "platform": "${platform}",`,
    '  "bindings": [',
    catalog.bindings.map(row => `    ${JSON.stringify(row)}`).join(',\n'),
    '  ],',
    '  "unbound": [',
    catalog.unbound.map(command => `    ${JSON.stringify(command)}`).join(',\n'),
    '  ],',
    `  "unboundPlatformOverrides": ${JSON.stringify(catalog.unboundPlatformOverrides)}`,
    '}',
    '',
  ];
  output.set(`app/assets/default_keybindings/${platform}.json`, lines.join('\n'));
  console.log(`${platform}: ${catalog.bindings.length} bindings, ${catalog.unbound.length} unbound, ${catalog.bindings.filter(row => row.dispatched).length} projected`);
}
dart.push('};', '', 'const pinnedDefaultWhen = <String, String>{');
for (const [command, condition] of conditions) {
  if (condition) dart.push(`    ${dartString(command)}:`, `        ${dartString(condition)},`);
}
dart.push('};', '');
output.set('app/lib/workbench/default_keybindings.g.dart', dart.join('\n'));
for (const [path, content] of output) {
  const destination = fileURLToPath(new URL(`../../${path}`, import.meta.url));
  if (mode === '--write') await writeFile(destination, content);
  else if ((await readFile(destination, 'utf8')).replaceAll('\r\n', '\n') !== content) {
    throw new Error(`Regenerate ${path} with --write`);
  }
}
