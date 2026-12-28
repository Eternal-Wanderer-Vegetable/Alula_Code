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

const { pathToFileURL } = require('node:url');
const nls = JSON.parse(fs.readFileSync(path.join(ext, 'package.nls.json'), 'utf8'));
assert.equal(commands.find(c => c.command === 'git.clone').enablement, '!operationInProgress');
assert.equal(menus.commandPalette.find(c => c.command === 'git.clone').when, 'config.git.enabled && !git.missing');
assert.equal(props['git.defaultCloneDirectory'].default, null);
assert(viewsWelcome.some(v => v.view === 'explorer' && v.contents === '%view.workbench.cloneRepository%'));
assert(nls['view.workbench.cloneRepository'].message.includes('command:git.clone '));

async function exercise(root) {
  const env = { ...process.env, HOME: root, USERPROFILE: root, GIT_CONFIG_NOSYSTEM: '1',
    GIT_CONFIG_GLOBAL: path.join(root, 'empty'), GIT_TERMINAL_PROMPT: '0', GIT_ALLOW_PROTOCOL: 'file' };
  function git(cwd, ...args) {
    const result = spawnSync('git', ['-c', 'core.hooksPath=disabled-hooks', ...args], { cwd, env, timeout: 15000 });
    if (result.status !== 0) throw Object.assign(new Error('git failed'), { stderr: result.stderr.toString() });
    return result.stdout.toString().trimEnd();
  }
  const home = path.join(root, 'home'), destination = path.join(root, 'parent');
  const local = path.join(root, 'space repo.git');
  git(root, 'init', '-b', 'trunk', local);
  fs.writeFileSync(path.join(local, 'bytes.bin'), Buffer.from([0, 13, 10, 255]));
  git(local, 'add', 'bytes.bin');
  git(local, '-c', 'user.name=test', '-c', 'user.email=test@example.org', 'commit', '-m', 'fixture');
  const url = pathToFileURL(local).href;
  let configured, initial, selection, picked, forwarded;
  const events = [];
  const code = [
    'class Git {', methods(source('git'), 'Git', 'clone'), '}',
    'class Manager {', methods(source('cloneManager'), 'CloneManager', 'clone', 'cloneRepository'), '}',
    '({ Git, Manager })',
  ].join('\n');
  const { Git, Manager } = vm.runInNewContext(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022,
  } }).outputText, {
    path, os: { homedir: () => home }, exists: fs.exists,
    mkdirp: dir => fs.promises.mkdir(dir, { recursive: true }),
    Uri: { file: fsPath => ({ fsPath }) }, pickRemoteSource: () => picked,
    l10n: { t: s => s }, getSafeNotificationMessage: s => s, ProgressLocation: {},
    workspace: { getConfiguration: () => ({ get: key => key === 'defaultCloneDirectory' ? configured : null }) },
    window: {
      showOpenDialog: opts => { initial = opts.defaultUri.fsPath; return selection; },
      withProgress: (opts, run) => run({}, {}),
    },
  });
  const cli = new Git();
  cli.exec = (cwd, args) => {
    forwarded = args[1];
    return git(cwd, ...args);
  };
  const manager = Object.assign(new Manager(), {
    telemetryReporter: { sendTelemetryEvent: (_, ev) => events.push(ev.outcome) },
    repositoryCache: { get: () => undefined },
    model: { git: cli }, doPostCloneAction: () => {},
  });
  assert.equal(await manager.clone(), undefined);
  picked = ' git clone ' + url + ' ';
  assert.equal(await manager.clone(), undefined);
  assert.deepEqual(events, ['no_URL', 'no_directory']);
  assert.equal(initial, home);
  configured = '~/repos';
  selection = [{ fsPath: destination }];
  const occupied = path.join(destination, 'space repo');
  fs.mkdirSync(occupied, { recursive: true });
  fs.writeFileSync(path.join(occupied, 'keep'), 'user');
  assert.equal(await manager.clone(), occupied + '-1');
  assert.equal(path.normalize(initial), path.join(home, 'repos'));
  assert.equal(forwarded, url);
  assert.equal(git(occupied + '-1', 'config', 'remote.origin.url'), url);
  assert.equal(git(occupied + '-1', 'branch', '--show-current'), 'trunk');
  assert.deepEqual(fs.readFileSync(path.join(occupied + '-1', 'bytes.bin')), Buffer.from([0, 13, 10, 255]));
  await assert.rejects(manager.clone(local), /git failed/);
  assert.equal(forwarded, encodeURI(local));
  assert.equal(fs.readFileSync(path.join(occupied, 'keep'), 'utf8'), 'user');
  const empty = path.join(root, 'empty.git');
  git(root, 'init', '--bare', empty);
  assert.equal(await manager.clone(pathToFileURL(empty).href), path.join(destination, 'empty'));
  await assert.rejects(manager.clone(pathToFileURL(path.join(root, 'absent')).href), /git failed/);
  console.log('PASS git.clone: cancelled twice, home and ~, file URL, suffix, branch, bytes, raw space failure, empty, missing');
}

const root = fs.mkdtempSync(path.join(os.tmpdir(), 'clone-fixture-'));
exercise(root).finally(() => fs.rmSync(root, { recursive: true, force: true }));
