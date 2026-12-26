// Run the pinned migration and creation-time setup paths. Git, filesystem,
// user decisions and worktree-created tasks are simulated in memory.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

const extension = path.join(checkout, 'extensions/git');
const { contributes } = JSON.parse(fs.readFileSync(path.join(extension, 'package.json'), 'utf8'));
function parse(file) {
  const src = fs.readFileSync(path.join(extension, 'src', file), 'utf8');
  return ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => (!ts.isTypeAliasDeclaration(n) && n.name?.text === name) ||
    (ts.isVariableStatement(n) && n.declarationList.declarations[0].name.text === name));
}
function methods(unit, type, names) {
  const cls = declaration(unit, type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
const commands = parse('commands.ts'), git = parse('git.ts');
const repository = parse('repository.ts'), util = parse('util.ts');
function functions(file, names) {
  // Keep each module's private helpers (including splitNulSeparated) separate.
  const body = parse(file).statements.filter(ts.isFunctionDeclaration)
    .map(fn => fn.getText().replace(/^export /, '')).join('\n');
  return 'const {' + names + '} = (() => {\n' + body + '\nreturn {' + names + '};})();';
}
const source = [
  functions('worktreeInclude.ts', 'sanitizeWorktreeIncludePatterns,resolveWorktreeIncludePaths'),
  functions('worktreeSymlink.ts', 'getWorktreeSymlinkFolderCandidates,filterWorktreeSymlinkFolders,createWorktreeSymlink'),
  ...['normalizePath', 'isDescendant', 'pathEquals', 'Limiter'].map(key => declaration(util, key).getText().replace(/^export /, '')),
  ...['STASH_FORMAT', 'stashRegex', 'parseGitStashes'].map(key => declaration(git, key).getText()),
  declaration(commands, 'WorktreeItem').getText(),
  'class Center {', methods(commands, 'CommandCenter', ['migrateWorktreeChanges']),
  '} class Repository {', methods(repository, 'Repository', ['migrateChanges', 'createStash', 'getStashes',
    'popStash', 'createWorktree', '_setupWorktree', '_symlinkWorktreeFolders', '_getWorktreeSymlinkFolders',
    '_getWorktreeIncludePaths', '_copyWorktreeIncludeFiles']),
  '} class Backend {', methods(git, 'Repository',
    ['createStash', 'getStashes', 'popStash', 'popOrApplyStash', 'addWorktree']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const id = 'git.migrateWorktreeChanges', src = '/worktree', dst = '/main';
const config = {
  worktreeIncludeFiles: ['*.txt', 'share/', 'bad\npattern'],
  worktreeSymlinkFolders: ['share/', 'blocked/', 'exists/', 'bad\rpattern'],
};
const events = [], reads = [], warnings = [], copies = [], links = [], patterns = [];
let binding, answer, selected, failed, sourceVisible, setup;
const mocks = {
  command: (name, opts) => (_, key) => { binding = { name, opts, key }; },
  l10n: { t: (s, ...values) => s.replace(/\{(\d+)\}/g, (_, i) => values[i]) },
  path: path.posix, normalize: path.posix.normalize, sep: '/', isWindows: false, isMacintosh: false,
  Uri: { file: fsPath => ({ fsPath }) }, process: { platform: 'win32' },
  GitError: class extends Error {}, GitErrorCodes: { StashConflict: 'conflict' },
  Operation: { Stash: readOnly => ({ readOnly }), Worktree: readOnly => ({ readOnly }) },
  commands: { executeCommand: command => events.push(command) },
  workspace: { getConfiguration: () => ({ get: (key, fallback) => {
    reads.push(key);
    return config[key] ?? fallback;
  } }) },
  window: {
    showInformationMessage: text => events.push(text),
    showErrorMessage(text, options) {
      assert.deepEqual(options, { modal: true });
      events.push(text);
    },
    showWarningMessage(text, options, button) {
      if (button) {
        assert.equal(text, 'Proceed with migrating changes to the current repository?');
        assert.deepEqual(options, { modal: true,
          detail: "This will apply the worktree's changes to this repository and discard changes in the worktree.\nThis is IRREVERSIBLE!" });
        assert.equal(button, 'Proceed');
        events.push('confirm');
        return answer ? button : undefined;
      }
      if (options === 'Show Changes') {
        assert.match(text, /merge conflicts from migrating changes/);
        events.push('conflict');
        return options;
      }
      warnings.push(text);
    },
  },
  os: { tmpdir: () => '/tmp' },
  fsPromises: {
    mkdtemp: path => path + 'mock', mkdir() {}, rm() {}, realpath: path => path,
    writeFile: (_, data) => patterns.push(data),
    lstat(path) {
      if (path === src + '/exists' || path === src + '/already.txt') return {};
      throw Object.assign(new Error('absent'), { code: 'ENOENT' });
    },
    symlink(from, to, type) {
      if (to === src + '/blocked') throw new Error('unsupported link');
      links.push([from, to, type]);
    },
  },
  cp(from, to, options) {
    assert(options.recursive && options.verbatimSymlinks);
    if (to === src + '/bad.txt') throw new Error('copy failed');
    copies.push([from, to]);
  },
};
const { Center, Repository, Backend } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Repository,Backend};')(...Object.values(mocks));
const center = new Center();
function group(root, ...names) {
  return { resourceStates: names.map(name => ({ resourceUri: { fsPath: root + '/' + name } })) };
}
const sha = 'a'.repeat(40);
function checkoutRepo(root, kind, name) {
  const backend = new Backend();
  backend.exec = args => {
    events.push([root, ...args]);
    if (root === dst && args[1] === 'pop' && failed) throw failed;
    if (args[1] === 'list') {
      return { stdout: [sha, sha + ' ' + sha, 'stash@{0}', 'On feature: migration:feature-main', 1, 2].join('\n') + '\0' };
    }
  };
  return Object.assign(new Repository(), {
    root, kind, HEAD: { name }, repository: backend, globalState: { get() {} },
    run: (_, fn) => fn(), closeDiffEditors() {}, logger: { info() {}, warn() {} },
    indexGroup: group(root), workingTreeGroup: group(root), untrackedGroup: group(root),
  });
}
const from = checkoutRepo(src, 'worktree', 'feature'), to = checkoutRepo(dst, 'repository', 'main');
const main = { path: dst, name: 'main' }, linked = { path: src, name: 'feature' };
to.getWorktrees = () => to.worktrees;
center.model = to.repositoryResolver = {
  getRepository: path => path === dst ? to : path === src && sourceVisible ? from : undefined,
};
center.pickRef = async (items, placeholder) => {
  assert.equal(placeholder, 'Select a worktree to migrate changes from');
  const rows = await items;
  events.push(rows.map(r => r.description ?? r.label));
  return rows[selected];
};
function migrate() { return center[binding.key](to); }
function check(...expected) { assert.deepEqual(events.splice(0), expected); }
const push = [src, 'stash', 'push', '-u', '-m', 'migration:feature-main'];
const list = [src, 'stash', 'list', '--format=%H%n%P%n%gd%n%gs%n%at%n%ct', '-z'];
const pop = [dst, 'stash', 'pop', 'stash@{0}'];
const restore = [src, 'stash', 'pop', '--index', 'stash@{0}'];
const start = ['confirm', push, list, pop];

// Emulate independent Git ignore and user-pattern queries, not a union.
const nul = (...names) => names.join('\0') + '\0';
const ignored = ['share/a', 'blocked/b', 'exists/c', 'copy 1.txt', 'already.txt', 'tracked.txt', 'skip.bin', 'bad.txt'];
to.repository.git = {
  exec(root, args) {
    if (args[0] === 'init') return { stdout: '' };
    if (args.includes('check-ignore') || args.includes('--directory')) {
      return { stdout: nul('share/', 'blocked/', 'exists/') };
    }
    if (root === src) return { stdout: nul('tracked.txt') };
    const filter = args.find(a => a.startsWith('--exclude-from='));
    if (!filter) return { stdout: nul(...ignored) };
    if (filter.includes('symlink')) return { stdout: nul(...ignored.slice(0, 3)) };
    return { stdout: nul('share/a', 'copy 1.txt', 'already.txt', 'tracked.txt', 'bad.txt', 'untracked.txt') };
  },
};
(async () => {
  assert.equal(binding.name, id);
  assert.deepEqual(binding.opts.repositoryFilter, ['repository', 'submodule']);
  assert.equal(contributes.commands.find(c => c.command === id).enablement, '!operationInProgress');
  assert.match(contributes.menus.commandPalette.find(c => c.command === id).when, /gitOpenRepositoryCount/);
  for (const key of Object.keys(config)) assert.deepEqual(contributes.configuration.properties['git.' + key].default, []);

  to.worktrees = [];
  await migrate(); check(['$(info) This repository has no worktrees.']);
  to.worktrees = [main];
  await migrate(); check();
  to.worktrees = [main, linked];
  for (selected of [undefined, 0, 1]) {
    await migrate(); check([dst, src]); // cancel, main, or unopened linked worktree
  }
  sourceVisible = true;
  await migrate(); check([dst, src], 'There are no changes in the selected worktree to migrate.');
  from.indexGroup = group(src, 'partial');
  from.workingTreeGroup = group(src, 'partial', 'other');
  from.untrackedGroup = group(src, 'new');
  await migrate(); check([dst, src], 'confirm');
  to.workingTreeGroup = group(dst, 'other');
  to.untrackedGroup = group(dst, 'new');
  await migrate();
  assert.deepEqual(events.shift(), [dst, src]);
  assert.match(events.shift(), /overwritten by merge:\n other\n new/);
  check();

  to.worktrees = [linked];
  to.workingTreeGroup = to.untrackedGroup = group(dst);
  to.indexGroup = group(dst, 'partial'); // target index alone is absent from the pinned preflight
  answer = true;
  await migrate(); check(...start);
  failed = { stderr: 'error: could not restore untracked files from stash' };
  await assert.rejects(migrate(), error => error === failed);
  check(...start, restore);
  failed = { stdout: 'CONFLICT (content): merge conflict in partial' };
  await migrate();
  check(...start, 'conflict', 'workbench.view.scm', restore);
  assert.equal(to.isWorktreeMigrating, true);
  assert.deepEqual(reads, []);
  assert.deepEqual([copies, links], [[], []]);

  // Only worktree creation starts the best-effort symlink and copy sequence.
  const realSetup = to._setupWorktree.bind(to);
  to._setupWorktree = path => setup = realSetup(path);
  to._runWorktreeCreatedTasks = path => events.push(['tasks', path]);
  to.worktrees = [main];
  assert.equal(await to.createWorktree({ path: src, commitish: 'feature' }), src);
  await setup;
  check([dst, 'worktree', 'add', src, 'feature'], ['tasks', src]);
  assert.deepEqual(reads, ['branchPrefix', 'worktreeSymlinkFolders', 'worktreeIncludeFiles']);
  assert.deepEqual(patterns, ['share/\nblocked/\nexists/\n', '*.txt\nshare/\n']);
  assert.deepEqual(links, [[dst + '/share', src + '/share', 'junction']]);
  assert.deepEqual(copies, [[dst + '/copy 1.txt', src + '/copy 1.txt']]);
  assert.deepEqual(warnings, ['Failed to create 1 worktree folder symlink(s).',
    'Failed to copy 1 folder(s)/file(s) to the worktree.']);
  console.log('PASS worktree-to-repository migration, cancellation, overlap, stash argv, pop recovery, conflict and creation-only include/link filters');
})().catch(error => { console.error(error); process.exitCode = 1; });
