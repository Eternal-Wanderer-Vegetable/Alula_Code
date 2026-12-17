// app/native/tsserver/node tools/vscode-parity/p08-npm-tree.mjs <Code-OSS checkout>
// Real extension activation, script reader, task discovery and tree provider.
// The host, disk, executable lookup and unrelated contributions are in-memory substitutes.
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { existsSync } from 'node:fs';
import path from 'node:path';

const sha = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
const ref = path.resolve(process.argv[2]);
const git = (...args) => execFileSync('git', ['-C', ref, ...args], { encoding: 'utf8' });
assert.equal(git('rev-parse', 'HEAD').trim(), sha);
const read = file => git('show', sha + ':extensions/npm/' + file);
const manifest = JSON.parse(read('package.json'));
const view = manifest.contributes.views.explorer.find(item => item.id === 'npm');
assert.equal(view.when, 'npm:showScriptExplorer');
assert.equal(view.visibility, 'hidden');
assert.equal(manifest.capabilities.untrustedWorkspaces.supported, 'limited');
const require = createRequire(import.meta.url);
const ts = require('../../app/native/tsserver/typescript/lib/typescript.js');
const npm = createRequire(path.join(ref, 'extensions/npm/package.json'));
const useRefParser = existsSync(path.join(ref, 'extensions/npm/node_modules/jsonc-parser'));
const parser = useRefParser
  ? npm('jsonc-parser')
  : await import('../../scripts/html-language-server/node_modules/jsonc-parser/lib/esm/main.js');
const modules = ['readScripts', 'tasks', 'npmView', 'npmMain'].map(name => {
  const { outputText } = ts.transpileModule(read('src/' + name + '.ts'), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022, esModuleInterop: true },
  });
  return [name, Function('require', 'exports', outputText)];
});

class EventEmitter {
  listeners = new Set();
  event = listener => {
    this.listeners.add(listener);
    return { dispose: () => this.listeners.delete(listener) };
  };
  fire(value) { for (const fn of this.listeners) fn(value); }
}
class Uri {
  static file(file) { return new Uri(file); }
  constructor(file) { this.fsPath = path.resolve(file); this.path = this.fsPath.replaceAll('\\', '/'); }
  scheme = 'file';
  toString() { return 'file://' + this.path; }
}
class Position { constructor(line, character) { Object.assign(this, { line, character }); } }
class Range { constructor(start, end) { Object.assign(this, { start, end }); } }
class Location { constructor(uri, range) { Object.assign(this, { uri, range }); } }
class TreeItem { constructor(label, collapsibleState) { Object.assign(this, { label, collapsibleState }); } }
class Task { constructor(definition, scope, name) { Object.assign(this, { definition, scope, name }); } }
const noOp = () => {};
const forbidden = () => assert.fail('No external calls or task execution permitted');
const source = '{"name":"demo😀",\n"scripts":{"build app":"echo one","test":"echo test"},\n"dependencies":{"sample":""}}';
const roots = ['right', 'left'].map(name => ({ name, uri: Uri.file(path.join('virtual', name)) }));
const file = (folder, sub = '') => path.join(folder.uri.fsPath, sub, 'package.json');
const [right, left] = roots.map(root => file(root));

async function fixture(trusted, files) {
  const change = new EventEmitter(), create = new EventEmitter(), remove = new EventEmitter();
  const configuration = new EventEmitter(), folders = new EventEmitter();
  const settings = { autoDetect: 'on', scriptExplorerAction: 'open', scriptExplorerExclude: [] };
  const commands = new Map();
  const context = {};
  const counts = { reads: 0, lookups: 0, refresh: 0, hover: 0 };
  let tree, opened, collapse;
  const api = {
    Uri, Position, Range, Selection: Range, Location, TreeItem, Task, EventEmitter,
    ThemeIcon: class {}, TreeItemCollapsibleState: { None: 0, Expanded: 2 },
    TaskGroup: { Build: 1, Test: 2, Clean: 3 }, ShellExecution: class {}, ShellQuoting: { Strong: 1 },
    RelativePattern: class { constructor(folder, pattern) { Object.assign(this, { folder, pattern }); } },
    CancellationTokenSource: class { cancel() {} },
    l10n: { t: text => text },
    languages: { registerHoverProvider: noOp },
    tasks: { registerTaskProvider: noOp, executeTask: forbidden },
    commands: {
      registerCommand(id, fn, receiver) { commands.set(id, fn.bind(receiver)); },
      executeCommand(id, key, value) {
        assert.equal(id, 'setContext');
        context[key] = value;
      },
    },
    window: {
      registerTerminalQuickFixProvider: noOp,
      createTreeView(id, options) {
        assert.equal(id, view.id);
        tree = options.treeDataProvider;
        collapse = options.showCollapseAll;
        tree.onDidChangeTreeData(() => counts.refresh++);
      },
      showTextDocument(doc, options) { opened = { uri: doc.uri, ...options }; },
    },
    workspace: {
      isTrusted: trusted, workspaceFolders: roots,
      getConfiguration: section => ({ get: (key, fallback) => section === 'npm' ? settings[key] ?? fallback : fallback }),
      getWorkspaceFolder: uri => roots.find(root => uri.fsPath.startsWith(root.uri.fsPath + path.sep)),
      onDidChangeConfiguration: configuration.event, onDidChangeWorkspaceFolders: folders.event,
      createFileSystemWatcher(glob) {
        assert.equal(glob, '**/package.json');
        return { onDidCreate: create.event, onDidChange: change.event, onDidDelete: remove.event };
      },
      async findFiles(pattern) {
        assert.equal(pattern.pattern ?? pattern, '**/package.json');
        return [...files.keys()].filter(name => !pattern.folder ||
          name.startsWith(pattern.folder.uri.fsPath + path.sep)).map(Uri.file);
      },
      async openTextDocument(uri) {
        counts.reads++;
        const text = files.get(uri.fsPath);
        assert.equal(typeof text, 'string');
        return { uri, getText: () => text, positionAt(offset) {
          const lines = text.slice(0, offset).split('\n');
          return new Position(lines.length - 1, lines.at(-1).length);
        } };
      },
    },
  };
  const imports = {
    vscode: api, path, fs: { exists: (name, done) => done(files.has(name)) },
    'jsonc-parser': parser, 'vscode-uri': { Utils: { basename: uri => path.basename(uri.fsPath) } },
    minimatch: forbidden, './preferred-pm': { findPreferredPM: forbidden }, './notification': {},
    'request-light': { configure: noOp, xhr: forbidden },
    which: async () => { counts.lookups++; return '/mock/npm'; },
    './features/jsonContributions': { addJSONProviders: noOp },
    './commands': { runSelectedScript: forbidden, selectAndRunScriptFromFolder: forbidden },
    './scriptHover': { NpmScriptHoverProvider: class {}, invalidateHoverScriptsCache: () => counts.hover++ },
    './npmScriptLens': { NpmScriptLensProvider: class {} },
  };
  for (const [name, load] of modules) {
    load(id => { assert.ok(Object.hasOwn(imports, id), id); return imports[id]; }, imports['./' + name] = {});
  }
  await imports['./npmMain'].activate({ subscriptions: [] });
  assert.equal(collapse, true);
  assert.equal(counts.lookups, Number(trusted));
  return { tree, context, commands, counts, change, create, remove, folders, collapse,
    opened: () => opened, configure(key, value) {
      settings[key] = value;
      configuration.fire({ affectsConfiguration: id => id === 'npm.' + key });
    } };
}

const labels = rows => rows.map(row => row.label);
console.log(JSON.stringify({ sha, ts: ts.version, view: view.id, visibility: view.visibility, when: view.when,
  parser: useRefParser ? 'ref/extensions/npm' : 'scripts/html-language-server',
  untrusted: manifest.capabilities.untrustedWorkspaces.supported,
  scope: 'mock host and disk, collapse registration only, no npm, install, debug or extension host' }));
for (const trusted of [true, false]) {
  const files = new Map([[right, source.replace('one', 'two')], [left, source]]);
  const f = await fixture(trusted, files);
  const top = () => f.tree.getChildren();
  const initial = await top();
  assert.equal(f.context[view.when], true);
  assert.deepEqual(labels(initial), ['left', 'right']);
  const scripts = [];
  for (const root of initial) {
    assert.equal(root.collapsibleState, 2);
    const [pkg] = await f.tree.getChildren(root);
    assert.equal(pkg.collapsibleState, 2);
    const children = await f.tree.getChildren(pkg);
    assert.deepEqual(labels(children), ['build app', 'test']);
    const task = children[0];
    assert.equal(task.command.command, 'vscode.open');
    assert.equal(f.tree.getParent(task), pkg);
    await f.commands.get('npm.openScript')(task);
    const opened = f.opened();
    assert.equal(opened.uri.fsPath, file(root.workspaceFolder));
    assert.equal(opened.preserveFocus, true);
    const { line, character } = opened.selection.start;
    assert.equal(source.split('\n')[0].length + 1 + character, source.indexOf('"build app"'));
    assert.equal(line, 1);
    scripts.push({ root: root.label, name: task.label, detail: task.description, line, character });
  }
  const count = f.counts.reads;
  const hot = file(roots[0], 'apps/ui');
  files.set(hot, '{"scripts":{"hot":"echo 3"}}');
  assert.equal(await top(), initial);
  const cachedReadDelta = f.counts.reads - count;
  assert.equal(cachedReadDelta, 0);
  f.create.fire(Uri.file(hot));
  const changed = await top();
  assert.notEqual(changed, initial);
  const grouped = await f.tree.getChildren(changed[1]);
  assert.deepEqual(labels(grouped), ['package.json', path.join('apps', 'ui', 'package.json')]);
  const nested = grouped.find(item => item.resourceUri.fsPath === hot);
  const nestedScripts = await f.tree.getChildren(nested);
  assert.deepEqual(labels(nestedScripts), ['hot ', 'install ']);
  assert.ok(nestedScripts.some(item => item.description === 'echo 3'));
  files.set(hot, '{"scripts":{"hot":"echo 44"}}');
  f.change.fire(Uri.file(hot));
  const updated = (await top())[1].packages.find(item => item.resourceUri.fsPath === hot);
  assert.ok(updated.scripts.some(item => item.description === 'echo 44'));
  files.delete(hot);
  f.remove.fire(Uri.file(hot));
  assert.equal((await top())[1].packages.length, 1);
  assert.equal(f.counts.hover, 3);
  const beforeAction = f.counts.reads;
  f.configure('scriptExplorerAction', 'run');
  const command = (await top())[0].packages[0].scripts[0].command.command;
  assert.equal(command, 'npm.runScript');
  assert.equal(f.counts.reads, beforeAction);
  f.configure('scriptExplorerExclude', ['^test$']);
  assert.deepEqual(labels((await top())[0].packages[0].scripts), ['build app']);
  f.configure('autoDetect', 'off');
  const disabled = (await top())[0].label;
  assert.match(disabled, /npm\.autoDetect/);
  f.configure('autoDetect', 'on');
  files.delete(right);
  const z = file(roots[1], 'z'), a = file(roots[1], 'a');
  files.set(z, source);
  files.set(a, source);
  f.folders.fire({});
  const sorted = labels(await top());
  assert.deepEqual(sorted, [path.join('a', 'package.json'), 'package.json', path.join('z', 'package.json')]);
  const reads = f.counts.reads;
  f.commands.get('npm.refresh')();
  assert.deepEqual(labels(await top()), sorted);
  assert.ok(f.counts.reads > reads);
  files.clear();
  f.remove.fire(Uri.file(left));
  assert.equal((await top())[0].contextValue, 'noscripts');
  assert.equal(f.context[view.when], true);
  console.log(JSON.stringify({ trusted, scripts, collapseAll: f.collapse, grouped: labels(grouped),
    nested: labels(nestedScripts), sorted, disabled, command, afterLastDelete: f.context[view.when],
    cachedReadDelta, events: ['create', 'change', 'delete', 'configuration', 'folders', 'npm.refresh'], counts: f.counts }));
}
const empty = await fixture(true, new Map());
assert.equal(empty.context[view.when], undefined);
console.log(JSON.stringify({ emptyActivation: 'no context key' }));
