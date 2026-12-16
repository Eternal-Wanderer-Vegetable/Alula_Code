// Execute the pinned configuration-editing entry point against a recording API.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const Module = require('node:module');
const {execFileSync} = require('node:child_process');
const source = path.resolve(process.argv[2]);
const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git',['-C',source,'rev-parse','HEAD'],{encoding:'utf8'}).trim(),revision);
const hooks = [];
class Position {
  constructor(character) { this.character=character; this.line=0; }
  isEqual(pos) { return this.character===pos.character; }
  isBeforeOrEqual(pos) { return this.character<=pos.character; }
  isAfterOrEqual(pos) { return this.character>=pos.character; }
  isBefore(pos) { return this.character<pos.character; }
  translate(_,by) { return new Position(this.character+by); }
}
class Range {
  constructor(start,end){this.start=start;this.end=end;}
  with(start,end){return new Range(start??this.start,end??this.end);}
  contains(pos){return this.start.isBeforeOrEqual(pos)&&this.end.isAfterOrEqual(pos);}
  isEqual(range){return this.start.isEqual(range.start)&&this.end.isEqual(range.end);}
}
class SnippetString {
  constructor(value){this.value=value;}
  appendPlaceholder(value){this.value+='${1:'+value+'}';return this;}
  appendText(value){this.value+=value;return this;}
}
const register=kind=>(selector,provider,meta)=>hooks.push({kind,selector,provider,meta});
const api={
  Position, Range, SnippetString, l10n:{t:s=>s}, CompletionItemKind:{}, SymbolKind:{Object:18},
  CompletionItem:class {constructor(label){this.label=label;}},
  CompletionList:class {items=[];},
  SymbolInformation:class {constructor(name,kind,range){Object.assign(this,{name,kind,range});}},
  commands:{executeCommand:async name=>{assert.equal(name,'getContextKeyInfo');return [{key:'editorTextFocus',type:'boolean'}];}},
  extensions:{all:[{id:'vscode.json'},{id:'example.a'},{id:'example.b'}]},
  window:{registerProfileContentHandler:register('profile')},
  languages:{
    registerCompletionItemProvider:register('completion'),
    registerDocumentSymbolProvider:register('symbols'),
    match:(filter,doc)=>filter.language===doc.languageId&&doc.fileName.endsWith(filter.pattern.slice(2)),
    getLanguages:async()=>['dart','rust','json'],
  },
};
const original=Module._load;
Module._load=function(request,...args){return request==='vscode'?api:original.call(this,request,...args);};
try {
  require(path.join(source,'extensions/configuration-editing/out/configurationEditingMain.js')).activate({subscriptions:[]});
} finally {Module._load=original;}
assert.equal(hooks.filter(h=>h.kind==='completion').length,7);
console.log(JSON.stringify(hooks.map(({kind,selector,meta})=>({kind,selector,meta}))));
async function sample(file,fixture){
  const pos=new Position(fixture.indexOf('|'));
  const text=fixture.replace('|','');
  const doc={
    fileName:'/test/'+file,languageId:file==='package.json'?'json':'jsonc',
    offsetAt:p=>p.character, positionAt:i=>new Position(i),
    getText:r=>r?text.slice(r.start.character,r.end.character):text,
    getWordRangeAtPosition(p,regex){
      for(const match of text.matchAll(new RegExp(regex.source,'g'))){
        const span=new Range(new Position(match.index),new Position(match.index+match[0].length));
        if(span.contains(p))return span;
      }
    },
  };
  const rows=[];
  for(const hook of hooks.filter(h=>h.kind==='completion')){
    if(![hook.selector].flat().some(s=>(!s.language||s.language===doc.languageId)&&
        doc.fileName.endsWith(s.pattern.replace('**/','').replace('*','')))) continue;
    const result=await hook.provider.provideCompletionItems(doc,pos,{});
    for(const item of result?.items??result??[]){
      const range=item.range.replacing??item.range;
      rows.push([item.label,item.insertText?.value??item.insertText??item.label,
        item.insertText instanceof SnippetString,range.start.character,range.end.character]);
    }
  }
  return rows;
}
async function main(){
  const settings='settings.json';
  const sets={
    variables:await sample('tasks.json','{"command":"${fi|le}"}'),
    title:await sample(settings,'{"window.title":"|"}'),
    labels:await sample(settings,'{"workbench.editor.label.patterns":{"*":"|"}}'),
    associate:await sample(settings,'{"files.associations":{ | }}'),
    exclude:await sample(settings,'{"files.exclude":{ | }}'),
    excludeValue:await sample(settings,'{"files.exclude":{"*.js": | }}'),
    ports:await sample(settings,'{"remote.portsAttributes":{ | }}'),
  };
  assert.equal(sets.variables.length,17);
  assert.deepEqual(await sample('other.json','{"command":"|"}'),[]);
  assert.deepEqual(await sample('x.code-workspace','{"settings":{"x":"|"}}'),[]);
  assert.deepEqual(await sample('keybindings.json','[{"command":"un|known"}]'),[]);
  assert.equal((await sample('keybindings.json','[{"when":"ed|itorTextFocus"}]'))[0][0],'editorTextFocus');
  assert.deepEqual((await sample('extensions.json','{"recommendations":["example.a",|]}')).map(r=>r[0]),['example.b']);
  const dart=value=>JSON.stringify(value).replaceAll('$','\\$');
  const code=['// Generated by tools/vscode-parity/export-lng-20-config.cjs from Code-OSS '+revision+'.',
    '// Copyright Microsoft Corporation. MIT license in app/assets/bundled_grammars/VSCode-LICENSE.txt.',
    "part of 'configuration_proposals.dart';",'','const _templates = {'];
  for(const [group,rows] of Object.entries(sets)){
    assert(rows.length>0,group);
    console.log(group,rows.length,rows[0]);
    code.push('  '+dart(group)+': [');
    for(const [label,insert,snippet] of rows) code.push('    ('+dart(label)+', '+dart(insert)+', '+snippet+'),');
    code.push('  ],');
  }
  code.push('};','');
  fs.writeFileSync(path.join(__dirname,'../../app/lib/workbench/configuration_proposals.g.dart'),code.join('\n'));
}
main().catch(error=>{console.error(error);process.exitCode=1;});
