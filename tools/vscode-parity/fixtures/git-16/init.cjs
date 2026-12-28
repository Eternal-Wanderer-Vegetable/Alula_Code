// Exercise the pinned Git extension against real, disposable local repositories.
// UI, SCM registration, host services and the denied-write case are simulated.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const vm = require('node:vm');
const { spawnSync } = require('node:child_process');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
assert.equal(fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const ext = path.join(ref, 'extensions/git');
const { configuration, commands, menus, viewsWelcome } = JSON.parse(fs.readFileSync(path.join(ext, 'package.json'), 'utf8')).contributes;
const props = configuration.properties;
function source(file) {
  const text = fs.readFileSync(path.join(ext, 'src', file + '.ts'), 'utf8');
  return ts.createSourceFile(file, text, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => !ts.isInterfaceDeclaration(n) && !ts.isTypeAliasDeclaration(n) &&
    (n.name?.text === name || n.declarationList?.declarations[0].name.text === name));
}
function extract(unit, ...names) {
  return names.map(name => declaration(unit, name).getText().replace(/^export /, '')).join('\n');
}
function methods(unit, type, ...names) {
  const { members } = declaration(unit, type);
  return names.map(name => members.find(n => n.name?.text === name && n.body).getText()).join('\n');
}

function compile() {
  const cli = source('git'), model = source('model'), center = source('commands');
  const code = [
    extract(source('util'), 'assign', 'normalizePath', 'isDescendant', 'pathEquals', 'Versions'),
    extract(source('decorators'), 'decorate', '_sequentialize', 'sequentialize'),
    extract(source('notification'), 'getSafeNotificationMessage'),
    extract(source('api/git.constants'), 'GitErrorCodes'),
    extract(cli, 'GitConfigParser', 'GitStatusParser', 'GitError', 'getGitErrorCode', 'sanitizePath'),
    'class Git {', methods(cli, 'Git', 'init', 'compareGitVersionTo', 'getRepositoryRoot',
      'getRepositoryDotGit', 'exec', '_exec', 'spawn', 'getCwd'), '}',
    'class Model {', methods(model, 'Model', 'openRepository', 'getRepositoryRoot', 'getRepositoryRootRealPath',
      'getWorkspaceFolderRealPath', 'shouldRepositoryBeIgnored', 'isRepositoryOutsideWorkspace'), '}',
    extract(center, 'sanitizeBranchName'),
    'class Center {', methods(center, 'CommandCenter', 'init', 'createCommand', 'showErrorNotification'), '}',
    '({ Git, Model, Center, GitStatusParser })',
  ].join('\n');
  return new vm.Script(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
  } }).outputText);
}

function manifest() {
  const nls = JSON.parse(fs.readFileSync(path.join(ext, 'package.nls.json'), 'utf8'));
  const cmd = commands.find(c => c.command === 'git.init');
  assert.equal(cmd.title, '%command.init%');
  assert.equal(nls['command.init'], 'Initialize Repository');
  assert.equal(cmd.enablement, '!operationInProgress');
  assert.equal(menus.commandPalette.find(c => c.command === 'git.init').when,
    "config.git.enabled && !git.missing && remoteName != 'codespaces'");
  for (const state of ['folder', 'workspace', 'empty', 'emptyWorkspace']) {
    const name = 'view.workbench.scm.' + state;
    const entry = viewsWelcome.find(v => v.view === 'scm' && v.contents === '%' + name + '%');
    assert(entry);
    const link = nls[name].message.match(/\(command:git\.init([^)]*)\)/);
    if (state.startsWith('empty')) {
      assert.equal(link, null);
    } else {
      assert.equal(link[1], state === 'folder' ? '?%5Btrue%5D' : '');
      for (const gate of ['git.state == initialized', 'scm.providerCount == 0', 'git.parentRepositoryCount == 0',
        'git.unsafeRepositoryCount == 0', 'git.closedRepositoryCount == 0', "remoteName != 'codespaces'"]) {
        assert(entry.when.includes(gate));
      }
    }
  }
  assert.equal(props['git.defaultBranchName'].default, 'main');
  assert.equal(props['git.defaultBranchName'].scope, 'resource');
  assert.equal(props['git.branchWhitespaceChar'].default, '-');
}

const name = '中文 😀.txt';
const bytes = Buffer.from('\ufeff既有文件 😀\r\n第二行\r\n');
function setup(tmp) {
  const env = {
    PATH: process.env.PATH, HOME: tmp, USERPROFILE: tmp, XDG_CONFIG_HOME: tmp, TMP: tmp, TEMP: tmp,
    GIT_CONFIG_GLOBAL: path.join(tmp, 'global.gitconfig'), GIT_CONFIG_NOSYSTEM: '1', GIT_TERMINAL_PROMPT: '0',
    GIT_ALLOW_PROTOCOL: 'file', GIT_CEILING_DIRECTORIES: tmp, LC_ALL: 'C',
  };
  for (const key of ['SYSTEMROOT', 'COMSPEC', 'WINDIR']) if (process.env[key]) env[key] = process.env[key];
  function run(cwd, args) {
    const rel = path.relative(tmp, fs.realpathSync(cwd));
    assert(!rel.startsWith('..') && !path.isAbsolute(rel));
    const p = spawnSync('git', args, { cwd, env, windowsHide: true, timeout: 30000, input: '', encoding: 'utf8' });
    assert(Number.isInteger(p.status));
    return { exitCode: p.status, stdout: p.stdout, stderr: p.stderr };
  }
  function git(cwd, ...args) {
    const result = run(cwd, args);
    assert.equal(result.exitCode, 0, args[0] + ': ' + result.stderr);
    return result.stdout.trimEnd();
  }
  fs.writeFileSync(env.GIT_CONFIG_GLOBAL, '[init]\n\tdefaultBranch = from-git\n');
  function folder(label, parent = tmp) {
    const dir = path.join(parent, label);
    fs.mkdirSync(dir);
    fs.writeFileSync(path.join(dir, name), bytes);
    return dir;
  }
  function verify(dir, branch) {
    assert.equal(path.resolve(git(dir, 'rev-parse', '--show-toplevel')), dir);
    assert.equal(git(dir, 'symbolic-ref', '--short', 'HEAD'), branch);
    assert.equal(run(dir, ['rev-parse', '--verify', '-q', 'HEAD']).exitCode, 1);
    assert.equal(git(dir, 'status', '--porcelain', '-z', '-uall'), '?? ' + name + '\0');
    assert.deepEqual(fs.readFileSync(path.join(dir, name)), bytes);
  }
  return { run, git, folder, verify, home: folder('home'), version: git(tmp, '--version').split(' ')[2] };
}

function host(script, fixture) {
  const { home, version, run, git } = fixture;
  const registry = new Map(), noop = () => {};
  const logger = { trace: noop, info: noop, warn: noop, error: noop };
  const uri = fsPath => ({ fsPath, authority: '', scheme: 'file', toString: () => 'file://' + fsPath });
  const workspace = {
    getConfiguration(section) {
      assert.equal(section, 'git');
      return { get: (key, fallback) => cfg[key] ?? props['git.' + key]?.default ?? fallback };
    },
    updateWorkspaceFolders(start, removed, folder) { log.add = [start, removed, folder.uri.fsPath]; },
    requestResourceTrust({ uri }) { log.trust = uri.fsPath; return !input.untrusted; },
  };
  let cfg, input, log;
  const { Git, Model, Center, GitStatusParser } = script.runInNewContext({
    path, normalize: path.normalize, sep: path.sep, fs: { promises: fs.promises, readFile: fs.promises.readFile },
    isWindows: process.platform === 'win32', isMacintosh: process.platform === 'darwin',
    os: { homedir: () => home }, process: { env: {} }, Uri: { file: uri }, workspace, console: logger,
    l10n: { t: (text, ...args) => text.replace(/\{(\d+)\}/g, (_, i) => args[i]) },
    command: (id, options = {}) => (_, key) => { registry.set(id, { key, options }); },
    commands: { executeCommand(id, target, ...args) { log.action = [id, target.fsPath, ...args]; } },
    window: {
      showQuickPick(items, options) {
        log.picker = [options.placeHolder, options.ignoreFocusOut, ...Array.from(items, i => [i.label, i.description])];
        return items[input.pick];
      },
      showOpenDialog(options) {
        const { canSelectFiles, canSelectFolders, canSelectMany, defaultUri, openLabel } = options;
        log.dialog = [canSelectFiles, canSelectFolders, canSelectMany, defaultUri.fsPath, openLabel];
        return input.target ? [uri(input.target)] : undefined;
      },
      showWarningMessage(...args) { log.warning = args; return input.warning; },
      showInformationMessage(...args) { log.info = args; return input.answer; },
      showErrorMessage(message, { modal }, ...choices) { log.error = [message, modal, ...choices]; },
    },
    cp: { spawn(_, args, { cwd }) {
      if (args[0] === 'init') {
        log.init = [cwd, ...args];
        if (input.denied) return { exitCode: 128, stderr: 'fatal: cannot mkdir .git: Permission denied\n', stdout: '' };
      }
      return run(cwd, Array.from(args));
    } },
    exec: child => child,
    Repository: class {
      constructor(repo) { this.root = repo.root; }
      status() {
        const parser = new GitStatusParser();
        parser.update(git(this.root, 'status', '--porcelain', '-z', '-uall'));
        log.status = Array.from(parser.status, s => s.x + s.y + ' ' + s.path);
      }
    },
  }, { contextCodeGeneration: { strings: false, wasm: false } });
  const cli = Object.assign(new Git(), { path: 'fixture', env: {}, commandsToLog: [], log: noop,
    open: root => ({ root }) });
  const model = Object.assign(new Model(), {
    git: cli, logger, repositories: [], state: 'initialized', _workspaceFolders: new Map(),
    getRepositoryExact: p => p === input.opened ? { root: p } : undefined,
    globalState: { get: noop }, _repositoryCache: { update: noop },
    _parentRepositoriesManager: { hasRepository: () => false, addRepository: p => { log.outside = p; } },
    showParentRepositoryNotification: () => { log.parentPrompt = true; },
    _closedRepositoriesManager: { isRepositoryClosed: p => input.closed === p, deleteRepository: noop },
    open: repo => { log.open = repo.root; },
    _initialStatusLimiter: { queue: async fn => { assert(log.open); await fn(); } },
  });
  const center = Object.assign(new Center(), { git: cli, model, logger, telemetryReporter: { sendTelemetryEvent: noop } });
  const { key, options } = registry.get('git.init');
  assert.equal(options.repository, undefined);
  const invoke = center.createCommand('git.init', key, center[key], options);
  return async function execute(scenario = {}) {
    input = scenario;
    log = {};
    cfg = input.settings ?? {};
    cli.version = input.version ?? version;
    workspace.workspaceFolders = input.roots?.map(p => ({ name: path.basename(p), uri: uri(p) }));
    await invoke(...(input.skip ? [true] : []));
    return log;
  };
}

async function check(tmp) {
  manifest();
  const f = setup(tmp), invoke = host(compile(), f);
  const { folder, verify, home } = f;
  const root = folder('中文 目录 😀'), other = folder('other');
  const picker = ['Pick workspace folder to initialize git repo in', true];
  const browse = ['Choose Folder...', undefined];
  const dialog = dir => [false, true, false, dir, 'Initialize Repository'];
  const untouched = dir => {
    assert.deepEqual(fs.readdirSync(dir), [name]);
    assert.deepEqual(fs.readFileSync(path.join(dir, name)), bytes);
  };
  const registered = (log, dir) => {
    assert.equal(log.trust, dir);
    assert.equal(log.open, dir);
    assert.deepEqual(log.status, ['?? ' + name]);
    assert.equal(log.error, undefined);
  };

  assert.deepEqual(await invoke(), { dialog: dialog(home) });
  assert.deepEqual(await invoke({ roots: [root] }), { picker: [...picker, [path.basename(root), root], browse] });
  assert.deepEqual(await invoke({ roots: [other], pick: 1 }),
    { picker: [...picker, ['other', other], browse], dialog: dialog(other) });
  const cancelled = await invoke({ target: home });
  assert.deepEqual(cancelled.warning, ['This will create a Git repository in "' + home +
    '". Are you sure you want to continue?', 'Initialize Repository']);
  assert.equal(cancelled.init, undefined);
  for (const dir of [root, other, home]) untouched(dir);

  const single = await invoke({ roots: [root], skip: true });
  assert.deepEqual(single.init, [root, 'init', '-b', 'main']);
  for (const key of ['picker', 'dialog', 'info']) assert.equal(single[key], undefined);
  registered(single, root);
  verify(root, 'main');
  const multi = await invoke({ roots: [root, other], skip: true, pick: 1, version: '2.28.0',
    settings: { defaultBranchName: '  --feature/a b..c  ', branchWhitespaceChar: '_' } });
  assert.deepEqual(multi.picker, [...picker, [path.basename(root), root], ['other', other], browse]);
  assert.deepEqual(multi.init, [other, 'init', '-b', 'feature/a_b_c']);
  assert.equal(multi.info, undefined);
  registered(multi, other);
  verify(other, 'feature/a_b_c');

  const match = folder('choose-existing-root');
  const same = await invoke({ roots: [match], pick: 1, target: match, settings: { defaultBranchName: '' } });
  assert.deepEqual(same.init, [match, 'init']);
  assert.equal(same.info, undefined);
  registered(same, match);
  verify(match, 'from-git');
  const legacy = folder('legacy');
  assert.deepEqual((await invoke({ target: legacy, version: '2.27.0' })).init, [legacy, 'init']);
  verify(legacy, 'from-git');

  const empty = await invoke({ target: home, warning: 'Initialize Repository' });
  assert.deepEqual(empty.dialog, dialog(home));
  assert.deepEqual(empty.info, ['Would you like to open the initialized repository?', 'Open', 'Open in New Window']);
  registered(empty, home);
  verify(home, 'main');
  for (const answer of ['Open', 'Open in New Window', 'Add to Workspace', undefined]) {
    const target = folder(answer ?? 'dismiss');
    const log = await invoke({ roots: [root, other], pick: 2, target, answer });
    assert.deepEqual(log.dialog, dialog(root));
    assert.deepEqual(log.info, ['Would you like to open the initialized repository, or add it to the current workspace?',
      'Open', 'Open in New Window', 'Add to Workspace']);
    if (answer === 'Add to Workspace') assert.deepEqual(log.add, [2, 0, target]);
    else if (answer) assert.deepEqual(log.action, ['vscode.openFolder', target, ...(answer === 'Open' ? [] : [true])]);
    else {
      assert.equal(log.outside, target);
      assert.equal(log.parentPrompt, true);
    }
    assert.equal(log.open, undefined);
    verify(target, 'main');
  }

  // Pinned upstream calls git init before checking opened/closed state or ancestors.
  const existing = await invoke({ roots: [other], pick: 0, opened: other });
  assert.deepEqual(existing, { picker: [...picker, ['other', other], browse], init: [other, 'init', '-b', 'main'] });
  verify(other, 'feature/a_b_c');
  const child = folder('nested', root);
  assert.equal(path.resolve(f.git(child, 'rev-parse', '--show-toplevel')), root);
  const nested = await invoke({ roots: [child], skip: true });
  assert.equal(nested.warning, undefined);
  registered(nested, child);
  verify(child, 'main');
  assert.deepEqual(fs.readFileSync(path.join(root, name)), bytes);
  assert.equal(f.git(root, 'symbolic-ref', '--short', 'HEAD'), 'main');
  for (const option of ['closed', 'untrusted', 'ignored']) {
    const target = folder(option);
    const log = await invoke({ roots: [target], skip: true, closed: option === 'closed' ? target : undefined,
      untrusted: option === 'untrusted', settings: { ignoredRepositories: option === 'ignored' ? [target] : [] } });
    assert.equal(log.open, undefined);
    assert.equal(log.trust, option === 'untrusted' ? target : undefined);
    verify(target, 'main');
  }

  const denied = folder('readonly');
  const failure = await invoke({ roots: [denied], skip: true, denied: true });
  assert.deepEqual(failure.error, ['Git: fatal: cannot mkdir .git: Permission denied', true,
    'Open Git Log', 'Show Command Output']);
  assert.equal(failure.open, undefined);
  untouched(denied);
  const broken = folder('broken');
  fs.writeFileSync(path.join(broken, '.git'), 'existing file\n');
  const invalidFile = await invoke({ target: broken });
  assert.match(invalidFile.error[0], /invalid gitfile format/);
  assert.equal(invalidFile.info, undefined);
  assert.equal(invalidFile.open, undefined);
  assert.equal(fs.readFileSync(path.join(broken, '.git'), 'utf8'), 'existing file\n');
  const invalid = folder('invalid');
  const badName = await invoke({ target: invalid, settings: { defaultBranchName: 'x?y' } });
  assert.deepEqual(badName.init, [invalid, 'init', '-b', 'x?y']);
  assert.match(badName.error[0], /invalid initial branch name/);
  assert.equal(badName.info, undefined);
  assert.equal(badName.open, undefined);
  for (const dir of [broken, invalid]) assert.deepEqual(fs.readFileSync(path.join(dir, name)), bytes);
  return { git: f.version, invalidBranchLeftDotGit: fs.existsSync(path.join(invalid, '.git')) };
}

const tmp = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'git-init-702-')));
check(tmp).then(result => console.log(JSON.stringify({
  command: 'git.init', ...result, paths: 'empty, single, multi, dialog, cancellation, home confirmation',
  branches: 'default, sanitized, Git config, simulated legacy version', open: 'current, new, add, dismiss, SCM gates',
  upstream: 'reinitializes existing and permits nested', errors: 'simulated denied write, real gitfile and branch errors',
}))).finally(() => fs.rmSync(tmp, { recursive: true, force: true }));
