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

const { basename } = path.posix;
const code = ts.transpile(extract(source('publish'), 'sanitizeRepositoryName', 'getPick', 'publishRepository')
  + '\n({sanitizeRepositoryName,publishRepository})', {target:ts.ScriptTarget.ES2022});
async function exercise({cancel,denied,failPush,duplicate,existing,ssh,publicRepo} = {}) {
  const log = [];
  const folder = {fsPath:'/local/My Project'};
  let picks = 0, hidden = false;
  const created = {default_branch:'trunk',html_url:'https://github.com/fixture/My-Project',
    clone_url:'https://github.com/fixture/My-Project.git',ssh_url:'git@github.com:fixture/My-Project.git'};
  const octokit = {users:{getAuthenticated:async()=>({data:{login:'fixture'}})},repos:{
    get:async () => {
      if (duplicate) return {data:{full_name:'fixture/My-Project'}};
      throw new Error('missing');
    },
    createForAuthenticatedUser:async args=>{
      log.push(['create',args.name,args.private]);
      if(denied) throw new Error('denied');
      return {data:created};
    }
  }};
  const window = {
    createQuickPick:()=>({
      show(){}, dispose(){}, onDidChangeValue(){return {dispose(){}};},
      onDidAccept(fn){
        // The pinned loop waits for another pick after hiding. Interrupt
        // that second subscription rather than simulating endless hides.
        if (hidden) throw Error('waiting after hide');
        queueMicrotask(()=>{
          if (this.canSelectMany) {
            this.selectedItems=this.items.filter(i=>i.label==='keep.txt');
          } else if (picks++ || cancel) {
            if(duplicate) assert.match(this.items[0].label,/already exists/);
            hidden = true; return this.hide();
          } else this.selectedItems=[this.items[publicRepo?1:0]];
          fn();
        });
      },
      onDidHide(fn){ this.hide=fn; }
    }),
    withProgress:(_,fn)=>fn({report(){}}),
    showInformationMessage:async (_,action)=>action
  };
  const repository = {
    rootUri:folder,
    commit:async (msg,args)=>log.push(['commit',msg,args.all]),
    getBranch:async ()=>({name:existing?'feat/topic':'trunk'}),
    addRemote:async (...args)=>log.push(['remote',...args]),
    push:async (...args)=>{log.push(['push',...args]); if(failPush) throw new Error('rejected');}
  };
  const git = {repositories:[],init:async (_,args)=>{log.push(['init',args.defaultBranch]);return repository;}};
  const vscode = {
    window,l10n:{t:s=>s},ProgressLocation:{Notification:1},Uri:{joinPath:()=>'',parse:s=>s},
    commands:{executeCommand:async (...args)=>log.push(args)},
    workspace:{workspaceFolders:[{uri:folder}],getConfiguration:()=>({get:()=>ssh?'ssh':'https'}),
      fs:{stat:async()=>{throw new Error('absent');},readDirectory:async()=>[['.git'],['keep.txt'],['omit.txt']],
        writeFile:async (_,bytes)=>log.push(['ignore',Buffer.from(bytes).toString()])}}
  };
  const api=vm.runInNewContext(code,{vscode,getOctokit:async()=>octokit,basename,TextEncoder,isInCodespaces:()=>false});
  assert.equal(api.sanitizeRepositoryName(' New Name! '),'New-Name-');
  const run=api.publishRepository(git,existing?repository:undefined);
  if(denied || failPush) await assert.rejects(run,denied?/denied/:/rejected/);
  else if(cancel || duplicate) await assert.rejects(run,/waiting after hide/);
  else await run;
  return log;
}
(async()=>{
  const ok=await exercise();
  assert.deepEqual(ok,[
    ['ignore','/omit.txt'],['create','My-Project',true],['init','trunk'],['commit','first commit',true],
    ['remote','origin','https://github.com/fixture/My-Project.git'],['push','origin','trunk',true],
    ['vscode.open','https://github.com/fixture/My-Project']]);
  const old=await exercise({existing:true,ssh:true,publicRepo:true});
  assert.deepEqual(old.slice(0,3),[['create','My-Project',false],
    ['remote','origin','git@github.com:fixture/My-Project.git'],['push','origin','feat/topic',true]]);
  assert.deepEqual(await exercise({cancel:true}),[]);
  assert.deepEqual(await exercise({duplicate:true}),[]);
  assert.deepEqual(await exercise({denied:true}),ok.slice(0,2));
  assert.deepEqual(await exercise({failPush:true}),ok.slice(0,-1));
  console.log(JSON.stringify({ok,old,denied:'ignore remains',failPush:'no automatic cleanup',cancel:'no write',duplicate:'no write'}));
})().catch(error=>{console.error(error);process.exitCode=1;});
