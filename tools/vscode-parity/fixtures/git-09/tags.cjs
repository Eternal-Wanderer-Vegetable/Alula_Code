// Run the pinned tag commands, ref parser and artifacts provider. The Git process,
// clipboard, history change events and editor responses are simulated in memory.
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
const menus = JSON.parse(fs.readFileSync(path.join(extension, 'package.json'), 'utf8')).contributes.menus;
function parse(file) {
  const src = fs.readFileSync(path.join(extension, 'src', file), 'utf8');
  return ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true);
}
function declaration(unit, name) {
  return unit.statements.find(n => (ts.isFunctionDeclaration(n) || ts.isClassDeclaration(n))
    && n.name?.text === name);
}
function methods(unit, type, names) {
  const cls = declaration(unit, type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
const commands = parse('commands.ts'), git = parse('git.ts'), artifacts = parse('artifactProvider.ts');
const source = [
  declaration(commands, 'RefItem').getText(), declaration(commands, 'TagDeleteItem').getText(),
  declaration(git, 'parseRefs').getText(), declaration(artifacts, 'sortRefByName').getText(),
  'class Provider {', ...declaration(artifacts, 'GitArtifactProvider').members.map(n => n.getText()),
  '} class Center {', methods(commands, 'CommandCenter', ['createTag', '_createTag', 'deleteTag',
    'deleteTag2', 'artifactGroupCreateTag', 'artifactDeleteTag', 'artifactCopyTagName', 'artifactCopyCommitHash']),
  '} class Repo {', methods(parse('repository.ts'), 'Repository', ['tag', 'deleteTag', 'getCommit']),
  '} class Git {', methods(git, 'Repository', ['tag', 'deleteTag']), '}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target: ts.ScriptTarget.ES2022, experimentalDecorators: true,
} }).outputText;

const config = { showReferenceDetails: true, commitShortHashLength: 9 };
const inputs = [], calls = [], clipboard = [], refresh = [];
const bindings = new Map();
let confirm, pick, historyChange, failure;
const mocks = {
  command: (id, options) => (_, key) => { assert(options.repository); bindings.set(id, key); },
  l10n: { t: (s, value) => s.replace('{0}', value) },
  RefType: { Head: 0, RemoteHead: 1, Tag: 2 }, Operation: { Tag: 'tag', DeleteTag: 'delete' },
  Icons: { tag: 'tag' }, Uri: { file: value => value }, coalesce: a => a.filter(Boolean),
  EventEmitter: class { fire(groups) { refresh.push(groups); } },
  filterEvent: () => () => {},
  workspace: { getConfiguration: () => ({ get: (key, fallback) => config[key] ?? fallback }) },
  env: { clipboard: { writeText: value => clipboard.push(value) } },
  window: {
    showInputBox(options) {
      assert(options.ignoreFocusOut);
      const [field, value] = inputs.shift();
      assert.equal(options.placeHolder, field);
      return value;
    },
    showWarningMessage(message, options, button) {
      assert.deepEqual(options, { modal: true });
      assert.equal(button, 'Delete Tag');
      calls.push(message);
      return confirm ? button : undefined;
    },
  },
};
const { Center, Repo, Git, Provider, parseRefs } = new Function(...Object.keys(mocks),
  code + '\nreturn {Center,Repo,Git,Provider,parseRefs};')(...Object.values(mocks));
const center = new Center(), repo = new Repo();
repo.repository = new Git();
repo.run = (_, fn) => fn();
repo.repository.exec = args => {
  calls.push(args);
  if (failure) throw failure;
};
repo.historyProvider = { onDidChangeHistoryItemRefs: fn => { historyChange = fn; } };
const provider = new Provider(repo, { error: (_, error) => { throw error; } });
function invoke(menu, id, ...args) {
  const entry = menus[menu].find(item => item.command === id);
  assert(entry && entry.when !== 'false', menu + ' ' + id);
  return center[bindings.get(id)](repo, ...args);
}
function check(...expected) {
  assert.deepEqual(calls.splice(0), expected);
  assert.equal(inputs.length, 0);
}
const commit = '1'.repeat(40), tagObject = '2'.repeat(40), head = '3'.repeat(40);
const name = 'release/版本', ref = 'refs/tags/' + name;
const row = { id: commit, references: [{ id: ref, name }] };
const artifactMenu = 'scm/artifact/context';
(async () => {
  for (const [menu, command, target] of [
    ['git.tags', 'git.createTag'], ['commandPalette', 'git.createTag'],
    ['scm/artifactGroup/context', 'git.repositories.createTag'],
    ['scm/historyItem/context', 'git.createTag', row],
  ]) {
    for (const value of [undefined, '']) {
      inputs.push(['Tag name', value]);
      await invoke(menu, command, target);
      check();
    }
    for (const message of [undefined, '', ' ', '发布 😀']) {
      inputs.push(['Tag name', name], ['Message', message]);
      await invoke(menu, command, target);
      check(['tag', ...(message ? ['-a', name, '-m', message] : [name]), ...(target ? [commit] : [])]);
    }
  }
  for (const [raw, sanitized] of [
    ['.start..v 1.lock', '-start-v-1-'], [' v1 ', '-v1-'],
    ['folder/.abc~^:*\\x/', 'folder-abc-----x-'], ['version.lock/sub.', 'version-sub-'],
  ]) {
    inputs.push(['Tag name', raw], ['Message', '']);
    await invoke('git.tags', 'git.createTag');
    check(['tag', sanitized]);
  }
  for (const invalid of ['duplicate', 'bad?name']) {
    inputs.push(['Tag name', invalid], ['Message', '']);
    failure = new Error('Git rejected tag');
    await assert.rejects(invoke('git.tags', 'git.createTag'), failure);
    check(['tag', invalid]);
    failure = undefined;
  }

  // Simulate for-each-ref fields for a lightweight and an annotated tag.
  let refs = parseRefs(['refs/tags/light', head, ''].join('\0') + '\n' +
    [ref, tagObject, commit, '', head, '', 'Alice', '', '1234', 'annotation', 'commit title'].join('\0'));
  repo.getRefs = query => {
    assert.equal(query.pattern, 'refs/tags');
    assert.equal(query.includeCommitDetails, config.showReferenceDetails);
    if (query.sort) assert.equal(query.sort, 'creatordate');
    return refs.slice();
  };
  const [artifact, light] = await provider.provideArtifacts('tags');
  assert.equal(artifact.id, ref);
  assert.equal(artifact.name, name);
  assert.equal(artifact.description, commit.slice(0, 9) + ' • commit title');
  assert.equal(light.description, head.slice(0, 9));
  repo.repository.getCommit = id => { assert.equal(id, ref); return { hash: commit }; };
  await invoke(artifactMenu, 'git.repositories.copyTagName', artifact);
  await invoke(artifactMenu, 'git.repositories.copyCommitHash', artifact);
  assert.deepEqual(clipboard, [name, commit]);
  for (const key of ['added', 'modified', 'removed']) {
    historyChange({ added: [], modified: [], removed: [], [key]: [artifact] });
  }
  assert.deepEqual(refresh, [['tags'], ['tags'], ['tags']]);

  const remove = ['tag', '-d', name];
  const warning = 'Are you sure you want to delete tag "' + name +
    '"? This action will permanently remove the tag reference from the repository.';
  for (confirm of [false, true]) {
    await invoke(artifactMenu, 'git.repositories.deleteTag', artifact);
    check(warning, ...(confirm ? [remove] : []));
  }
  await invoke('scm/historyItemRef/context', 'git.graph.deleteTag', row, 'refs/tags/stale');
  check();
  await invoke('scm/historyItemRef/context', 'git.graph.deleteTag', row, ref);
  check(remove);
  center.pickRef = async (items, placeholder) => {
    assert.equal(placeholder, 'Select a tag to delete');
    const choices = await items;
    if (!refs.length) assert.match(choices[0].label, /no tags/);
    else assert.equal(choices[1].refId, ref);
    return choices[pick];
  };
  await invoke('commandPalette', 'git.deleteTag');
  check();
  pick = 1;
  config.showReferenceDetails = false;
  await invoke('git.tags', 'git.deleteTag');
  check(remove);
  refs = [];
  pick = 0;
  await invoke('git.tags', 'git.deleteTag');
  check();
  console.log('PASS tag menus, HEAD/history lightweight and annotated argv, name and message cancellation, display, copy, refresh and local deletion');
})().catch(error => { console.error(error); process.exitCode = 1; });
