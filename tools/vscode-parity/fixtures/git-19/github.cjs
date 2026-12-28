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

const old = JSON.parse(fs.readFileSync(path.join(ref, 'extensions/git/package.json'), 'utf8'))
  .contributes.configuration.properties['git.githubAuthentication'];
assert.match(old.markdownDeprecationMessage, /github\.gitAuthentication/);
assert.equal(old.default, undefined);
assert.equal(props['github.gitAuthentication'].default, true);
assert.equal(props['github.gitAuthentication'].scope, 'resource');
assert.equal(props['github.gitProtocol'].default, 'https');
assert.deepEqual(props['github.gitProtocol'].enum, ['https', 'ssh']);

const code = [
  extract(source('auth'), 'scopes', 'getSession'),
  extract(source('credentialProvider'), 'EmptyDisposable', 'GitHubCredentialProvider', 'GithubCredentialProviderManager'),
  extract(source('remoteSourceProvider'), 'asRemoteSource'),
  '({GithubCredentialProviderManager,asRemoteSource})'
].join('\n');
let changed, provider, reject = false, disposed = 0, requests = 0;
const settings = { 'git.githubAuthentication': false, gitProtocol: 'https' };
const workspace = {
  getConfiguration(section, resource) {
    assert.equal(section, 'github');
    return { get(key, fallback) {
      if (key === 'gitAuthentication') assert.equal(resource, null);
      return settings[key] ?? fallback;
    }};
  },
  onDidChangeConfiguration(cb) {
    changed = () => cb({ affectsConfiguration: k => k === 'github' });
    return { dispose() { changed = undefined; } };
  }
};
const authentication = { async getSession(service, scopes, options) {
  requests++;
  assert.equal(service, 'github');
  assert.deepEqual([...scopes], ['repo', 'workflow', 'user:email', 'read:user']);
  assert.equal(options.createIfNone, true);
  if (reject) throw new Error('cancelled');
  return { account: { id: '13' }, accessToken: 'fixture' };
}};
const { GithubCredentialProviderManager, asRemoteSource } = vm.runInNewContext(
  ts.transpileModule(code, { compilerOptions: { target: ts.ScriptTarget.ES2022 }}).outputText,
  { workspace, authentication });
async function run() {
  const manager = new GithubCredentialProviderManager({
    registerCredentialsProvider(value) {
      assert.equal(provider, undefined);
      provider = value;
      return { dispose() { provider = undefined; disposed++; } };
    }
  });
  assert(provider);
  changed();
  assert.equal(requests, 0);
  for (const authority of ['github.com.example.org', 'api.github.com', 'enterprise.invalid']) {
    assert.equal(await provider.getCredentials({ authority }), undefined);
  }
  assert.equal(requests, 0);
  for (const authority of ['github.com', 'GITHUB.COM:443', 'github.com:9443']) {
    const pair = await provider.getCredentials({ authority });
    assert.equal(pair.username, '13');
    assert.equal(pair.password, 'fixture');
  }
  reject = true;
  await assert.rejects(provider.getCredentials({ authority: 'github.com' }), /cancelled/);
  assert.equal(requests, 4);
  settings.gitAuthentication = false;
  changed();
  assert.equal(provider, undefined);
  settings.gitAuthentication = true;
  changed();
  assert(provider);
  manager.dispose();
  assert.equal(disposed, 2);
  assert.equal(changed, undefined);
  const item = { full_name: 'team/project', clone_url: 'https://github.com/team/project.git', ssh_url: 'git@github.com:team/project.git' };
  assert.equal(asRemoteSource(item).url, item.clone_url);
  settings.gitProtocol = 'ssh';
  assert.equal(asRemoteSource(item).url, item.ssh_url);
  console.log('github: fixed provider lifecycle, deprecated setting, host gate, scope request, cancellation and protocols passed');
}
run().catch(e => { console.error(e); process.exitCode = 1; });
