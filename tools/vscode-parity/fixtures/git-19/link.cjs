const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const ref = process.argv[2];
assert.equal(fs.readFileSync(path.join(ref, '.git/HEAD'), 'utf8').trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const ext = path.join(ref, 'extensions/github');
const { configuration } = JSON.parse(fs.readFileSync(path.join(ext, 'package.json'), 'utf8')).contributes;
const props = Object.assign({}, ...configuration.map(c => c.properties));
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

const { menus } = JSON.parse(fs.readFileSync(path.join(ext, 'package.json'), 'utf8')).contributes;
const entries = Object.entries(menus).flatMap(([id, items]) => items
  .filter(m => /copyVscodeDevLink|openOnGitHub|openOnVscodeDev/.test(m.command)).map(m => [id, m.command]));
const code = [
  extract(source('util'), 'getRepositoryFromUrl', 'repositoryHasGitHubRemote'),
  extract(source('links'), 'LinkType', 'isFileInRepo', 'getRepositoryForFile', 'extractContext',
    'getFileAndPosition', 'getRangeOrSelection', 'rangeString', 'encodeURIComponentExceptSlashes',
    'getLink', 'getCommitLink', 'getVscodeDevHost', 'ensurePublished'),
  extract(source('commands'), 'copyVscodeDevLink', 'openVscodeDevLink', 'openOnGitHub'),
  '({copyVscodeDevLink,openVscodeDevLink,openOnGitHub})'
].join('\n');
class Uri {
  constructor(path) { this.path = path; this.scheme = 'file'; }
  static parse(url) { return url; }
}
const lines = [], opened = [], prompts = [];
const window = {
  activeTextEditor: { document: { uri: new Uri('/r/中文 #.txt') },
    selection: { start: { line: 0, character: 2 }, end: { line: 2, character: 0 } } },
  showInformationMessage(message) { prompts.push(message); },
  showErrorMessage(message) { assert.fail(message); }
};
const vscode = { Uri, window, l10n: { t: s => s }, CancellationError: class extends Error {},
  env: { appName: 'Code', clipboard: { writeText: s => lines.push(s) }, openExternal: url => opened.push(url) } };
const api = vm.runInNewContext(ts.transpile(code, { target: ts.ScriptTarget.ES2022 }),
  { vscode, RefType: { Head: 1, RemoteHead: 2 } });
const state = {
  HEAD: { name: 'feat/分支', upstream: { remote: 'origin' }, type: 1 },
  remotes: [
    { name: 'unsafe', fetchUrl: 'https://user:fake@github.com/not/used' },
    { name: 'upstream', fetchUrl: 'git@github.com:Source/Repo.git' },
    { name: 'origin', fetchUrl: 'https://github.com/Fork/Repo.git' },
  ], workingTreeChanges: [], indexChanges: []
};
const sha = 'a'.repeat(40);
const repository = { state, rootUri: new Uri('/r'), status() {},
  getBranches({contains, remote}) {
    assert.equal(contains, sha);
    assert.equal(remote, true);
    return state.remotes.map(r => ({ type: 2, remote: r.name }));
  } };
const git = { repositories: [repository] };
(async () => {
  await api.copyVscodeDevLink(git, true);
  await api.copyVscodeDevLink(git, true, undefined, false);
  await api.copyVscodeDevLink(git, false);
  window.activeTextEditor.selection = { start: { line: 1 }, end: { line: 1 } };
  await api.copyVscodeDevLink(git, true);
  const branch = 'https://vscode.dev/github/Fork/Repo/blob/feat/%E5%88%86%E6%94%AF';
  const file = branch + '/%E4%B8%AD%E6%96%87%20%23.txt';
  assert.deepEqual(lines, [file + '#L1-L3', file, branch, file + '#L2']);
  state.HEAD.upstream = undefined;
  await api.copyVscodeDevLink(git, true);
  assert.equal(lines.length, 4);
  assert.match(prompts[0], /not published/);
  const url = await api.openVscodeDevLink(git);
  assert.equal(url, file.replace('Fork', 'Source'));
  await api.openOnGitHub(repository, sha);
  assert.deepEqual(opened, ['https://github.com/Source/Repo/commit/' + sha]);
  state.remotes = state.remotes.slice(0, 1);
  await api.openOnGitHub(repository, sha);
  assert.equal(opened.length, 1);
  assert.match(prompts[1], /No GitHub remotes/);
  console.log(JSON.stringify({lines, url, opened, prompts, entries}, null, 2));
})().catch(err => { console.error(err); process.exitCode = 1; });
