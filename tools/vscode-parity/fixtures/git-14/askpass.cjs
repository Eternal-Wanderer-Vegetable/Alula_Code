// Execute only selected declarations from a pinned, detached checkout. All
// extension hosts, helpers, timers, prompts, IPC and reply files are in memory.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { EventEmitter } = require('node:events');
const { randomUUID } = require('node:crypto');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
const commit = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const responses = [randomUUID(), randomUUID(), randomUUID()];
let phase = 'reference';
function check(condition) {
  if (!condition) throw new Error('Fixture assertion failed');
}
function publicOnly(...values) {
  const text = JSON.stringify(values);
  check(responses.every(value => !text.includes(value)));
}
function source(file, ...names) {
  const text = fs.readFileSync(path.join(ref, 'extensions/git/src', file + '.ts'), 'utf8');
  const unit = ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true);
  return names.map(key => {
    const item = unit.statements.find(n => n.name?.text === key || n.declarationList?.declarations[0].name.text === key);
    return item.getText().replace(/^export /, '');
  }).join('\n');
}
function compile(...parts) {
  const js = ts.transpileModule(parts.join('\n'), { compilerOptions: { target: ts.ScriptTarget.ES2022 } }).outputText;
  const script = new vm.Script(js);
  return bindings => script.runInNewContext(bindings, { contextCodeGeneration: { strings: false, wasm: false } });
}
const labels = { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) };
const endpoints = new Map();
const diagnostics = { warn: publicOnly, error: publicOnly, log: publicOnly, trace: publicOnly };
const scripts = {
  askpass: 'fake/askpass.sh', askpassMain: 'fake/askpass-main.js', sshAskpass: 'fake/ssh-askpass.sh',
  askpassEmpty: 'fake/askpass-empty.sh', sshAskpassEmpty: 'fake/ssh-askpass-empty.sh',
};
const https = (request, host = 'service.invalid') =>
  ['fake/node', scripts.askpassMain, request, 'for', "'https://" + host + "':"];
const ssh = (...args) => ['fake/node', scripts.askpassMain, ...args];

// Mirror the event boundaries used by the pinned client/server. No Node HTTP
// module or OS socket is available to the extracted classes.
function request(options, receive) {
  const server = endpoints.get(options.socketPath);
  check(server && options.path === '/askpass' && options.method === 'POST');
  const req = Object.assign(new EventEmitter(), { url: options.path });
  const res = new EventEmitter();
  let message;
  req.write = raw => {
    publicOnly(raw);
    check(Object.keys(JSON.parse(raw)).sort().join() === 'argv,askpassType');
    message = Buffer.from(raw);
  };
  req.end = () => {
    server.emit('request', req, {
      writeHead(code) { res.statusCode = code; receive(res); },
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
function openHost(name, properties, run) {
  const prompts = [], timers = new Set(), terminal = new Map(), config = {};
  let changed;
  const show = (options, choices) => new Promise(resolve => {
    publicOnly(options, choices);
    prompts.push({ options, choices, resolve });
  });
  const { Askpass, IPCServer, TerminalEnvironmentManager } = run({
    Buffer, console: diagnostics, l10n: labels,
    process: { platform: 'win32', execPath: 'fake/node' }, // no OS unlink on dispose
    Uri: { parse: value => ({ authority: value.split('://')[1].split('/')[0] }) },
    workspace: {
      getConfiguration(section) {
        check(section === 'git');
        return { get: (key, fallback) => config[key] ?? properties['git.' + key]?.default ?? fallback };
      },
      onDidChangeConfiguration(listener) {
        changed = listener;
        return { dispose: () => { changed = undefined; } };
      },
    },
    window: { showInputBox: options => show(options), showQuickPick: (items, options) => show(options, items) },
    setTimeout(fn, ms) { check(ms === 60000); timers.add(fn); return fn; },
    clearTimeout(fn) { timers.delete(fn); },
  });
  const transport = new EventEmitter();
  transport.close = () => { endpoints.delete(name); transport.removeAllListeners(); };
  endpoints.set(name, transport);
  const ipc = new IPCServer(transport, name);
  const askpass = new Askpass(ipc, diagnostics, scripts);
  const empty = new Askpass(undefined, diagnostics, scripts);
  const manager = new TerminalEnvironmentManager({ environmentVariableCollection: {
    clear() { terminal.clear(); }, replace(key, value) { terminal.set(key, value); },
  } }, [askpass, ipc]);
  return {
    askpass, empty, ipc, prompts, timers, terminal,
    configure(values) {
      Object.assign(config, values);
      changed({ affectsConfiguration: key => key === 'git' });
    },
    expire() { for (const fn of [...timers]) { timers.delete(fn); fn(); } },
    close() {
      manager.dispose();
      empty.dispose();
      askpass.dispose();
      ipc.dispose();
      check(!changed && !timers.size && !ipc.handlers.size && !endpoints.has(name));
    },
  };
}
let sequence = 0;
function launch(run, host, type, argv, overrides = {}) {
  const pipe = 'memory:' + (++sequence);
  const env = { ...host.askpass.getEnv(), ...host.ipc.getEnv(), VSCODE_GIT_ASKPASS_TYPE: type,
    VSCODE_GIT_ASKPASS_PIPE: pipe, VSCODE_GIT_COMMAND: 'push', ...overrides };
  publicOnly(env, argv);
  const files = new Map();
  let exit;
  const done = new Promise(resolve => { exit = resolve; });
  const main = run({
    Buffer, process: { env, exit }, console: diagnostics, http: { request },
    fs: { writeFileSync(key, data) { check(key === pipe && !files.has(key)); files.set(key, data); } },
    setTimeout(fn, ms) { check(ms === 0); queueMicrotask(fn); },
  });
  main(argv);
  return async (reply, expectedCode = 0) => {
    check(await done === expectedCode);
    if (expectedCode === 0) check(files.get(pipe) === reply + '\n');
    else check(files.size === 0);
    files.delete(pipe); // simulate the shell wrapper's cat/rm
    check(files.size === 0);
  };
}
async function exercise() {
  check(ref && fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim() === commit);
  const extension = path.join(ref, 'extensions/git');
  const { configuration, commands } = JSON.parse(fs.readFileSync(path.join(extension, 'package.json'), 'utf8')).contributes;
  for (const key of ['git.useIntegratedAskPass', 'git.terminalAuthentication']) {
    const item = configuration.properties[key];
    check(item.type === 'boolean' && item.default === true && item.scope === undefined);
  }
  check(!commands.some(c => /askpass/i.test(c.command)));
  for (const [file, type] of [['askpass.sh', 'https'], ['ssh-askpass.sh', 'ssh']]) {
    const wrapper = fs.readFileSync(path.join(extension, 'src', file), 'utf8');
    check(wrapper.includes('VSCODE_GIT_ASKPASS_TYPE="' + type + '"') && wrapper.includes('mktemp'));
    check(wrapper.includes('cat $VSCODE_GIT_ASKPASS_PIPE') && wrapper.includes('rm $VSCODE_GIT_ASKPASS_PIPE'));
  }
  const hostCode = compile(source('util', 'toDisposable', 'EmptyDisposable', 'filterEvent', 'extractFilePathFromArgs'),
    source('askpass', 'Askpass'), source('terminal', 'TerminalEnvironmentManager'), source('ipc/ipcServer', 'IPCServer'),
    '({ Askpass, IPCServer, TerminalEnvironmentManager })');
  const clientCode = compile(source('ipc/ipcClient', 'IPCClient'), source('askpass-main', 'fatal', 'main'), 'main');
  const a = openHost('window-a', configuration.properties, hostCode);
  const b = openHost('window-b', configuration.properties, hostCode);
  const ask = (host, type, argv, overrides) => launch(clientCode, host, type, argv, overrides);
  const next = host => {
    const prompt = host.prompts.shift();
    check(prompt?.options.ignoreFocusOut);
    return prompt;
  };
  phase = 'settings';
  const env = a.askpass.getEnv();
  check(env.GIT_ASKPASS === scripts.askpass && env.SSH_ASKPASS === scripts.sshAskpass);
  check(env.SSH_ASKPASS_REQUIRE === 'force' && env.VSCODE_GIT_ASKPASS_MAIN === scripts.askpassMain);
  check(a.empty.getEnv().GIT_ASKPASS === scripts.askpassEmpty && a.empty.getEnv().SSH_ASKPASS === scripts.sshAskpassEmpty);
  check(a.terminal.has('GIT_ASKPASS') && !a.terminal.has('SSH_ASKPASS'));
  a.configure({ terminalAuthentication: false });
  check(!a.terminal.has('GIT_ASKPASS') && a.askpass.getEnv().GIT_ASKPASS === scripts.askpass);
  a.configure({ useIntegratedAskPass: false, terminalAuthentication: true });
  check(Object.keys(a.askpass.getEnv()).length === 0 && !a.terminal.has('GIT_ASKPASS'));
  a.configure({ useIntegratedAskPass: true, enabled: false });
  check(a.terminal.size === 0);
  await ask(a, 'https', https('Password'))('');
  check(!a.prompts.length);
  a.configure({ enabled: true });

  phase = 'concurrent prompts';
  const first = ask(a, 'https', https('Password'));
  const second = ask(b, 'https', https('Password'));
  const third = ask(a, 'https', https('Username'));
  const secret = next(a), other = next(b), username = next(a);
  check(secret.options.password && other.options.password && !username.options.password);
  check(username.options.placeHolder === 'Username' && secret.options.placeHolder === 'Password');
  check(secret.options.prompt === 'Git: https://service.invalid');
  username.resolve('fixture-user');
  other.resolve(responses[1]);
  secret.resolve(responses[0]);
  await Promise.all([third('fixture-user'), first(responses[0]), second(responses[1])]);
  const cancel = ask(a, 'https', https('Password'));
  next(a).resolve(undefined);
  await cancel('');

  phase = 'SSH';
  const key = ask(a, 'ssh', ssh('Enter', 'passphrase', 'for', 'key', "'/mock/space", "name'"));
  const input = next(a);
  check(input.options.password && input.options.placeHolder === 'Passphrase' && input.options.prompt === 'SSH Key: /mock/space name');
  input.resolve(responses[2]);
  await key(responses[2]);
  const signing = ask(a, 'ssh', ssh('Enter', 'passphrase:'));
  const unnamed = next(a);
  check(unnamed.options.password && unnamed.options.prompt === undefined);
  unnamed.resolve(undefined);
  await signing('');
  for (const choice of ['yes', 'no', undefined]) {
    const confirm = ask(a, 'ssh', ssh('The', 'authenticity', 'of', 'host', "'service.invalid'",
      'cannot', 'be', 'established.', 'Its', 'key', 'fingerprint', 'is', 'value', 'fixture-fingerprint'));
    const picker = next(a);
    check(picker.choices.join(',') === 'yes,no' && picker.options.canPickMany === false);
    check(picker.options.title === '"service.invalid" has fingerprint "fixture-fingerprint"');
    picker.resolve(choice);
    await confirm(choice ?? '');
  }

  phase = 'synthetic provider';
  const registration = a.askpass.registerCredentialsProvider({
    getCredentials: () => ({ username: 'provider-user', password: responses[2] }),
  });
  await ask(a, 'https', https('Username'))('provider-user');
  check(a.timers.size === 1);
  await ask(a, 'https', https('Password', 'provider-user@service.invalid'))(responses[2]);
  check(!a.timers.size);
  const again = ask(a, 'https', https('Password'));
  next(a).resolve(undefined);
  await again('');
  await ask(a, 'https', https('Username'))('provider-user');
  a.expire();
  check(!a.timers.size);
  const expired = ask(a, 'https', https('Password'));
  next(a).resolve(undefined);
  await expired('');
  await ask(a, 'https', https('Username'))('provider-user');
  registration.dispose();

  phase = 'rejection and shutdown';
  for (const override of [{ VSCODE_GIT_ASKPASS_PIPE: '' }, { VSCODE_GIT_ASKPASS_TYPE: '' },
    { VSCODE_GIT_ASKPASS_TYPE: 'unknown' }, { VSCODE_GIT_COMMAND: 'fetch', VSCODE_GIT_FETCH_SILENT: 'true' }]) {
    await ask(b, 'https', https('Password'), override)(undefined, 1);
  }
  check(!a.prompts.length && !b.prompts.length);
  const pending = ask(b, 'https', https('Password'));
  const open = next(b);
  check(!b.timers.size); // no request deadline in the pinned prompt handler
  b.close();
  open.resolve(undefined); // dismissal belongs to the simulated window host
  await pending('');
  a.close();
  check(endpoints.size === 0);
}
// Never include arguments, replies, exception objects or assertion values in diagnostics.
const deadline = setTimeout(() => { console.error('Fixture stalled during ' + phase); process.exit(1); }, 10000);
exercise().then(() => {
  console.log('PASS pinned Askpass settings, HTTPS/SSH prompts, concurrent IPC, cancellation, cache, silent fetch and disposal');
}, () => {
  console.error('Fixture failed during ' + phase);
  process.exitCode = 1;
}).finally(() => clearTimeout(deadline));
