import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';

const source = path.resolve(process.argv[2]);
const load = createRequire(path.join(source, 'package.json'));
const { chromium } = load('playwright');
const { build } = load('./build/node_modules/esbuild');
const metadata = JSON.parse(await readFile(new URL('../../docs/plans/vscode-builtin-manifests.json', import.meta.url)));
const commit = execFileSync('git', ['-C', source, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
if (commit !== metadata.sourceRef) throw new Error('Code-OSS reference mismatch');
const modules = [
  'contrib/codeEditor/common/languageConfigurationExtensionPoint',
  'services/themes/common/colorThemeSchema',
  'services/themes/common/fileIconThemeSchema',
  'services/themes/common/productIconThemeSchema',
  'services/actions/common/menusExtensionPoint',
  'api/common/configurationExtensionPoint',
  'services/language/common/languageService',
  'contrib/tasks/common/jsonSchema_v2',
  'api/browser/statusBarExtensionPoint',
  'api/browser/viewsExtensionPoint',
  'api/common/jsonValidationExtensionPoint',
  'contrib/customEditor/common/extensionPoint',
  'contrib/debug/common/debugSchemas',
  'contrib/debug/common/debugVisualizers',
  'contrib/editSessions/browser/editSessions.contribution',
  'contrib/localization/common/localization.contribution',
  'contrib/mcp/common/discovery/extensionMcpDiscovery',
  'contrib/notebook/browser/notebookExtensionPoint',
  'contrib/remoteCodingAgents/browser/remoteCodingAgents.contribution',
  'contrib/snippets/browser/snippetsService',
  'contrib/speech/browser/speechService',
  'contrib/tasks/common/problemMatcher',
  'contrib/tasks/common/taskDefinitionRegistry',
  'contrib/terminal/common/terminalExtensionPoints',
  'contrib/terminalContrib/quickFix/browser/terminalQuickFixService',
  'contrib/welcomeGettingStarted/browser/gettingStartedExtensionPoint',
  'contrib/welcomeViews/common/viewsWelcome.contribution',
  'services/authentication/browser/authenticationService',
  'services/dataChannel/browser/dataChannelService',
  'services/keybinding/browser/keybindingService',
  'services/label/common/labelService',
  'services/remote/common/remoteExplorerService',
  'services/textMate/common/TMGrammars',
  'services/themes/browser/cssExtensionPoint',
  'services/themes/common/colorExtensionPoint',
  'services/themes/common/iconExtensionPoint',
  'services/themes/common/themeExtensionPoints',
  'services/themes/common/tokenClassificationExtensionPoint'
];
const resolveDir = path.join(source, 'out/vs');
const bundle = await build({
  stdin: {
    resolveDir,
    contents: [
      "import { Registry } from './platform/registry/common/platform.js';",
      "import { Extensions } from './platform/jsonschemas/common/jsonContributionRegistry.js';",
      ...modules.map((name, i) => "import * as m" + i + " from './workbench/" + name + ".js';"),
      'for(const m of [' + modules.map((_, i) => 'm'+i).join(',') + ']) {',
      '  for (const [key,fn] of Object.entries(m)) if (/^register\\w+Theme(?:Schemas|ExtensionPoint)$/.test(key)) fn();',
      '}',
      'globalThis.schemas = Registry.as(Extensions.JSONContribution).getSchemaContributions().schemas;',
    ].join('\n')
  },
  bundle: true, write: false, define: { 'import.meta.url': '"about:blank"' }, loader: { '.css': 'empty' }, platform: 'browser', sourcemap: false,
});
const browser = await chromium.launch(process.argv[3] ? { executablePath: process.argv[3] } : {});
const output = new URL('../../scripts/html-language-server/', import.meta.url);
try {
  const page = await browser.newPage();
  await page.route('**/*', route => route.abort());
  page.on('pageerror', error => console.error(error.message));
  await page.addScriptTag({ content: bundle.outputFiles[0].text });
  const schemas = await page.evaluate(() => JSON.parse(JSON.stringify(globalThis.schemas)));
  const product = JSON.parse(await readFile(path.join(source, 'product.json')));
  const manifest = JSON.parse(await readFile(path.join(source, 'extensions/extension-editing/package.json')));
  const ids = new Set(manifest.contributes.jsonValidation.map(row => row.url));
  const associations = manifest.contributes.jsonValidation.map(({fileMatch,url}) => ({
    fileMatch: [fileMatch].flat(), uri: url,
  }));
  for (const name of ['icons','workbench-colors','textmate-colors','token-styling','settings/resourceLanguage']) {
    ids.add('vscode://schemas/' + name);
  }
  // ConfigurationService populates these two dynamically after settings registration.
  const inventory = await readFile(new URL(
    '../../docs/diagnostics/2026-12-07-p07/cfg-01-inventory.ndjson', import.meta.url), 'utf8');
  const defaults = {};
  const language = schemas['vscode://schemas/settings/resourceLanguage'].properties;
  for (const line of inventory.trim().split(/\r?\n/)) {
    const row = JSON.parse(line);
    if (row.kind !== 'setting' || row.decision !== 'included') continue;
    const host = Object.values(row.platform.host).find(entry => entry.state === 'observed');
    if (!host || host.disallowConfigurationDefault ||
        !['window','resource','machine-overridable','language-overridable'].includes(host.scope)) continue;
    const {type,minimum,maximum} = host;
    defaults[row.key] = {type,minimum,maximum};
    if (host.scope === 'language-overridable') language[row.key] = defaults[row.key];
  }
  const defaultsId = 'vscode://schemas/settings/configurationDefaults';
  ids.add(defaultsId);
  schemas[defaultsId] = {
    type: 'object', properties: defaults,
    patternProperties: { '^(\\[[^\\]]+\\])+$': { $ref: 'vscode://schemas/settings/resourceLanguage' } },
    additionalProperties: true,
  };
  const data = {
    commit, associations,
    languages: [...new Set(['plaintext', ...metadata.manifests.flatMap(m => m.languages.map(l => l.id)).filter(Boolean)])].sort(),
    schemas: Object.fromEntries([...ids].map(id => {
      if (!schemas[id]) throw new Error('Missing ' + id);
      return [id, schemas[id]];
    })),
    badgeProviders: product.extensionAllowedBadgeProviders ?? [],
    badgePatterns: product.extensionAllowedBadgeProvidersRegex ?? [],
    proposals: product.extensionEnabledApiProposals ?? {},
  };
  console.log(Object.keys(data.schemas['vscode://schemas/vscode-extensions'].properties.contributes.properties));
  await writeFile(new URL('extension_schema_data.json', output), JSON.stringify(data)+'\n');
} finally {
  await browser.close();
}
const parser = await build({
  stdin: { resolveDir, contents: "export {validateWhenClauses} from './platform/contextkey/common/contextkey.js';" },
  bundle: true, write: false, format: 'esm', minify: true, platform: 'node',
  supported: { 'template-literal': false },
});
await writeFile(new URL('extension_when.generated.mjs', output),
  '// Code-OSS ' + commit + ', Copyright Microsoft Corporation, MIT. See extension_schema_data.NOTICE.md\n' +
  parser.outputFiles[0].text);
