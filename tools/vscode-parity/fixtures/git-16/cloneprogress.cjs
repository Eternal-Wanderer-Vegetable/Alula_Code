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
const { StringDecoder } = require('node:string_decoder');
const { EventEmitter } = require('node:events');
assert.equal(commands.find(c => c.command === 'git.cloneRecursive').enablement, '!operationInProgress');
assert.equal(menus.commandPalette.find(c => c.command === 'git.cloneRecursive').when, 'config.git.enabled && !git.missing');

async function exercise(root) {
  const env = { ...process.env, HOME: root, USERPROFILE: root, GIT_CONFIG_NOSYSTEM: '1',
    GIT_CONFIG_GLOBAL: path.join(root, 'empty'), GIT_TERMINAL_PROMPT: '0', GIT_ALLOW_PROTOCOL: 'file' };
  function git(cwd, ...args) {
    const result = spawnSync('git', ['-c', 'core.hooksPath=disabled-hooks', ...args], { cwd, env, timeout: 45000 });
    if (result.status !== 0) throw Object.assign(new Error('git failed'), { stderr: result.stderr.toString() });
    return result.stdout.toString().trimEnd();
  }
  const main = path.join(root, 'main'), middle = path.join(root, 'middle'), leaf = path.join(root, 'leaf');
  for (const [repo, child] of [[leaf], [middle, leaf], [main, middle]]) {
    git(root, 'init', '-b', 'trunk', repo);
    if (child) git(repo, 'submodule', 'add', '--', pathToFileURL(child).href, 'sub');
    git(repo, '-c', 'user.name=test', '-c', 'user.email=test@example.org', 'commit', '--allow-empty', '-m', 'seed');
  }
  const code = [
    'class Git {', methods(source('git'), 'Git', 'clone'), '}',
    'class Manager {', methods(source('cloneManager'), 'CloneManager', 'clone', 'cloneRepository'), '}',
    '({ Git, Manager })',
  ].join('\n');
  let cancel = false, recursive, last;
  const samples = [], token = {};
  class LineStream extends EventEmitter {
    write(line) { this.emit('data', line); }
  }
  const { Git, Manager } = vm.runInNewContext(ts.transpileModule(code, { compilerOptions: {
    target: ts.ScriptTarget.ES2022,
  } }).outputText, {
    path, exists: fs.exists, StringDecoder, byline: { LineStream },
    mkdirp: dir => fs.promises.mkdir(dir, { recursive: true }),
    l10n: { t: s => s }, getSafeNotificationMessage: s => s, ProgressLocation: {},
    window: { withProgress: (opts, run) => {
      assert.equal(opts.cancellable, true);
      samples.length = 0;
      return run({ report: step => samples.push(step.increment) }, token);
    } },
  });
  const cli = new Git();
  cli.exec = (cwd, args, opts) => {
    recursive = args.includes('--recursive');
    last = args[2];
    assert(args.includes('--progress'));
    assert.equal(opts.cancellationToken, token);
    // Inject predictable complete lines into the actual upstream parser.
    const stderr = new EventEmitter();
    opts.onSpawn({ stderr });
    for (const line of ['Counting objects: 50%', 'Compressing objects: 70%',
      'Receiving objects: 50%', 'Resolving deltas: 25%', 'Resolving deltas: 100%']) {
      stderr.emit('data', Buffer.from(line));
    }
    if (cancel) throw new Error('Cancelled');
    return git(cwd, ...args);
  };
  const manager = Object.assign(new Manager(), {
    telemetryReporter: { sendTelemetryEvent() {} }, repositoryCache: { get: () => undefined },
    model: { git: cli }, doPostCloneAction: () => {},
  });
  const clone = name => manager.clone(pathToFileURL(main).href, {
    parentPath: path.join(root, name), recursive: name !== 'ordinary',
  });
  const plain = await clone('ordinary');
  assert.equal(recursive, false);
  assert.deepEqual(samples, [5, 12, 23, 30, 30]);
  assert(git(plain, 'submodule', 'status').startsWith('-'));
  const full = await clone('recursive');
  assert.equal(recursive, true);
  assert.deepEqual(samples, [5, 12, 23, 30, 30]);
  for (const [repo, original] of [[full, main], [path.join(full, 'sub'), middle], [path.join(full, 'sub/sub'), leaf]]) {
    assert.equal(git(repo, 'rev-parse', 'HEAD'), git(original, 'rev-parse', 'HEAD'));
  }
  cancel = true;
  assert.equal(await clone('cancel'), undefined);
  cancel = false;
  fs.renameSync(leaf, path.join(root, 'offline'));
  await assert.rejects(clone('missing'), /git failed/);
  assert.equal(git(last, 'rev-parse', 'HEAD'), git(main, 'rev-parse', 'HEAD'));
  console.log('PASS cloneRecursive: plain uninitialized, two nested pins, 5/17/40/70/100%, cancelled, main left on module failure');
}
const root = fs.mkdtempSync(path.join(os.tmpdir(), 'cloneprogress-'));
exercise(root).finally(() => fs.rmSync(root, { recursive: true, force: true }));
