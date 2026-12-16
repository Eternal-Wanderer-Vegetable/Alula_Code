// Capture the pinned desktop entry, including commands absent from the manifest.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Module = require('node:module');
const {execFileSync} = require('node:child_process');
const root = path.resolve(process.argv[2]);
const revision = execFileSync('git',['-C',root,'rev-parse','HEAD'],{encoding:'utf8'}).trim();
assert.equal(revision,'4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const ext = path.join(root,'extensions/references-view');
const pkg = require(path.join(ext,'package.json'));
const {commands,menus,keybindings} = pkg.contributes;
assert.equal(commands.length,21);
const active = new Map();
let preference = 'peek';
let update;
let tree;
const contexts = {};
const api = {
  EventEmitter:class {event=()=>({dispose(){}});fire(){} dispose(){}},
  window:{createTreeView:(id,options)=>{tree=id;assert(options.showCollapseAll);return {};}},
  commands:{
    registerCommand(id,handler){
      assert(!active.has(id),id);
      active.set(id,handler);
      return {dispose:()=>active.delete(id)};
    },
    executeCommand(id,key,value){
      assert.equal(id,'setContext');
      contexts[key]=value;
    },
  },
  workspace:{
    getConfiguration:()=>({get:key=>{assert.equal(key,'references.preferredLocation');return preference;}}),
    onDidChangeConfiguration:fn=>{update=fn;return {dispose(){}};},
  },
};
const original=Module._load;
Module._load=function(request,...rest){return request==='vscode'?api:original.call(this,request,...rest);};
try {
  const contract = require(path.join(ext,pkg.main)).activate({
    subscriptions:[],workspaceState:{get:()=>undefined,update(){}},
  });
  assert.deepEqual(Object.keys(contract).sort(),['getInput','setInput']);
  assert.equal(contract.getInput(),undefined);
} finally { Module._load=original; }
assert.equal(tree,'references-view.tree');
const peek=[...active.keys()].sort();
preference='view';
update({affectsConfiguration:()=>true});
const view=[...active.keys()].sort();
preference='peek';
update({affectsConfiguration:()=>true});
assert.deepEqual([...active.keys()].sort(),peek);
const ids=commands.map(row=>row.command).sort();
assert.equal(new Set(ids).size,21);
const extras=['_references-view.showHistoryItem','references-view.find'];
assert.deepEqual(peek,[...ids,...extras].sort());
assert.deepEqual(view,[...peek,'editor.action.showReferences'].sort());
for(const row of [...Object.values(menus).flat(),...keybindings]) assert(ids.includes(row.command));
const rows=commands.map(({command,enablement})=>({
  command,enablement,
  menus:Object.entries(menus).flatMap(([menu,items])=>items
    .filter(item=>item.command===command).map(({when,group})=>({menu,when,group}))),
  keys:keybindings.filter(k=>k.command===command).map(({key,when})=>({key,when})),
}));
const result={revision,tree,contexts,peek,view,rows};
const target=path.join(__dirname,'fixtures/lng-20-refmap.json');
const content=JSON.stringify(result,null,2)+'\n';
if (process.argv.includes('--check')) assert.equal(fs.readFileSync(target,'utf8').replaceAll('\r\n','\n'),content);
else fs.writeFileSync(target,content);
console.log({tree,contexts,peek:peek.length,view:view.length,commands:ids.length,
  menus:Object.values(menus).flat().length,keys:keybindings.length});
