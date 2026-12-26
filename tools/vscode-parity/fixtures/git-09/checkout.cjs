// Invoke the pinned checkout paths with an in-memory Git and editor host.
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const ts = require('../../../../app/native/tsserver/typescript/lib/typescript.js');
const checkout = process.argv[2];
assert.equal(execFileSync('git', ['-C', checkout, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');

function parse(file) {
  const src = fs.readFileSync(path.join(checkout, 'extensions/git/src', file), 'utf8');
  return ts.createSourceFile(file, src, ts.ScriptTarget.Latest, true);
}
function methods(unit, type, names) {
  const cls = unit.statements.find(n => ts.isClassDeclaration(n) && n.name?.text === type);
  return names.map(key => cls.members.find(n => ts.isMethodDeclaration(n) && n.name.text === key).getText()).join('\n');
}
const commands = parse('commands.ts');
const sets = ts.createSourceFile('workingSet.ts', fs.readFileSync(path.join(checkout,
  'src/vs/workbench/contrib/scm/browser/workingSet.ts'),'utf8'),ts.ScriptTarget.Latest,true);
const source = [
  'class Center {', methods(commands,'CommandCenter',['checkout','checkout2','checkoutDetached',
    'checkoutDetached2','_checkout','artifactCheckout','artifactCheckoutDetached']),
  '} class Repo {',methods(parse('git.ts'),'Repository',['checkout']),
  '} class WorkingSets {',methods(sets,'SCMWorkingSetController',['_restoreWorkingSet']),'}',
].join('\n');
const code = ts.transpileModule(source, { compilerOptions: {
  target:ts.ScriptTarget.ES2022, experimentalDecorators:true,
} }).outputText;
const mocks = {
  command:()=>()=>{}, Uri:{file:x=>x}, Parts:{PANEL_PART:0},
  workspace:{getConfiguration:()=>({get:(_,fallback)=>fallback})},
  GitErrorCodes:{DirtyWorkTree:'dirty'},
};
const {Center,Repo,WorkingSets} = new Function(...Object.keys(mocks),
  code+'\nreturn {Center,Repo,WorkingSets};')(...Object.values(mocks));
const center = new Center(), git = new Repo(), working = new WorkingSets();
const id = '1'.repeat(40);
let tracking = [];
const calls = [];
git.exec = args => calls.push(args);
const repo = {
  checkout:(target,opts)=>git.checkout(target,[],opts),
  checkoutTracking:target=>git.checkout(target,[],{track:true}),
  findTrackingBranches:()=>tracking,
};
const local = {id:'refs/heads/main',name:'main'};
const remote = {id:'refs/remotes/origin/topic/part',name:'origin/topic/part'};
const tag = {id:'refs/tags/release',name:'release'};
const row = {id,references:[local,remote,tag]};
function check(...args) { assert.deepEqual(calls.pop(),['checkout','-q',...args]); }
(async()=>{
  await center.checkout(repo,local.name); check('main');
  await center.checkoutDetached(repo,id); check('--detach',id);
  await center.checkout2(repo,row,local.id); check('main');
  await center.checkout2(repo,row,remote.id); check('--track',remote.name);
  tracking=[{name:'renamed'}];
  await center.checkout2(repo,row,remote.id); check('renamed');
  await center.checkout2(repo,row,tag.id); check('release');
  await center.checkoutDetached2(repo,row); check('--detach',id);
  await center.artifactCheckout(repo,local); check('main');
  await center.artifactCheckoutDetached(repo,tag); check('--detach','release');
  await center.checkout2(repo,row,'refs/heads/removed');
  assert.equal(calls.length,0);
  git.exec=()=>{throw {stderr:'Please commit your changes or stash them before you switch branches.'};};
  await assert.rejects(git.checkout('other',[]),error=>error.gitErrorCode==='dirty');
  working._workingSets=new Map([['repo',{editorWorkingSets:new Map([['main','saved']])}]]);
  working.layoutService={hasFocus:()=>true};
  working.editorGroupsService={applyWorkingSet:(set,opts)=>calls.push([set,opts.preserveFocus])};
  for (const mode of ['current','empty']) {
    working.configurationService={getValue:()=>mode};
    await working._restoreWorkingSet('repo','other');
    await working._restoreWorkingSet('repo','main');
  }
  assert.deepEqual(calls,[['saved',true],['empty',true],['saved',true]]);
  console.log('PASS checkout commands, graph, remote tracking, dirty worktree and working sets');
})().catch(error=>{console.error(error);process.exitCode=1;});
