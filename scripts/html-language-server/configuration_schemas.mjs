import { readFileSync } from 'node:fs';

export const tasksSchemaId = 'vscode://schemas/tasks';
export const launchSchemaId = 'vscode://schemas/launch';
const packageAssociations = [
  { uri: 'https://www.schemastore.org/package', fileMatch: ['package.json'] },
  { uri: 'https://www.schemastore.org/bower', fileMatch: ['bower.json'] },
];
let schemaData;

export function packageSchemas(enabled) {
  return enabled ? structuredClone(packageAssociations) : [];
}

function schemaPointer(name) {
  return name.replaceAll('~', '~0').replaceAll('/', '~1');
}

function tasksSchema(data, contributions) {
  const schema = structuredClone(data.tasks);
  const taskItems = schema.definitions.taskRunnerConfiguration2.properties.tasks.items;
  const disabled = new Set(contributions.disabledBuiltIns);
  taskItems.oneOf = taskItems.oneOf.filter(item =>
    !disabled.has(data.taskOwners[item.properties?.type?.enum?.[0]]));
  const types = new Set(taskItems.oneOf.map(item => item.properties?.type?.enum?.[0]));
  const template = taskItems.oneOf.find(item => item.properties?.customize);
  for (const task of contributions.tasks ?? []) {
    if (!template || typeof task?.type !== 'string' || !task.type || types.has(task.type)) continue;
    const variant = structuredClone(template);
    delete variant.properties.customize;
    variant.properties = {
      ...variant.properties,
      ...task.properties,
      type: { type: 'string', enum: [task.type] },
    };
    variant.required = [
      'type',
      ...(Array.isArray(task.required) ? task.required.filter(key => typeof key === 'string') : []),
    ];
    taskItems.oneOf.push(variant);
    types.add(task.type);
  }
  return schema;
}

function launchSchema(data, contributions) {
  const schema = structuredClone(data.launch);
  const items = schema.properties.configurations.items;
  if (contributions.disabledBuiltIns?.includes(data.debuggerExtension.id)) {
    items.oneOf = [];
    items.defaultSnippets = [];
    schema.definitions = { common: schema.definitions.common };
  }
  for (const adapter of contributions.debuggers ?? []) {
    if (typeof adapter?.type !== 'string' || !adapter.type ||
      !adapter.configurationAttributes || typeof adapter.configurationAttributes !== 'object') continue;
    for (const [request, attributes] of Object.entries(adapter.configurationAttributes)) {
      if (!attributes || typeof attributes !== 'object' || Array.isArray(attributes)) continue;
      const key = adapter.type + ':' + request;
      if (Object.hasOwn(schema.definitions, key)) continue;
      const ref = '#/definitions/' + schemaPointer(key);
      const platformKey = key + ':platform';
      const common = Object.fromEntries(Object.keys(schema.definitions.common.properties)
        .map(name => [name, { $ref: '#/definitions/common/properties/' + schemaPointer(name) }]));
      const properties = {
        ...attributes.properties, ...common,
        type: { enum: [adapter.type], description: 'Debug adapter type.' },
        request: { enum: [request], description: 'Debug request type.' },
      };
      schema.definitions[platformKey] = {
        type: 'object',
        additionalProperties: false,
        properties: Object.fromEntries(Object.entries(properties)
          .filter(([name]) => name !== 'type' && name !== 'request' && name !== 'name')),
      };
      const platform = { $ref: '#/definitions/' + schemaPointer(platformKey) };
      schema.definitions[key] = {
        ...attributes,
        type: 'object',
        additionalProperties: false,
        required: [...new Set([
          'name', 'type', 'request',
          ...(Array.isArray(attributes.required) ? attributes.required.filter(key => typeof key === 'string') : []),
        ])],
        properties: { ...properties, windows: platform, osx: platform, linux: platform },
      };
      items.oneOf.push({ $ref: ref });
    }
    if (Array.isArray(adapter.configurationSnippets)) {
      items.defaultSnippets.push(...adapter.configurationSnippets.slice(0, 32));
    }
  }
  // Compound names can refer to another workspace folder.
  const names = schema.properties.compounds.items.properties.configurations.items.oneOf;
  delete names[0].enum;
  names[0].type = 'string';
  for (const property of Object.values(names[1].properties)) {
    delete property.enum;
    property.type = 'string';
  }
  return schema;
}

// Mirrors the two per-resource schemas in snippets.contribution.ts. A file
// scoped to a language cannot opt in to additional languages with "scope".
function snippetSchema(id, global) {
  const strings = { type: ['string', 'array'], items: { type: 'string' } };
  const properties = {
    prefix: { type: ['string', 'array'], description: 'Triggers for this snippet.' },
    isFileTemplate: { type: 'boolean', description: 'Populate an entire file.' },
    body: { ...strings, description: 'Snippet text, with tab stops such as $1 and $0.' },
    description: { type: ['string', 'array'] },
    include: { ...strings, description: 'File patterns to include.' },
    exclude: { ...strings, description: 'File patterns to exclude.' },
  };
  if (global) properties.scope = { type: 'string', description: 'Comma-separated language identifiers.' };
  const template = global
    ? { scope: '${2:scope}', prefix: '${3:prefix}', body: '${4:snippet}', description: '${5:description}' }
    : { prefix: '${2:prefix}', body: '${3:snippet}', description: '${4:description}' };
  return {
    id, type: 'object', allowComments: true, allowTrailingCommas: true,
    description: 'User snippet configuration',
    defaultSnippets: [{ label: 'Empty snippet', body: { '${1:snippetName}': template } }],
    additionalProperties: { type: 'object', required: ['body'], properties, additionalProperties: false },
  };
}

export function projectConfigurationSchemas(kind, uri, schema, contributions = {}) {
  if (kind === 'snippets' || kind === 'global-snippets') {
    return [{ uri, fileMatch: ['*'], schema: snippetSchema(uri, kind === 'global-snippets') }];
  }
  if (kind !== 'tasks' && kind !== 'launch' && kind !== 'workspace') {
    return [{ uri, fileMatch: ['*'], schema }];
  }
  schemaData ??= JSON.parse(readFileSync(new URL('./configuration_schema_data.json', import.meta.url), 'utf8'));
  if (kind === 'tasks') {
    return [{ uri: tasksSchemaId, fileMatch: ['*'], schema: tasksSchema(schemaData, contributions) }];
  }
  if (kind === 'launch') {
    return [{ uri: launchSchemaId, fileMatch: ['*'], schema: launchSchema(schemaData, contributions) }];
  }
  return [
    { uri: tasksSchemaId, schema: tasksSchema(schemaData, contributions) },
    { uri: launchSchemaId, schema: launchSchema(schemaData, contributions) },
    {
      uri, fileMatch: ['*'],
      schema: {
        ...schema,
        properties: {
          ...schema.properties,
          tasks: { $ref: tasksSchemaId },
          launch: { $ref: launchSchemaId },
        },
      },
    },
  ];
}
