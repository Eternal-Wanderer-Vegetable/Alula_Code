// Pinned Git and terminal code. The two extension hosts, shell launches, IPC
// transport, documents, prompts and editor tabs are in memory. No real PTY.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { EventEmitter } = require('node:events');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
const response = require('node:crypto').randomUUID();
let phase = 'reference';
function check(condition) {
  if (!condition) throw new Error('Fixture assertion failed');
}
function publicOnly(...values) {
  check(!JSON.stringify(values).includes(response));
}
const logger = { trace: publicOnly, error: publicOnly, warn: publicOnly };
const read = file => fs.readFileSync(path.join(ref, file), 'utf8');
const git = 'extensions/git/src/';
const terminal = 'src/vs/platform/terminal/common/';
const browser = 'src/vs/workbench/contrib/terminal/browser/';
function source(file, ...names) {
  const unit = ts.createSourceFile(file, read(file + '.ts'), ts.ScriptTarget.Latest, true);
  return names.map(name => {
    const [key, method] = name.split('.');
    const item = unit.statements.find(n => n.name?.text === key || n.declarationList?.declarations[0].name.text === key);
    if (method) return item.members.find(n => n.name?.text === method && n.body).getText();
    return item.getText().replace(/^export /, '');
  }).join('\n');
}
function compile(...parts) {
  const js = ts.transpileModule(parts.join('\n'), { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText;
  const script = new vm.Script(js);
  return bindings => script.runInNewContext(bindings, { contextCodeGeneration: { strings: false, wasm: false } });
}
function hostScript() {
  return compile(
    source(git + 'util', 'toDisposable', 'EmptyDisposable', 'filterEvent', 'dispose'),
    source(git + 'ipc/ipcServer', 'IPCServer'),
    source(git + 'askpass', 'Askpass'),
    source(git + 'gitEditor', 'GitEditor'),
    source(git + 'terminal', 'TerminalEnvironmentManager', 'TerminalShellExecutionManager'),
    'class Center {', source(git + 'commands', 'CommandCenter.commitMessageAccept',
      'CommandCenter.commitMessageDiscard', 'CommandCenter._closeEditorTab'), '}',
    source(terminal + 'terminalEnvironment', 'shouldUseEnvironmentVariableCollection'),
    source(terminal + 'environmentVariable', 'EnvironmentVariableMutatorType'),
    source(terminal + 'environmentVariableCollection', 'PYTHON_ACTIVATION_VARS_PATTERN', 'PYTHON_ENV_EXTENSION_ID',
      'filterScope', 'getMissingMutatorsFromArray', 'getChangedMutatorsFromArray', 'MergedEnvironmentVariableCollection'),
    'class Instance {', source(browser + 'terminalInstance', 'TerminalInstance._refreshEnvironmentVariableInfoWidgetState'), '}',
    '({ Askpass, GitEditor, IPCServer, Center, TerminalEnvironmentManager, TerminalShellExecutionManager, Instance,',
    '  MergedEnvironmentVariableCollection, EnvironmentVariableMutatorType, shouldUseEnvironmentVariableCollection })',
  );
}

// Keep the actual IPCClient and IPCServer request, status and response handling.
const endpoints = new Map();
function request(options, receive) {
  const req = Object.assign(new EventEmitter(), { url: options.path });
  const res = new EventEmitter();
  let message;
  req.write = raw => { publicOnly(raw); message = Buffer.from(raw); };
  req.end = () => {
    const server = endpoints.get(options.socketPath);
    if (!server) return req.emit('error', new Error('Closed'));
    server.emit('request', req, {
      writeHead(statusCode) { res.statusCode = statusCode; receive(res); },
      end(data) {
        if (data) res.emit('data', Buffer.from(data));
        res.emit('end');
      },
    });
    req.emit('data', message);
    req.emit('end');
  };
  return req;
}
function launch(run, env, argv) {
  publicOnly(env, argv);
  let exit, output;
  const done = new Promise(resolve => { exit = resolve; });
  const main = run({
    Buffer, process: { env, exit }, console: logger, http: { request },
    fs: { writeFileSync(file, text) { check(file === 'memory' && output === undefined); output = text; } },
    setTimeout(fn, ms) { check(ms === 0); queueMicrotask(fn); },
  });
  main(argv);
  return async (code, value) => {
    check(await done === code && output === (value === undefined ? undefined : value + '\n'));
  };
}
const turn = () => new Promise(resolve => setImmediate(resolve));
class TabInputText {
  constructor(uri) { this.uri = uri; }
}
const Uri = {
  file: fsPath => ({ fsPath, toString: () => 'file://' + fsPath }),
  parse: text => ({ authority: text.split('://')[1] }),
};
function openHost(name, properties, run) {
  const commands = new Map(), listeners = new Set(), map = new Map();
  const editorState = { stored: '中文 😀\r\n# comment\r\n', saves: 0, edits: 0, refreshes: 0 };
  const prompts = [], config = {}, tabs = [];
  let changed, shell;
  const window = {
    visibleTextEditors: [],
    showInputBox(options) {
      publicOnly(options);
      return new Promise(resolve => prompts.push({ options, resolve }));
    },
    showTextDocument(document, options) {
      check(options.preview === false);
      const editor = { document, edit(build) {
        if (editorState.failEdit) return false;
        build({ delete(range) {
          check(range.start === 0 && range.end === document.text.length);
          editorState.edits++;
          document.text = '';
        } });
        return true;
      } };
      window.activeTextEditor = editor;
      window.visibleTextEditors = [editor];
      tabs.push({ input: new TabInputText(document.uri) });
    },
    tabGroups: {
      all: [{ tabs }],
      onDidChangeTabs(listener) {
        listeners.add(listener);
        return { dispose: () => listeners.delete(listener) };
      },
      close(closed) {
        if (editorState.veto) return false;
        for (const tab of closed) {
          if (tabs.includes(tab)) tabs.splice(tabs.indexOf(tab), 1);
        }
        for (const listener of [...listeners]) listener({ closed });
        return true;
      },
    },
    onDidEndTerminalShellExecution(fn, owner, disposables) {
      shell = fn.bind(owner);
      disposables.push({ dispose() { shell = undefined; } });
    },
  };
  const api = run({
    Buffer, path: path.posix, __dirname: '/mock/git extension', console: logger, isWindows: true,
    process: { platform: 'win32', execPath: '/mock/node' }, window, TabInputText, Uri,
    Range: class { constructor(start, end) { Object.assign(this, { start, end }); } },
    command: id => (_, key) => { commands.set(id, key); },
    getWorkspaceForTerminal() {}, l10n: { t: (s, value) => s.replace('{0}', value) },
    workspace: {
      getConfiguration: () => ({ get: (key, fallback) => config[key] ?? properties['git.' + key]?.default ?? fallback }),
      onDidChangeConfiguration(fn) { changed = fn; return { dispose() { changed = undefined; } }; },
      openTextDocument(uri) {
        if (editorState.failOpen) throw new Error('Mock open failure');
        return {
          uri, text: editorState.stored, languageId: 'git-commit',
          get lineCount() { return this.text.split('\n').length; },
          lineAt(index) {
            const line = this.text.split('\n');
            const start = line.slice(0, index).reduce((n, part) => n + part.length + 1, 0);
            return { range: { start, end: start + line[index].length } };
          },
          save() {
            if (editorState.failSave) return false;
            editorState.saves++;
            editorState.stored = this.text;
            return true;
          },
        };
      },
    },
  });
  const transport = new EventEmitter();
  transport.close = () => { endpoints.delete(name); transport.removeAllListeners(); };
  endpoints.set(name, transport);
  const ipc = new api.IPCServer(transport, name);
  const auth = new api.Askpass(ipc, logger, { askpass: 'mock/askpass.sh', askpassMain: 'mock/main.js', sshAskpass: 'mock/ssh.sh' });
  const editor = new api.GitEditor(ipc);
  const environmentVariableCollection = {
    clear() { map.clear(); this.description = undefined; },
    replace(variable, value) { map.set(variable, { variable, value, type: api.EnvironmentVariableMutatorType.Replace }); },
  };
  const manager = new api.TerminalEnvironmentManager({ environmentVariableCollection }, [auth, editor, ipc]);
  const execution = new api.TerminalShellExecutionManager({
    getRepository: cwd => cwd === name ? { status() { editorState.refreshes++; } } : undefined,
  }, logger);
  const center = new api.Center();
  return {
    window, listeners, prompts, editorState, api,
    configure(values) { Object.assign(config, values); changed({ affectsConfiguration: key => key === 'git' }); },
    execute(value, exitCode, cwd) { shell({ execution: { commandLine: { value }, cwd }, shellIntegration: { cwd: name }, exitCode }); },
    action(id) { return center[commands.get('git.commitMessage' + id)](); },
    async start(launchConfig = {}, base = {}) {
      const env = { ...base };
      const collection = new api.MergedEnvironmentVariableCollection(new Map([['vscode.git', { map: new Map(map) }]]));
      if (api.shouldUseEnvironmentVariableCollection(launchConfig)) await collection.applyToProcessEnvironment(env);
      publicOnly(env);
      return { env, collection };
    },
    dispose() {
      execution.dispose();
      manager.dispose();
      auth.dispose();
      editor.dispose();
      // Pinned registerHandler uses '/name' but its disposable deletes 'name'.
      check(ipc.handlers.size === 2);
      ipc.dispose();
      check(!changed && !shell && !ipc.handlers.size && !endpoints.has(name));
    },
  };
}
async function exercise() {
  check(ref && read('.git/HEAD').trim() === '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
  const { configuration, menus } = JSON.parse(read('extensions/git/package.json')).contributes;
  const props = configuration.properties;
  for (const [key, expected] of Object.entries({
    terminalAuthentication: true, useIntegratedAskPass: true, terminalGitEditor: false, useEditorAsCommitInput: true,
  })) {
    const setting = props['git.' + key];
    check(setting.default === expected && setting.type === 'boolean' && setting.scope === undefined);
  }
  for (const [command, group] of [['git.commitMessageAccept', 'navigation'], ['git.commitMessageDiscard', 'secondary']]) {
    check(menus.commandPalette.some(item => item.command === command && item.when === 'false'));
    check(menus['editor/content'].some(item => item.command === command && item.group === group &&
      item.when === 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0 && editorLangId == git-commit'));
  }
  check(read(git + 'git-editor.sh').includes('$VSCODE_GIT_EDITOR_EXTRA_ARGS "$@"'));
  const host = hostScript();
  const client = source(git + 'ipc/ipcClient', 'IPCClient');
  const editMain = compile(client, source(git + 'git-editor-main', 'fatal', 'main'), 'main');
  const authMain = compile(client, source(git + 'askpass-main', 'fatal', 'main'), 'main');
  const edit = (env, file) => launch(editMain, env, [env.VSCODE_GIT_EDITOR_NODE, env.VSCODE_GIT_EDITOR_MAIN, file]);
  const ask = env => launch(authMain, { ...env, VSCODE_GIT_ASKPASS_TYPE: 'https', VSCODE_GIT_ASKPASS_PIPE: 'memory' },
    [env.VSCODE_GIT_ASKPASS_NODE, env.VSCODE_GIT_ASKPASS_MAIN, 'Password', 'for', "'https://example.test':"]);
  const a = openHost('window-a', props, host), b = openHost('window-b', props, host);

  phase = 'terminal settings';
  const ipc = 'VSCODE_GIT_IPC_HANDLE';
  const authKeys = ['GIT_ASKPASS', 'VSCODE_GIT_ASKPASS_NODE', 'VSCODE_GIT_ASKPASS_EXTRA_ARGS', 'VSCODE_GIT_ASKPASS_MAIN'];
  const editorKeys = ['GIT_EDITOR', 'VSCODE_GIT_EDITOR_NODE', 'VSCODE_GIT_EDITOR_EXTRA_ARGS', 'VSCODE_GIT_EDITOR_MAIN'];
  const keys = (env, expected) => check(Object.keys(env).sort().join() === expected.sort().join());
  const original = await a.start();
  keys(original.env, [ipc, ...authKeys]);
  keys((await a.start({ strictEnv: true })).env, []);
  a.configure({ terminalGitEditor: true });
  const both = await a.start();
  keys(both.env, [ipc, ...authKeys, ...editorKeys]);
  check(both.env.GIT_EDITOR === '"/mock/git extension/git-editor.sh"');
  check(original.collection.diff(both.collection).added.size === 4);
  const inherited = (await a.start({}, { Git_Editor: 'old', SSH_ASKPASS: 'external' })).env;
  check(inherited.Git_Editor === both.env.GIT_EDITOR && !inherited.GIT_EDITOR && inherited.SSH_ASKPASS === 'external');
  a.configure({ useEditorAsCommitInput: false });
  keys((await a.start()).env, [ipc, ...authKeys]);
  a.configure({ useIntegratedAskPass: false, useEditorAsCommitInput: true });
  keys((await a.start()).env, [ipc, ...editorKeys]);
  a.configure({ useIntegratedAskPass: true, terminalGitEditor: false, terminalAuthentication: false });
  const off = await a.start();
  keys(off.env, [ipc]);
  check(both.collection.diff(off.collection).removed.size === 8);
  keys(original.env, [ipc, ...authKeys]);
  keys(both.env, [ipc, ...authKeys, ...editorKeys]);
  b.configure({ terminalGitEditor: true });
  const other = (await b.start()).env;
  check(other[ipc] !== both.env[ipc]);

  phase = 'relaunch and shell events';
  let relaunched = 0, stale = 0;
  const instance = Object.assign(new a.api.Instance(), {
    _terminalConfigurationService: { config: { environmentChangesRelaunch: true } },
    _processManager: {}, _shellLaunchConfig: {}, shellLaunchConfig: {},
    relaunch() { relaunched++; }, statusList: { add() { stale++; } },
  });
  const info = { requiresAction: true, getStatus() { return {}; } };
  await instance._refreshEnvironmentVariableInfoWidgetState(info);
  instance._processManager.hasWrittenData = true;
  await instance._refreshEnvironmentVariableInfoWidgetState(info);
  check(relaunched === 1 && stale === 1);
  a.execute('git commit', 0);
  a.execute('git commit', 1);
  a.execute('git fetch', 0, 'window-b');
  a.execute('git status', 0);
  check(a.editorState.refreshes === 1);

  phase = 'old environment and window dispatch';
  const authA = ask(both.env), authB = ask(other);
  check(a.prompts.length === 1 && b.prompts.length === 1 && a.prompts[0].options.password);
  b.prompts.pop().resolve(undefined);
  await authB(0, '');
  a.prompts.pop().resolve(response);
  await authA(0, response);
  a.configure({ enabled: false });
  keys((await a.start()).env, []);
  await ask(both.env)(0, '');
  check(!a.prompts.length);
  const file = '/mock/中文 😀/.git/COMMIT_EDITMSG';
  // Unlike Askpass, the pinned editor handler does not recheck git.enabled.
  const accept = edit(both.env, file), discard = edit(other, file);
  await turn();
  check(a.listeners.size === 1 && b.listeners.size === 1);
  check(a.window.activeTextEditor.document.uri.fsPath === file);
  a.window.tabGroups.close([{ input: new TabInputText(Uri.file(file + '.other')) }]);
  check(a.listeners.size === 1);
  a.configure({ enabled: true });

  phase = 'accept and discard';
  const doc = a.window.activeTextEditor.document;
  doc.text = '已保存 😀\r\n';
  check(doc.save() && a.listeners.size === 1); // saving alone does not unblock the editor
  a.editorState.veto = true;
  await a.action('Accept');
  check(a.listeners.size === 1);
  a.editorState.veto = false;
  await a.action('Accept');
  await accept(0);
  check(!a.listeners.size && b.listeners.size === 1 && a.editorState.saves === 1 && a.editorState.stored === doc.text);
  b.window.visibleTextEditors.push(b.window.activeTextEditor);
  await b.action('Discard');
  b.window.visibleTextEditors.pop();
  b.editorState.failEdit = true;
  await b.action('Discard');
  check(!b.editorState.edits && b.listeners.size === 1);
  b.editorState.failEdit = false;
  b.editorState.failSave = true;
  await b.action('Discard');
  check(b.editorState.stored && !b.editorState.saves && b.listeners.size === 1);
  b.editorState.failSave = false;
  await b.action('Discard');
  await discard(0); // the editor succeeds with an empty message. Git decides the commit result.
  check(!b.listeners.size && b.editorState.saves === 1 && b.editorState.stored === '');
  b.editorState.failOpen = true;
  await edit(other, file)(1);
  await edit(other, '')(0); // false from GitEditor.handle is still a fulfilled IPC call

  phase = 'teardown';
  const pending = edit(both.env, file);
  await turn();
  a.dispose();
  check(a.listeners.size === 1); // no terminal/root cancellation hook in the pinned GitEditor
  await edit(both.env, file)(1);
  await ask(both.env)(1);
  a.window.tabGroups.close([...a.window.tabGroups.all[0].tabs]);
  await pending(0); // drain the already accepted request by simulating a real tab close
  b.dispose();
  check(!a.listeners.size && !b.listeners.size && !endpoints.size && !a.prompts.length && !b.prompts.length);
}
const deadline = setTimeout(() => { console.error('Fixture stalled during ' + phase); process.exit(1); }, 10000);
exercise().then(() => {
  console.log('PASS pinned Git terminal environment, relaunch, window dispatch, editor outcomes and teardown limits');
}, () => {
  console.error('Fixture failed during ' + phase);
  process.exitCode = 1;
}).finally(() => clearTimeout(deadline));
