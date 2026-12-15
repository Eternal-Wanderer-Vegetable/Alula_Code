import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { getLanguageService } from 'vscode-json-languageservice';
import { TextDocument } from 'vscode-languageserver-textdocument';
import {
  launchSchemaId, packageSchemas, projectConfigurationSchemas, tasksSchemaId,
} from './configuration_schemas.mjs';

function configuredService(kind, contributions = {}) {
  const uri = { tasks: tasksSchemaId, launch: launchSchemaId, workspace: 'vscode://schemas/workspaceConfig' }[kind];
  const service = getLanguageService({});
  service.configure({
    schemas: projectConfigurationSchemas(kind, uri, { type: 'object' }, contributions),
  });
  return service;
}

async function validate(service, text, name = 'fixture.jsonc') {
  const doc = TextDocument.create('file:///workspace/' + name, 'jsonc', 1, text);
  return service.doValidation(doc, service.parseJSONDocument(doc), {
    comments: 'ignore', trailingCommas: 'ignore',
  });
}

test('tasks retain platform fields and validate contributed task definitions', async () => {
  const valid = {
    version: '2.0.0',
    windows: { command: 'echo Windows' },
    tasks: [{
      label: 'demo', type: 'shell', command: 'echo demo',
      windows: { command: 'echo Windows' }, linux: { command: 'echo Linux' },
      presentation: { reveal: 'always' },
    }],
  };
  const service = configuredService('tasks');
  assert.deepEqual(await validate(service, JSON.stringify(valid)), []);
  valid.windows.command = 87;
  const invalidInput = JSON.stringify(valid, null, 2);
  const overrideLine = invalidInput.split('\n').findIndex(line => line.includes('"command": 87'));
  const invalid = await validate(service, invalidInput);
  assert.ok(invalid.some(item => item.range.start.line === overrideLine), JSON.stringify(invalid));

  const local = { type: 'fixture', required: ['size'], properties: { size: { type: 'integer', minimum: 1 } } };
  const input = size => JSON.stringify({ version: '2.0.0', tasks: [{ type: 'fixture', size }] });
  const contributed = configuredService('tasks', { tasks: [local] });
  assert.deepEqual(await validate(contributed, input(2)), []);
  assert.ok((await validate(contributed, input(-1))).length > 0);
  assert.ok((await validate(configuredService('tasks'), input(2))).length > 0);
});

test('launch profiles preserve platform variants and accept only registered debug attributes', async () => {
  const launch = {
    version: '0.2.0',
    configurations: [{
      name: 'Sample', type: 'node', request: 'launch',
      program: '${workspaceFolder}/main.js', windows: { cwd: 'C:/work' },
    }],
    compounds: [{ name: 'All', configurations: ['Sample'] }],
  };
  const shipped = configuredService('launch');
  assert.deepEqual(await validate(shipped, JSON.stringify(launch)), []);
  launch.configurations[0].windows.cwd = 42;
  assert.ok((await validate(shipped, JSON.stringify(launch))).length > 0);

  const adapter = {
    type: 'fixture-debug',
    configurationAttributes: {
      launch: { required: ['programPath'], properties: { programPath: { type: 'string' } } },
    },
  };
  const local = configuredService('launch', { debuggers: [adapter] });
  const variant = { name: 'Local', type: adapter.type, request: 'launch', programPath: 'main.fixture' };
  assert.deepEqual(await validate(local, JSON.stringify({ configurations: [variant] })), []);
  assert.ok((await validate(shipped, JSON.stringify({ configurations: [variant] }))).length > 0);
  variant.programPath = false;
  assert.ok((await validate(local, JSON.stringify({ configurations: [variant] }))).length > 0);
});

test('workspace sections resolve the same tasks and launch schemas', async () => {
  const workspace = {
    tasks: { version: '2.0.0', tasks: [{ type: 'shell', label: 'Build', command: 'echo demo' }] },
    launch: { configurations: [{ name: 'JS', type: 'node', request: 'launch', program: 'app.js' }] },
  };
  const service = configuredService('workspace');
  assert.deepEqual(await validate(service, JSON.stringify(workspace)), []);
  workspace.tasks.tasks[0].command = false;
  workspace.launch.configurations[0].program = true;
  const diagnostics = await validate(service, JSON.stringify(workspace, null, 2));
  assert.ok(diagnostics.some(item => item.range.start.line < 12), JSON.stringify(diagnostics));
  assert.ok(diagnostics.some(item => item.range.start.line >= 12), JSON.stringify(diagnostics));
});

test('only the fixed package basenames use the registered remote schema URLs', async () => {
  const data = JSON.parse(readFileSync(new URL('./configuration_schema_data.json', import.meta.url)));
  const expected = data.associations.filter(row => row.url.startsWith('https://'))
    .map(row => ({ uri: row.url, fileMatch: [row.fileMatch] }));
  assert.deepEqual(packageSchemas(true), expected);
  assert.deepEqual(packageSchemas(false), []);
  const requested = [];
  const service = getLanguageService({
    schemaRequestService: async uri => {
      requested.push(uri);
      return JSON.stringify({ properties: { name: { type: 'string' } } });
    },
  });
  service.configure({ schemas: packageSchemas(true) });
  assert.deepEqual(await validate(service, '{"name": 4}', 'other-package.json'), []);
  assert.deepEqual(requested, []);
  assert.equal((await validate(service, '{"name": 4}', 'package.json')).length, 1);
  assert.equal((await validate(service, '{"name": 4}', 'bower.json')).length, 1);
  assert.deepEqual(requested, expected.map(row => row.uri));
});
