// Exercise the pinned Git extension. Git, SSH, their environment, the agent,
// UI, IPC and response files are doubles. No subprocesses or network access.
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
const passphrase = require('node:crypto').randomUUID();
let phase = 'reference';
function check(condition) {
  if (!condition) throw new Error('Fixture assertion failed');
}
function publicOnly(...values) {
  check(!JSON.stringify(values).includes(passphrase));
}
function source(file) {
  const text = fs.readFileSync(path.join(ref, 'extensions/git/src', file + '.ts'), 'utf8');
  return ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true);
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
function compile(...parts) {
  const js = ts.transpileModule(parts.join('\n'), { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText;
  const script = new vm.Script(js);
  return bindings => script.runInNewContext(bindings, { contextCodeGeneration: { strings: false, wasm: false } });
}
function extension() {
  const cli = source('git'), repo = source('repository'), center = source('commands');
  return compile(
    extract(source('util'), 'assign', 'toDisposable', 'EmptyDisposable', 'extractFilePathFromArgs'),
    extract(source('api/git.constants'), 'GitErrorCodes'),
    extract(source('operation'), 'OperationKind', 'Operation'),
    extract(source('askpass'), 'Askpass'),
    extract(cli, 'getGitErrorCode', 'GitError', 'sanitizePath'),
    'class Git {', methods(cli, 'Git', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Backend {', methods(cli, 'Repository', 'exec', 'fetch'), '}',
    'class Repository {', methods(repo, 'Repository', 'retryRun', 'fetchDefault', '_fetch'), '}',
    'class Center {', methods(center, 'CommandCenter', 'fetch', 'createCommand', 'showErrorNotification'), '}',
    '({ Askpass, Git, Backend, Repository, Center })',
  );
}
async function exercise() {
  check(ref && fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim() === '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
  const dir = path.join(ref, 'extensions/git');
  const { configuration, commands, menus } = JSON.parse(fs.readFileSync(path.join(dir, 'package.json'), 'utf8')).contributes;
  check(configuration.properties['git.useIntegratedAskPass'].default === true);
  check(commands.some(c => c.command === 'git.fetch' && c.enablement === '!operationInProgress'));
  check(!commands.some(c => /ssh|askpass|passphrase/i.test(c.command)));
  for (const menu of ['commandPalette', 'scm/title', 'scm/repository', 'git.pullpush']) {
    check(menus[menu].some(item => item.command === 'git.fetch'));
  }
  const wrapper = fs.readFileSync(path.join(dir, 'src/ssh-askpass.sh'), 'utf8');
  check(wrapper.includes('VSCODE_GIT_ASKPASS_TYPE="ssh"') && wrapper.includes('$VSCODE_GIT_ASKPASS_EXTRA_ARGS $*'));
  const helper = compile(extract(source('askpass-main'), 'fatal', 'main'), 'main');
  const logger = { trace: publicOnly, error: publicOnly, log: publicOnly };
  const sock = 'memory/agent', ssh = 'mock/ssh', host = 'forge.example.test';
  const inherited = { SSH_AUTH_SOCK: sock, GIT_SSH_COMMAND: ssh, SSH_ASKPASS: 'mock/original' };
  const prompts = [], notices = [], failures = [];
  const settings = {};
  let transport, registration, answer, handler, spawns = 0, providerCalls = 0;
  const { Askpass, Git, Backend, Repository, Center } = extension()({
    process: { execPath: 'mock/node', env: inherited }, console: logger, throttle() {},
    command: (id, options) => (_, key) => { registration = { id, key, options }; },
    l10n: { t: (s, ...args) => s.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
    Uri: { file: fsPath => ({ fsPath }) },
    workspace: { getConfiguration: () => ({ get: key => settings[key] ?? configuration.properties['git.' + key]?.default }) },
    window: {
      showQuickPick(items, options) { publicOnly(items, options); prompts.push({ items, options }); return answer; },
      showInputBox(options) { publicOnly(options); prompts.push({ options }); return answer; },
      showErrorMessage(message, options, ...choices) {
        publicOnly(message, choices);
        notices.push({ message, options, choices });
      },
    },
    cp: { spawn(bin, args, options) {
      publicOnly(bin, args, options);
      check(bin === 'mock/git' && args.join() === 'fetch' && options.stdio[0] === 'ignore');
      const { env } = options;
      check(env.VSCODE_GIT_COMMAND === 'fetch' && env.GIT_SSH_COMMAND === ssh);
      check(env.SSH_AUTH_SOCK === inherited.SSH_AUTH_SOCK);
      if (settings.useIntegratedAskPass === false) {
        check(env.SSH_ASKPASS === inherited.SSH_ASKPASS && !env.SSH_ASKPASS_REQUIRE);
      } else {
        check(env.SSH_ASKPASS === 'mock/ssh-askpass.sh' && env.SSH_ASKPASS_REQUIRE === 'force');
      }
      spawns++;
      return { env };
    } },
    exec: async child => {
      const stderr = await transport(child.env);
      return { stderr, stdout: '', exitCode: stderr ? 128 : 0 };
    },
  });
  const askpass = new Askpass({ registerHandler(name, target) {
    check(name === 'askpass');
    handler = target;
    return { dispose() { handler = undefined; } };
  } }, logger, { askpass: 'mock/askpass.sh', askpassMain: 'mock/main.js', sshAskpass: 'mock/ssh-askpass.sh' });
  const provider = askpass.registerCredentialsProvider({ getCredentials() { providerCalls++; } });
  check(!askpass.getTerminalEnv().SSH_ASKPASS);
  const git = Object.assign(new Git(), { path: 'mock/git', userAgent: 'fixture', env: askpass.getEnv(), log: publicOnly });
  const root = '/fixture/repo';
  const repository = Object.assign(new Repository(), {
    root, remotes: [{ name: 'origin', fetchUrl: 'git@' + host + ':repo.git' }],
    repository: Object.assign(new Backend(), { git, repositoryRoot: root }),
    async run(operation, task) {
      try { return await this.retryRun(operation, task); }
      catch (err) { failures.push(err.gitErrorCode); throw err; }
    },
  });
  const center = Object.assign(new Center(), {
    model: { getRepository: item => item === repository ? item : undefined },
    logger, telemetryReporter: { sendTelemetryEvent: publicOnly },
  });
  const { id, key, options } = registration;
  check(id === 'git.fetch');
  const fetch = center.createCommand(id, key, center[key], options);

  // Reproduce word splitting for the fixed messages below, without a shell.
  async function ask(environment, message, reply, expected, code = 0) {
    const env = { ...environment, VSCODE_GIT_ASKPASS_PIPE: 'memory', VSCODE_GIT_ASKPASS_TYPE: 'ssh' };
    const argv = [env.VSCODE_GIT_ASKPASS_NODE, env.VSCODE_GIT_ASKPASS_MAIN, ...message.split(/\s+/)];
    publicOnly(argv, env);
    answer = reply;
    let output, exit;
    const done = new Promise(resolve => { exit = resolve; });
    const main = helper({
      process: { env, exit }, console: logger,
      IPCClient: class { call(payload) { return handler.handle(payload); } },
      fs: { writeFileSync(file, data) { check(file === 'memory' && output === undefined); output = data; } },
      setTimeout(callback, ms) { check(ms === 0); queueMicrotask(callback); },
    });
    main(argv);
    check(await done === code && output === (code ? undefined : expected + '\n'));
    answer = undefined;
    check(prompts.length === (code ? 0 : 1));
    return prompts.pop();
  }
  async function run(label, interact, reason) {
    phase = label;
    const before = spawns;
    transport = async env => {
      if (interact) await interact(env);
      return reason ? reason + '\nfatal: Could not read from remote repository.' : '';
    };
    await fetch(repository);
    check(spawns === before + 1 && prompts.length === 0);
    if (reason) {
      check(failures.pop() === 'RemoteConnectionError');
      const notice = notices.pop();
      check(notice.options.modal && notice.message === 'Git: ' + reason);
      check(notice.choices.join() === 'Open Git Log,Show Command Output');
    }
    check(!notices.length && !failures.length);
  }
  const fingerprint = 'SHA256:' + 'A'.repeat(43) + '.';
  const identity = "The authenticity of host '" + host + " (192.0.2.1)' can't be established.\n" +
    'ED25519 key fingerprint is ' + fingerprint + '\nAre you sure you want to continue connecting (yes/no/[fingerprint])?';
  const unlock = "Enter passphrase for key '/mock/中文 😀/id_ed25519':";
  const rejected = 'Host key verification failed.';
  const denied = 'git@' + host + ': Permission denied (publickey).';
  async function confirm(env, choice) {
    const { items, options } = await ask(env, identity, choice, choice ?? '');
    check(items.join() === 'yes,no' && !options.canPickMany && options.ignoreFocusOut);
    check(options.title === '"' + host + '" has fingerprint "' + fingerprint + '"');
    check(options.placeHolder === 'Are you sure you want to continue connecting?');
  }
  await run('known host and existing agent', env => check(env.SSH_AUTH_SOCK === sock));
  await run('first contact with agent', env => confirm(env, 'yes'));
  await run('rejected host', env => confirm(env, 'no'), rejected);
  await run('dismissed host', env => confirm(env, undefined), rejected);
  await run('changed host', undefined, '@ WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED! @');
  await run('connection loss', undefined, 'Connection closed by 192.0.2.1 port 22');
  delete inherited.SSH_AUTH_SOCK;
  await run('first contact and encrypted key', async env => {
    await confirm(env, 'yes');
    const { options } = await ask(env, unlock, passphrase, passphrase);
    check(options.password && options.ignoreFocusOut && options.placeHolder === 'Passphrase');
    check(options.prompt === "SSH Key: /mock/中文 😀/id_ed25519':");
  });
  await run('dismissed passphrase', async env => {
    check((await ask(env, unlock, undefined, '')).options.password);
  }, denied);
  await run('agent or key refused', undefined, denied);

  // Pinned limitations: a positional parser, no SSH_ASKPASS_PROMPT dispatch.
  await run('no parenthesized address', async env => {
    const prompt = await ask(env, identity.replace(' (192.0.2.1)', ''), 'no', 'no');
    check(prompt.options.title === '"' + host + '" has fingerprint "Are"');
  }, rejected);
  await run('short prompt', env => ask({ ...env, SSH_ASKPASS_PROMPT: 'confirm' }, 'Continue?', undefined, '', 1), rejected);
  phase = 'silent fetch';
  transport = async env => {
    check(env.VSCODE_GIT_FETCH_SILENT === 'true');
    await ask(env, identity, undefined, '', 1);
    return '';
  };
  await repository.fetchDefault({ silent: true });
  settings.useIntegratedAskPass = false;
  git.env = askpass.getEnv();
  await run('integration disabled');
  provider.dispose();
  askpass.dispose();
  check(!handler && !providerCalls && !prompts.length);
}
const deadline = setTimeout(() => { console.error('Fixture stalled during ' + phase); process.exit(1); }, 10000);
exercise().then(() => {
  console.log('PASS pinned SSH fetch, inherited agent, host decisions, passphrase, cancellation, diagnostics and prompt limits');
}, () => {
  console.error('Fixture failed during ' + phase);
  process.exitCode = 1;
}).finally(() => clearTimeout(deadline));
