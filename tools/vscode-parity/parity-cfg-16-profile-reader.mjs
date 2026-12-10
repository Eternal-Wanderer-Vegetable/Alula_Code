// Run in the pinned Code-OSS Electron unit test runner (see #232 evidence).
const assert = globalThis.require('node:assert/strict');
const { readFile } = globalThis.require('node:fs/promises');
const { join } = globalThis.require('node:path');

const out = globalThis._VSCODE_FILE_ROOT;
const load = (path) => import(new URL(path, out).href);
const resource = (name) => load('vs/workbench/services/userDataProfile/browser/' + name + '.js');
const [
  { VSBuffer }, { URI }, { extUri }, { NullLogService },
  { UserDataProfileImportExportService }, { SettingsResource },
  { KeybindingsResource }, { SnippetsResource }, { TasksResource },
  { GlobalStateResource }, { ExtensionsResource },
] = await Promise.all([
  load('vs/base/common/buffer.js'),
  load('vs/base/common/uri.js'),
  load('vs/base/common/resources.js'),
  load('vs/platform/log/common/log.js'),
  resource('userDataProfileImportExportService'),
  resource('settingsResource'),
  resource('keybindingsResource'),
  resource('snippetsResource'),
  resource('tasksResource'),
  resource('globalStateResource'),
  resource('extensionsResource'),
]);

const fixtures = process.env.ALULA_CFG16_PROFILE_FIXTURES;
assert.ok(fixtures, 'Point ALULA_CFG16_PROFILE_FIXTURES to the two exported files.');
const expected = ['settings', 'keybindings', 'snippets', 'tasks', 'extensions', 'globalState'];
const originalSnippet = '{"Demo":{"prefix":"lab","body":"profile 😀"}}';

function harness() {
  const writes = new Map();
  const fileService = {
    canHandleResource: async (uri) => uri.scheme === 'file',
    readFile: async (uri) => ({
      value: uri.scheme === 'file'
        ? VSBuffer.wrap(await readFile(uri.fsPath))
        : VSBuffer.fromString(writes.get(uri.path) ?? '{}'),
    }),
    writeFile: async (uri, data) => writes.set(uri.path, data.toString()),
  };
  const uris = { extUri };
  const product = { urlProtocol: 'code-oss' };
  const services = {
    createInstance: (type) => new type(undefined, uris, fileService, product),
  };
  const reader = new UserDataProfileImportExportService(
    services, {}, {}, {}, {}, {}, {}, {}, {}, {}, {}, product, uris,
  );
  const loc = (name) => URI.from({ scheme: 'inmemory', path: '/' + name });
  const destination = {
    settingsResource: loc('settings.json'),
    keybindingsResource: loc('keybindings.json'),
    tasksResource: loc('tasks.json'),
    snippetsHome: loc('snippets'),
  };
  const log = new NullLogService();
  return { reader, fileService, destination, writes, uris, log };
}

suite('parity-cfg-16 Alula export read by pinned Code-OSS', () => {
  test('the local reader resolves and applies each of the six selected resources', async () => {
    const { reader, fileService, destination, writes, uris, log } = harness();
    try {
      const template = await reader.resolveProfileTemplate(URI.file(join(fixtures, 'full.code-profile')));
      assert.equal(template?.name, 'Portable Demo');
      assert.equal(template.icon, 'book');
      for (const key of expected) assert.equal(typeof template[key], 'string', key);
      assert.deepEqual(new Set(Object.keys(template)), new Set(['name', 'icon', ...expected]));

      const syncUtil = {
        resolveFormattingOptions: async () => ({ tabSize: 2, insertSpaces: true, eol: '\r\n' }),
      };
      await new SettingsResource(fileService, syncUtil, log).apply(template.settings, destination);
      assert.match(writes.get('/settings.json'), /"editor\.fontSize": 19/);
      assert.doesNotMatch(writes.get('/settings.json'), /php\.validate\.executablePath/);

      await new KeybindingsResource(fileService, log).apply(template.keybindings, destination);
      assert.equal(JSON.parse(template.keybindings).platform, 3);
      assert.equal(JSON.parse(writes.get('/keybindings.json'))[0].key, 'f8');

      await new TasksResource(fileService, log).apply(template.tasks, destination);
      assert.equal(JSON.parse(writes.get('/tasks.json')).tasks[0].label, 'Profile Task');

      await new SnippetsResource(fileService, uris, log).apply(template.snippets, destination);
      assert.equal(writes.get('/snippets/javascript.json'), originalSnippet);
      assert.equal(writes.has('/snippets/notes.txt'), false);

      const extensions = await new ExtensionsResource().getProfileExtensions(template.extensions);
      assert.deepEqual(extensions, [{
        identifier: { id: 'demo.requirement', uuid: 'test' },
        version: '1.5.0',
        preRelease: true,
        disabled: true,
      }]);

      const state = new Map();
      const storage = { keys: () => [] };
      const profileStorage = {
        updateStorageData: async (_profile, data) => {
          for (const [key, value] of data) state.set(key, value);
        },
      };
      await new GlobalStateResource(storage, profileStorage, log).apply(template.globalState, destination);
      assert.equal(state.get('workbench.panel.alignment'), 'right');
      assert.equal(state.get('workbench.activity.showAccounts'), 'false');
      assert.equal(JSON.parse(state.get('workbench.activity.pinnedViewlets2'))[0].id, 'workbench.view.scm');
      assert.equal(JSON.parse(state.get('views.customizations')).viewContainerLocations['workbench.view.search'], 2);
      assert.equal(JSON.parse(state.get('alula.profile.uiState'))['views.customizations'].problemsBadgeHidden, true);
      assert.equal(state.has('panelGroupPaneWeights'), false);
      assert.equal(state.has('DIRTY_SESSIONS_NEVER_EXPORT'), false);
    } finally {
      reader.dispose();
    }
  });

  test('partial export exposes exactly two selected resources to the local reader', async () => {
    const { reader } = harness();
    try {
      const template = await reader.resolveProfileTemplate(URI.file(join(fixtures, 'partial.code-profile')));
      assert.equal(template?.name, 'Portable Demo');
      assert.deepEqual(new Set(Object.keys(template)), new Set(['name', 'icon', 'settings', 'extensions']));
      assert.equal(JSON.parse(template.extensions)[0].identifier.id, 'demo.requirement');
    } finally {
      reader.dispose();
    }
  });
});
