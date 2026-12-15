import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { readFile, writeFile } from 'node:fs/promises';
import path from 'node:path';
import { fileURLToPath, pathToFileURL } from 'node:url';

const referenceCommit = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const defaultOutput = fileURLToPath(new URL(
  '../../scripts/html-language-server/configuration_schema_data.json', import.meta.url,
));
const [source, archive, output = defaultOutput] = process.argv.slice(2);
if (!source || !archive) {
  throw new Error('Usage: node export-lng-14-config-schemas.mjs <Code-OSS checkout> <js-debug VSIX> [output]');
}

const commit = execFileSync('git', ['-C', source, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim();
if (commit !== referenceCommit) throw new Error('Expected Code-OSS ' + referenceCommit);
const jsonFile = async (...segments) => JSON.parse(await readFile(path.join(source, ...segments), 'utf8'));
const load = pathInOut => import(pathToFileURL(path.resolve(source, 'out/vs', pathInOut)).href);

const product = await jsonFile('product.json');
const debuggerExtension = product.builtInExtensions.find(row => row.name === 'ms-vscode.js-debug');
const archiveDigest = createHash('sha256').update(await readFile(archive)).digest('hex');
if (archiveDigest !== debuggerExtension.sha256) throw new Error('js-debug archive does not match product.json');
const [debugManifest, debugMessages] = JSON.parse(execFileSync('python', [
  '-c', [
    'import json, sys, zipfile',
    'with zipfile.ZipFile(sys.argv[1]) as source:',
    '    print(json.dumps([json.loads(source.read("extension/" + name))',
    '                      for name in ("package.json", "package.nls.json")]))',
  ].join('\n'), archive,
], { encoding: 'utf8', maxBuffer: 2 * 1024 * 1024 }));

const { default: tasksV1 } = await load('workbench/contrib/tasks/common/jsonSchema_v1.js');
const { default: tasksV2, updateTaskDefinitions, updateProblemMatchers } =
  await load('workbench/contrib/tasks/common/jsonSchema_v2.js');
const { ExtensionsRegistry } = await load('workbench/services/extensions/common/extensionsRegistry.js');
const taskPoint = ExtensionsRegistry.getExtensionPoints().find(point => point.name === 'taskDefinitions');
const inventory = JSON.parse(await readFile(new URL(
  '../../docs/plans/vscode-builtin-manifests.json', import.meta.url,
), 'utf8'));
if (inventory.sourceRef !== referenceCommit) throw new Error('The extension inventory uses another commit');
const taskExtensions = [];
const taskOwners = {};
for (const entry of inventory.manifests) {
  const manifest = await jsonFile(entry.path);
  const definitions = manifest.contributes?.taskDefinitions;
  if (!Array.isArray(definitions) || definitions.length === 0) continue;
  const owner = (manifest.publisher + '.' + manifest.name).toLowerCase();
  for (const definition of definitions) taskOwners[definition.type] = owner;
  taskExtensions.push({
    description: { identifier: { value: owner } },
    value: definitions,
    collector: { error(message) { throw new Error(owner + ': ' + message); } },
  });
}
taskPoint.acceptUsers(taskExtensions);
updateTaskDefinitions();
updateProblemMatchers();
const tasks = {
  id: 'vscode://schemas/tasks',
  title: 'Tasks',
  type: 'object',
  allowTrailingCommas: true,
  allowComments: true,
  default: { version: '2.0.0', tasks: [] },
  definitions: { ...tasksV1.definitions, ...tasksV2.definitions },
  oneOf: [...tasksV2.oneOf, ...tasksV1.oneOf],
};

const { launchSchema: launch } = await load('workbench/contrib/debug/common/debugSchemas.js');
const { Debugger } = await load('workbench/contrib/debug/common/debugger.js');
const { AdapterManager } = await load('workbench/contrib/debug/browser/debugAdapterManager.js');
// Compose the shipped schema from manifest data through the pinned schema routines.
const debuggers = JSON.parse(JSON.stringify(debugManifest.contributes.debuggers), (_, value) => {
  if (typeof value !== 'string') return value;
  const match = /^%([^%]+)%$/.exec(value);
  return match ? debugMessages[match[1]] ?? value : value;
}).map(contribution => ({
  type: contribution.type,
  label: contribution.label ?? contribution.type,
  enabled: true,
  debuggerContribution: contribution,
  configurationSnippets: contribution.configurationSnippets,
  getSchemaAttributes: Debugger.prototype.getSchemaAttributes,
  logService: { warn(message) { process.stderr.write(message + '\n'); } },
}));
AdapterManager.prototype.updateDebugAdapterSchema.call({ debuggers, taskLabels: [] });
const pointer = value => value.replaceAll('~', '~0').replaceAll('/', '~1');
const launchItems = launch.properties.configurations.items;
// Store each launch variant once while preserving the upstream platform shapes.
launchItems.oneOf = launchItems.oneOf.map(variant => {
  const { type, request } = variant.properties;
  const name = type.enum[0] + ':' + request.enum[0];
  const ref = '#/definitions/' + pointer(name);
  const platform = launch.definitions[name + ':platform'];
  for (const key of Object.keys(platform.properties)) {
    if (key !== 'windows' && key !== 'osx' && key !== 'linux') {
      platform.properties[key] = { $ref: ref + '/properties/' + pointer(key) };
    }
  }
  launch.definitions[name] = variant;
  return { $ref: ref };
});

const configEditing = await jsonFile('extensions', 'configuration-editing', 'package.json');
const npm = await jsonFile('extensions', 'npm', 'package.json');
const associations = [...configEditing.contributes.jsonValidation, ...npm.contributes.jsonValidation]
  .filter(row => [tasks.id, launch.id, 'https://www.schemastore.org/package', 'https://www.schemastore.org/bower']
    .includes(row.url));
await writeFile(output, JSON.stringify({
  referenceCommit, debuggerExtension: {
    id: debuggerExtension.name, version: debuggerExtension.version, sha256: archiveDigest,
  },
  associations, tasks, taskOwners, launch,
}) + '\n');
