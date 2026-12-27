// Pinned extension behavior only. Git, Git's OS credential helpers, HTTPS,
// account providers, dialogs, timers and the process environment are doubles.
// No child process, network connection, user configuration or keychain.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const { randomUUID } = require('node:crypto');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
const replies = [randomUUID(), randomUUID()];
let phase = 'reference';
function check(condition) {
  if (!condition) throw new Error('Fixture assertion failed');
}
function publicOnly(...data) {
  const text = JSON.stringify(data);
  check(replies.every(reply => !text.includes(reply)));
}
function source(file) {
  const raw = fs.readFileSync(path.join(ref, 'extensions/git/src', file + '.ts'), 'utf8');
  return ts.createSourceFile(file, raw, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isTypeAliasDeclaration(n) && !ts.isInterfaceDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
function extract(unit, ...names) {
  return names.map(name => declaration(unit, name).getText().replace(/^export /, '')).join('\n');
}
function methods(unit, type, ...names) {
  const { members } = declaration(unit, type);
  return names.map(name => members.find(n => n.name?.text === name && n.body).getText()).join('\n');
}
function load(bindings) {
  const cli = source('git'), repo = source('repository'), center = source('commands');
  const code = [
    extract(source('util'), 'assign', 'toDisposable', 'EmptyDisposable'),
    extract(source('api/git.constants'), 'GitErrorCodes'),
    extract(source('operation'), 'OperationKind', 'Operation'),
    extract(source('askpass'), 'Askpass'), extract(source('askpass-main'), 'fatal', 'main'),
    extract(cli, 'getGitErrorCode', 'GitError', 'sanitizePath'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'fetch'), '}',
    'class Repository {', methods(repo, 'Repository', 'retryRun', 'fetch', 'fetchDefault', 'fetchAll',
      'fetchPrune', '_fetch'), '}',
    'class Auto {', methods(source('autofetch'), 'AutoFetcher', 'run', 'disable'), '}',
    extract(center, 'RemoteItem', 'FetchAllRemotesItem'),
    'class Center {', methods(center, 'CommandCenter', 'fetch', 'fetchAll', 'fetchPrune',
      'createCommand', 'showErrorNotification'), '}',
    '({ Askpass, Git, Backend, Repository, Auto, Center, getGitErrorCode, main })',
  ].join('\n');
  const js = ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText;
  return new vm.Script(js).runInNewContext(bindings, { contextCodeGeneration: { strings: false, wasm: false } });
}

async function exercise() {
  check(ref && fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim() === '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
  const manifest = JSON.parse(fs.readFileSync(path.join(ref, 'extensions/git/package.json'), 'utf8')).contributes;
  const props = manifest.configuration.properties;
  check(props['git.autofetch'].default === false && props['git.autofetchPeriod'].default === 180);
  check(!manifest.commands.some(c => /reauth|authenticate|credential/i.test(c.command)));
  for (const id of ['git.fetch', 'git.fetchAll', 'git.fetchPrune']) {
    check(manifest.commands.some(c => c.command === id && c.enablement === '!operationInProgress'));
    check(manifest.menus.commandPalette.some(c => c.command === id &&
      c.when === 'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0'));
  }
  const calls = [], prompts = [], errors = [], warnings = [], timers = new Set(), registered = new Map();
  const alpha = 'alpha.example.test', beta = 'beta.example.test';
  const url = 'https://' + alpha + '/repo.git/';
  const rejected = "fatal: Authentication failed for '" + url + "'";
  const tls = "fatal: unable to access '" + url + "': SSL certificate problem: self-signed certificate";
  const denied = "fatal: unable to access '" + url + "': The requested URL returned error: 401";
  const cancelled = "fatal: could not read Username for '" + url + "': terminal prompts disabled";
  const runtime = { execPath: 'mock/node', env: { GIT_ASKPASS: 'mock/original' }, exit(code) { runtime.exitCode = code; } };
  const diagnostics = { error: publicOnly, trace: publicOnly, log: publicOnly };
  const settings = {};
  let remoteChoice, result = '', automatic, period;
  const { Askpass, Git, Backend, Repository, Auto, Center, getGitErrorCode, main } = load({
    process: runtime, console: diagnostics, throttle() {}, QuickPickItemKind: { Separator: -1 },
    command: (id, options) => (_, key) => { registered.set(id, { key, options }); },
    l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
    Uri: { file: fsPath => ({ fsPath }), parse: value => ({ authority: value.split('://')[1].split('/')[0] }) },
    workspace: { getConfiguration: () => ({ get: (key, fallback) => settings[key] ?? props['git.' + key]?.default ?? fallback }) },
    window: {
      showErrorMessage(message, options, ...choices) {
        publicOnly(message, choices);
        errors.push({ message, options, choices });
      },
      showWarningMessage(message) { publicOnly(message); warnings.push(message); },
      showInputBox(options) {
        publicOnly(options);
        prompts.push(options);
        return undefined; // simulate dismissal
      },
      createQuickPick() {
        return {
          show() {
            check(this.items[0].remoteName === 'upstream' && !this.canSelectMany);
            this.activeItems = [this.items[remoteChoice]];
          },
          onDidAccept(callback) { if (remoteChoice !== undefined) callback(); },
          onDidHide(callback) { if (remoteChoice === undefined) callback(); },
          hide() {},
        };
      },
    },
    cp: { spawn(bin, args, options) {
      publicOnly(bin, args, options);
      check(bin === 'mock/git' && options.stdio[0] === 'ignore');
      check(options.env.VSCODE_GIT_COMMAND === 'fetch' && options.env.GIT_ASKPASS === 'mock/askpass.sh');
      check(!('GIT_SSL_NO_VERIFY' in options.env) && !args.some(arg => /credential|sslverify/i.test(arg)));
      calls.push({ args, options });
      return {};
    } },
    exec: async () => ({ exitCode: result ? 128 : 0, stderr: result, stdout: '' }),
    setTimeout(callback, ms) {
      if (ms === 60000) { timers.add(callback); return callback; }
      period = ms;
      automatic.disable(); // stop the simulated scheduler at the first ordinary interval
      callback();
    },
    clearTimeout(timer) { timers.delete(timer); },
    filterEvent() {}, eventToPromise: () => new Promise(() => {}),
  });
  const askpass = new Askpass({ registerHandler: () => ({ dispose() {} }) }, diagnostics, {
    askpass: 'mock/askpass.sh', askpassMain: 'mock/askpass-main.js', sshAskpass: 'mock/ssh-askpass.sh',
  });
  const git = Object.assign(new Git(), {
    path: 'mock/git', userAgent: 'fixture', env: askpass.getEnv(), log: publicOnly,
  });
  const root = '/fixture/repo';
  const repository = Object.assign(new Repository(), {
    root, remotes: [], repository: Object.assign(new Backend(), { git, repositoryRoot: root }),
    whenIdleAndFocused() {}, run(operation, task) { return this.retryRun(operation, task); },
  });
  const center = Object.assign(new Center(), {
    model: { getRepository: item => item === repository ? item : undefined },
    logger: diagnostics, telemetryReporter: { sendTelemetryEvent: publicOnly },
  });
  const commands = new Map();
  for (const [id, { key, options }] of registered) {
    commands.set(id, center.createCommand(id, key, center[key], options));
  }
  const fetch = () => commands.get('git.fetch')(repository);
  phase = 'manual fetch';
  await fetch();
  check(warnings.length === 1 && calls.length === 0);
  repository.remotes = [{ name: 'origin', fetchUrl: url }];
  await fetch();
  check(calls.length === 1 && calls[0].args.join() === 'fetch' && prompts.length === 0);
  check(!('GIT_TERMINAL_PROMPT' in calls[0].options.env));
  runtime.env.GIT_TERMINAL_PROMPT = '0';
  runtime.env.GCM_INTERACTIVE = 'Never';
  await commands.get('git.fetchPrune')(repository);
  check(calls.at(-1).args.join() === 'fetch,--prune');
  check(calls.at(-1).options.env.GIT_TERMINAL_PROMPT === '0' && calls.at(-1).options.env.GCM_INTERACTIVE === 'Never');
  await commands.get('git.fetchAll')(repository);
  check(calls.at(-1).args.join() === 'fetch,--all');
  repository.remotes.push({ name: 'upstream', fetchUrl: 'https://' + beta + '/repo.git' });
  repository.HEAD = { upstream: { remote: 'upstream' } };
  const before = calls.length;
  await fetch();
  check(calls.length === before); // picker dismissed
  remoteChoice = 0;
  await fetch();
  check(calls.at(-1).args.join() === 'fetch,upstream');
  repository.remotes.pop();

  phase = 'failure and explicit retry';
  for (const [stderr, code, message] of [
    [rejected, 'AuthenticationFailed', 'Failed to authenticate to git remote:\n\n' + url],
    ['Authentication failed', 'AuthenticationFailed', 'Failed to authenticate to git remote.'],
    [denied, 'CantAccessRemote', 'Git: ' + denied],
    [tls, 'CantAccessRemote', 'Git: ' + tls],
    [cancelled, undefined, 'Git: ' + cancelled],
  ]) {
    check(getGitErrorCode(stderr) === code);
    result = stderr;
    const attempts = calls.length;
    await fetch();
    check(calls.length === attempts + 1 && errors.length === 1);
    const notice = errors.pop();
    check(notice.message === message && notice.options.modal);
    check(notice.choices.join() === 'Open Git Log,Show Command Output');
  }
  result = '';
  const attempts = calls.length;
  await fetch(); // a new user action, not a retry button
  check(calls.length === attempts + 1 && !errors.length);

  phase = 'silent fetch';
  automatic = Object.assign(new Auto(), { repository, enabled: true });
  result = rejected;
  await automatic.run();
  check(!automatic.enabled && period === undefined);
  const silent = calls.at(-1).options.env;
  check(silent.VSCODE_GIT_FETCH_SILENT === 'true');
  runtime.env = { ...silent, VSCODE_GIT_ASKPASS_PIPE: 'memory', VSCODE_GIT_ASKPASS_TYPE: 'https' };
  main(['mock/node', 'mock/askpass-main.js', 'Username', 'for', url]);
  check(runtime.exitCode === 1 && prompts.length === 0); // refused before creating an IPC client
  automatic.enabled = true;
  result = tls;
  await automatic.run();
  check(period === 180000); // generic remote failure reaches the next configured period

  // System Git decides if Askpass is reached at all. Exercise only the
  // extension's distinct provider chain and its per-authority cache here.
  phase = 'HTTP prompt providers';
  const order = [];
  const first = askpass.registerCredentialsProvider({ getCredentials() { order.push('error'); throw new Error(); } });
  const second = askpass.registerCredentialsProvider({ getCredentials() { order.push('skip'); } });
  const third = askpass.registerCredentialsProvider({ getCredentials(uri) {
    order.push(uri.authority);
    return { username: 'synthetic', password: replies[uri.authority === alpha ? 0 : 1] };
  } });
  const ask = (request, host) => askpass.handle({
    askpassType: 'https', argv: ['mock/node', 'mock/askpass-main.js', request, 'for', "'https://" + host + "/repo':"],
  });
  check(await ask('Username', alpha) === 'synthetic');
  check(await ask('Username', beta) === 'synthetic');
  check(order.join() === ['error', 'skip', alpha, 'error', 'skip', beta].join());
  const [b, a] = await Promise.all([ask('Password', 'synthetic@' + beta), ask('Password', alpha)]);
  check(a === replies[0] && b === replies[1] && timers.size === 0 && !prompts.length);
  check(await ask('Password', alpha) === '' && prompts.pop().password);
  check(order.length === 6);
  for (const entry of [first, second, third]) entry.dispose();
  check(await ask('Username', alpha) === '' && !prompts.pop().password);
  askpass.dispose();
  check(!timers.size);
}
const deadline = setTimeout(() => { console.error('Fixture stalled during ' + phase); process.exit(1); }, 10000);
exercise().then(() => {
  console.log('PASS pinned HTTPS fetch, manual retry, authentication and TLS diagnostics, silent fetch, provider order and cancellation');
}, () => {
  console.error('Fixture failed during ' + phase);
  process.exitCode = 1;
}).finally(() => clearTimeout(deadline));
