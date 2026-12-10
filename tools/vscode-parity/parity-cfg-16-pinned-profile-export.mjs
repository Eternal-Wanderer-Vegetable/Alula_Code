// Produce a real .code-profile using the pinned local Code-OSS exporter.
const assert = globalThis.require('node:assert/strict');
const { readFile, writeFile } = globalThis.require('node:fs/promises');

const out = globalThis._VSCODE_FILE_ROOT;
const load = (path) => import(new URL(path, out).href);
const resource = (name) => load('vs/workbench/services/userDataProfile/browser/' + name + '.js');
const [
  { VSBuffer }, { URI }, { extUri }, { NullLogService }, { Disposable },
  { FileOperationError }, { UserDataProfileImportExportService },
] = await Promise.all([
  load('vs/base/common/buffer.js'),
  load('vs/base/common/uri.js'),
  load('vs/base/common/resources.js'),
  load('vs/platform/log/common/log.js'),
  load('vs/base/common/lifecycle.js'),
  load('vs/platform/files/common/files.js'),
  resource('userDataProfileImportExportService'),
]);

const target = process.env.ALULA_CFG16_PINNED_EXPORT;
assert.ok(target, 'Provide an isolated output path as ALULA_CFG16_PINNED_EXPORT.');
const loc = (path) => URI.from({ scheme: 'inmemory', path: '/fixture/' + path });
const source = {
  id: 'fixture',
  name: 'Pinned Import',
  icon: 'book',
  location: loc('profile'),
  settingsResource: loc('settings.json'),
  keybindingsResource: loc('keybindings.json'),
  snippetsHome: loc('snippets'),
  tasksResource: loc('tasks.json'),
  globalStorageHome: loc('global'),
  mcpResource: loc('mcp.json'),
  languageModelsResource: loc('languageModels.json'),
  promptsHome: loc('prompts'),
  extensionsResource: loc('extensions.json'),
  cacheHome: loc('cache'),
};
const contents = new Map([
  [source.settingsResource.toString(), '{\r\n  // pinned 😀\r\n  "editor.fontSize": 23,\r\n'
    + '  "files.exclude": {"import-hidden.txt": true}\r\n}\r\n'],
  [source.keybindingsResource.toString(), '[{"key":"f8","command":"editor.action.insertFinalNewLine"}]'],
  [source.tasksResource.toString(), '{"version":"2.0.0","tasks":[{"label":"Pinned task","type":"shell","command":"echo pinned"}]}'],
  [extUri.joinPath(source.snippetsHome, 'javascript.json').toString(), '{"Pinned":{"prefix":"pin","body":"// pinned 😀"}}'],
]);
const uriService = { extUri };
const log = new NullLogService();
const product = { urlProtocol: 'code-oss' };
const logins = { activateByEvent: async () => {} };
const syncUtil = {
  resolveFormattingOptions: async () => ({ tabSize: 2, insertSpaces: true, eol: '\r\n' }),
};
const fileService = {
  registerProvider: () => new Disposable(),
  readFile: async (uri) => {
    const text = contents.get(uri.toString());
    if (text === undefined) throw new FileOperationError('fixture file missing', 1);
    return { value: VSBuffer.fromString(text) };
  },
  writeFile: async (uri, value) => contents.set(uri.toString(), value.toString()),
  resolve: async (folder) => {
    const prefix = folder.toString() + '/';
    return {
      children: [...contents.keys()].filter((key) => key.startsWith(prefix))
        .map((key) => ({ resource: URI.parse(key) })),
    };
  },
};
const descriptor = { id: 'demo.reference', uuid: 'pinned-fixture' };
const profileStorage = {
  readStorageData: async () => new Map([
    ['workbench.panel.alignment', { value: 'right', target: 0 }],
    ['workbench.activity.showAccounts', { value: 'false', target: 0 }],
    ['unrelated.machine', { value: 'ignored', target: 1 }],
  ]),
  withProfileScopedStorageService: async (_profile, useStorage) => useStorage({}),
};
const services = {
  createChild: () => ({
    dispose() {},
    createInstance: () => ({ dispose() {}, getDisabledExtensions: () => [descriptor] }),
  }),
  createInstance: (type, ...args) => {
    switch (type.name) {
      case 'FileUserDataProfileContentHandler': return new type(
        {
          showSaveDialog: async () => URI.file(target),
          defaultFilePath: async () => extUri.dirname(URI.file(target)),
        }, uriService, fileService, product,
        { create: async ([file]) => writeFile(file.resource.fsPath, file.value, 'utf8') },
      );
      case 'UserDataProfileExportState': return new type(...args, {}, fileService, services);
      case 'SettingsResource': return new type(fileService, syncUtil, log);
      case 'KeybindingsResource':
      case 'TasksResource': return new type(fileService, log);
      case 'SnippetsResource': return new type(fileService, uriService, log);
      case 'GlobalStateResource': return new type({}, profileStorage, log);
      case 'ExtensionsResource': return new type(
        {
          getInstalled: async () => [{
            identifier: descriptor,
            manifest: { displayName: 'Pinned Fixture', version: '1.2.0' },
            pinned: true,
            isBuiltin: false,
            isApplicationScoped: false,
          }],
        }, {}, profileStorage, services, log,
      );
      case 'SnippetsResourceTreeItem': return new type(...args, services, uriService);
      case 'ExtensionsResourceExportTreeItem': return new type(...args, services);
      case 'GlobalStateResourceExportTreeItem':
      case 'SettingsResourceTreeItem':
      case 'KeybindingsResourceTreeItem':
      case 'TasksResourceTreeItem': return new type(...args, uriService, services);
      default: throw new Error('Unexpected Code-OSS resource ' + type.name);
    }
  },
};

suite('parity-cfg-16 Code-OSS produces a local profile', () => {
  test('exports six real resource wrappers into a file', async () => {
    const exporter = new UserDataProfileImportExportService(
      services, {}, {}, {}, logins, {}, { withProgress: async (_, run) => run({ report() {} }) },
      { info: async () => {} }, {}, {}, {}, product, uriService,
    );
    try {
      await exporter.exportProfile(source);
      const template = JSON.parse(await readFile(target, 'utf8'));
      assert.equal(template.name, 'Pinned Import');
      assert.deepEqual(new Set(Object.keys(template)), new Set([
        'name', 'icon', 'settings', 'keybindings', 'tasks', 'snippets', 'globalState', 'extensions',
      ]));
      assert.equal(JSON.parse(template.globalState).storage['workbench.activity.showAccounts'], 'false');
      assert.equal(JSON.parse(template.extensions)[0].version, '1.2.0');
    } finally {
      exporter.dispose();
    }
  });
});
