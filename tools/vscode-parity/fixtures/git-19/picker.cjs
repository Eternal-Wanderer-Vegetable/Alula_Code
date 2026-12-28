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

assert.equal(props['github.gitProtocol'].default, 'https');
const base = fs.readFileSync(path.join(ref,'extensions/git-base/src/remoteSource.ts'),'utf8');
assert.match(base, /remoteSources\.length === 0/);
assert.match(base, /return await pickProviderSource\(result.provider, options\)/);
assert.match(base, /if \(!url \|\| !options.branch\)/);
assert.match(fs.readFileSync(path.join(ext,'src/extension.ts'),'utf8'),
  /registerRemoteSourceProvider\(new GithubRemoteSourceProvider\(\)\)/);
const code = [
  extract(source('util'), 'getRepositoryFromQuery', 'getRepositoryFromUrl'),
  extract(source('remoteSourceProvider'), 'asRemoteSource', 'GithubRemoteSourceProvider'),
  'GithubRemoteSourceProvider'
].join('\n');
function row(name) {
  return { full_name: name, description: 'fixture', stargazers_count: 2,
    clone_url: 'https://github.com/'+name+'.git', ssh_url: 'git@github.com:'+name+'.git' };
}
let protocol = 'https', expired = false;
const alpha = row('alpha/sample'), beta = row('beta/sample');
const queries = [];
const octokit = {
  users: { getAuthenticated: () => ({data:{login:'fixture'}}) },
  repos: {
    listForAuthenticatedUser: options => {
      assert.deepEqual({...options},{username:'fixture',sort:'updated',per_page:100});
      return {data:[alpha]};
    },
    get: ({owner,repo}) => ({data:row(owner+'/'+repo)})
  },
  search: { repos: ({q,sort}) => {
    assert.equal(sort, 'stars');
    queries.push(q);
    if (q === 'limit fork:true') throw Error('rate limit');
    return {data:{items:q.startsWith('empty') ? [] : [beta,alpha]}};
  }}
};
const Provider = vm.runInNewContext(ts.transpileModule(code, {
  compilerOptions: { target: ts.ScriptTarget.ES2022 }
}).outputText, {
  workspace: { getConfiguration: () => ({get: key => key === 'gitProtocol' && protocol}) },
  getOctokit: () => { if (expired) throw Error('expired'); return octokit; }
});
async function run() {
  const p = new Provider();
  assert(p.supportsQuery);
  assert.equal((await p.getRemoteSources('empty')).length, 0);
  assert.equal((await p.getRemoteSources())[0].url, alpha.clone_url);
  assert.equal((await p.getRemoteSources('empty'))[0].url, alpha.clone_url);
  const matches = await p.getRemoteSources('beta/sample');
  assert.deepEqual(Array.from(matches, x=>x.url),[beta.clone_url,alpha.clone_url]);
  assert.deepEqual(queries,['empty fork:true','empty fork:true','user:beta+sample fork:true']);
  assert.equal(matches[0].detail,'fixture');
  assert.match(matches[0].description,/star-full/);
  protocol = 'ssh';
  for (const address of [beta.clone_url, beta.ssh_url]) {
    const hit = await p.getRemoteSources(address);
    assert.equal(hit.length,1);
    assert.equal(hit[0].url,beta.ssh_url);
  }
  await assert.rejects(p.getRemoteSources('limit'),/rate limit/);
  expired = true;
  await assert.rejects(p.getRemoteSources(),/expired/);
  console.log('picker: Git Base wiring, account list, owner search, empty, cache, URLs, SSH, rate limit and expiry passed');
}
run().catch(e => {console.error(e);process.exitCode=1;});
