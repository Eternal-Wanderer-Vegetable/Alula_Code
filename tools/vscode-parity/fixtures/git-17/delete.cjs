// Execute the pinned command, repository operation and Git argument builder.
// The host and groups are injected, while Git and disk state are real.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim(),
  '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const root = path.join(checkout, 'extensions/git');
const json = name => JSON.parse(fs.readFileSync(path.join(root, name), 'utf8'));
const { commands, menus } = json('package.json').contributes;
const entry = commands.find(c => c.command === 'git.delete');
assert.equal(json('package.nls.json')[entry.title.slice(1, -1)], 'Delete');
assert.equal(entry.enablement, '!operationInProgress');
assert.deepEqual(Object.keys(menus).filter(m => menus[m].some(c => c.command === entry.command)), ['commandPalette']);
assert.equal(menus.commandPalette.find(c => c.command === entry.command).when,
  'config.git.enabled && !git.missing && gitOpenRepositoryCount != 0 && resourceScheme == file');

function source(file) {
  return ts.createSourceFile(file, fs.readFileSync(path.join(root, 'src', file + '.ts'), 'utf8'), ts.ScriptTarget.Latest, true);
}
const declaration = (unit, name) => unit.statements.find(n => n.name?.text === name && n.body);
function methods(file, name, ...keys) {
  const type = source(file).statements.find(n => n.name?.text === name && ts.isClassDeclaration(n));
  return keys.map(k => type.members.find(m => m.name?.text === k && m.body).getText()).join('\n');
}
const code = [
  ...['normalizePath', 'isDescendant', 'pathEquals', 'relativePathWithNoFallback'].map(k =>
    declaration(source('util'), k).getText().replace(/^export /, '')),
  declaration(source('git'), 'sanitizeRelativePath').getText(),
  'class Center {', methods('commands', 'CommandCenter', 'delete'), '}',
  'class Repository {', methods('repository', 'Repository', 'rm'), '}',
  'class Backend {', methods('git', 'Repository', 'rm', 'sanitizeRelativePath'), '}',
].join('\n');
const calls = [], notices = [], closed = [];
const window = { showInformationMessage(m) { notices.push(m); } };
const mocks = {
  window, path, sep: path.sep, normalize: path.normalize, isWindows: process.platform === 'win32',
  isMacintosh: process.platform === 'darwin', command(id) { assert.equal(id, 'git.delete'); return () => {}; },
  Operation: { Remove: 'remove' }, l10n: { t: s => s }, commands: { executeCommand: id => closed.push(id) },
};
const compiled = ts.transpileModule(code, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;
const { Center, Repository, Backend } = new Function(...Object.keys(mocks), compiled +
  '\nreturn { Center, Repository, Backend };')(...Object.values(mocks));

const cwd = fs.mkdtempSync(path.join(require('node:os').tmpdir(), 'alula-delete-'));
const env = { ...process.env };
for (const key of Object.keys(env)) if (/^GIT_/i.test(key)) delete env[key];
Object.assign(env, { GIT_CONFIG_NOSYSTEM: '1', HOME: cwd, GIT_CONFIG_GLOBAL: path.join(cwd, 'none') });
const git = (...args) => execFileSync('git', args, { cwd, env, windowsHide: true, stdio: ['ignore', 'pipe', 'pipe'] });
const name = '子 目录/中文 😀.txt', disk = path.join(cwd, name);
const uri = { fsPath: disk, toString: () => disk };
const bytes = Buffer.from('\uFEFF内容 👩‍💻\r\n');
const backend = Object.assign(new Backend(), {
  repositoryRoot: cwd, logger: { trace() {} }, exec(args) { calls.push(args); git(...args); }
});
const groups = ['workingTreeGroup','indexGroup','mergeGroup','untrackedGroup'];
const repo = Object.assign(new Repository(), {
  repository: backend, run(op, task) { assert.equal(op, 'remove'); return task(); }
});
for (const group of groups) repo[group] = { resourceStates: [] };
const center = Object.assign(new Center(), { model: { getRepository: id => id === uri ? repo : null } });
const state = () => git('status','--porcelain','-z','-uall').toString();
async function run() {
  git('init','-q','-b','main');
  git('config','core.autocrlf','false');
  fs.mkdirSync(path.dirname(disk));
  fs.writeFileSync(disk, bytes);
  git('add','--all');
  git('-c','user.name=Test','-c','user.email=test@example.invalid','commit','-qm','base');
  await center.delete();
  await center.delete({});
  window.activeTextEditor = { document: { uri, isDirty: false } };
  for (const group of groups) {
    repo[group].resourceStates.push({ resourceUri: uri });
    await center.delete();
    repo[group].resourceStates.length = 0;
  }
  assert.equal(notices.length, 4);
  assert.deepEqual(calls, []);
  for (const dirty of [true,false]) {
    window.activeTextEditor.document.isDirty = dirty;
    await center.delete();
    assert.deepEqual(calls.pop(), ['rm','--',name]);
    assert.equal(state(), 'D  ' + name + '\0');
    assert.equal(fs.existsSync(disk), false);
    assert.deepEqual(closed.splice(0), dirty ? [] : ['workbench.action.closeActiveEditor']);
    git('restore','--source=HEAD','--staged','--worktree','--',name);
    assert.deepEqual(fs.readFileSync(disk),bytes);
  }
  for (const kind of ['unstaged','staged','removed from index']) {
    if (kind === 'removed from index') git('rm','--cached','--',name);
    fs.writeFileSync(disk,'worktree');
    if (kind === 'staged') git('add','--',name);
    const before = git('ls-files','--stage','-z');
    fs.unlinkSync(disk);
    assert.deepEqual(git('ls-files','--stage','-z'),before);
    assert.ok(state().includes((kind === 'staged' ? 'MD ' : kind === 'removed from index' ? 'D  ' : ' D ') + name));
    fs.writeFileSync(disk,'worktree',{flag:'wx'});
    assert.deepEqual(git('ls-files','--stage','-z'),before);
    git('restore','--source=HEAD','--staged','--worktree','--',name);
  }
  const fresh = path.join(cwd, '新文件.txt');
  const original = git('ls-files','--stage','-z');
  fs.writeFileSync(fresh,bytes);
  assert.equal(state(),'?? 新文件.txt\0');
  fs.unlinkSync(fresh);
  assert.equal(state(),'');
  fs.writeFileSync(fresh,bytes,{flag:'wx'});
  assert.equal(state(),'?? 新文件.txt\0');
  assert.deepEqual(git('ls-files','--stage','-z'),original);
  fs.writeFileSync(disk,'new content');
  await assert.rejects(center.delete(uri));
  assert.deepEqual(closed,[]);
  assert.equal(fs.readFileSync(disk,'utf8'),'new content');
  console.log('PASS git-17 delete: groups, clean/dirty editors, rm, restoration, external changes');
}
run().finally(() => fs.rmSync(cwd, { recursive: true, force: true }));
