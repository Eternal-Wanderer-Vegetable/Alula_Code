// Run the built desktop extension against a recording API and the SRC-12 fixture.
const assert = require('node:assert/strict');
const path = require('node:path');
const Module = require('node:module');
const {execFileSync} = require('node:child_process');
const fixture = require('./fixtures/src-12/search-editor.json');
const root = path.resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C',root,'rev-parse','HEAD'], {encoding:'utf8'}).trim(),
  '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
const extension = path.join(root,'extensions/search-result');
const pkg = require(path.join(extension,'package.json'));
assert.deepEqual(Object.keys(pkg.contributes).sort(), ['configurationDefaults','grammars','languages']);
assert.deepEqual(pkg.activationEvents,['onLanguage:search-result']);

class Position {
  constructor(line,character) {Object.assign(this,{line,character});}
}
class Range {
  constructor(a,b,c,d) {
    this.start = a instanceof Position ? a : new Position(a,b);
    this.end = b instanceof Position ? b : new Position(c,d);
  }
  contains(p) {return p.line === this.start.line && p.character >= this.start.character && p.character <= this.end.character;}
  union(other) {return new Range(this.start,other.end);}
}
const providers = {};
const commands = [];
const decorations = [];
const register = kind => (selector,provider,trigger) => {
  assert.deepEqual(selector,{language:'search-result', exclusive:true});
  assert(!providers[kind]);
  providers[kind] = provider;
  if (kind === 'completion') assert.equal(trigger,'#');
};
const source = '# Query: Needle😀\n# Flags: RegExp\n\n' + fixture.body;
const doc = {languageId:'search-result',uri:'file:///project/saved.code-search',version:1,
  getText:()=>source,lineAt:n=>({text:source.split('\n')[n]})};
const api = {
  Position,Range,SymbolKind:{File:0},
  DocumentLink:class {constructor(range,target){Object.assign(this,{range,target});}},
  DocumentSymbol:class {constructor(name,detail,kind,range){Object.assign(this,{name,range});}},
  Uri:{joinPath:(root,file)=>root+'/'+file},
  workspace:{workspaceFolders:[{name:'project',uri:'file:///project'}]},
  commands:{registerCommand:id=>commands.push(id)},
  window:{activeTextEditor:{document:doc,setDecorations:(style,rows)=>decorations.push([style,rows.length])},
    createTextEditorDecorationType:style=>style,onDidChangeActiveTextEditor:()=>({dispose(){}})},
  languages:{registerDefinitionProvider:register('definition'),registerCompletionItemProvider:register('completion'),
    registerDocumentLinkProvider:register('links'),registerDocumentSymbolProvider:register('symbols')},
};
async function main() {
  const load = Module._load;
  const ctx = {subscriptions:[]};
  Module._load = function(request,...rest){return request==='vscode'?api:load.call(this,request,...rest);};
  try {require(path.join(extension,pkg.main)).activate(ctx);} finally {Module._load=load;}
  assert.deepEqual(commands,[]);
  // The pinned regex consumes two spaces but isContext compares against one.
  assert.deepEqual(decorations,[[{opacity:'0.7'},0],[{fontWeight:'bold'},4]]);
  const links = await providers.links.provideDocumentLinks(doc);
  assert.equal(links.length,1);
  assert.equal(links[0].target,'file:///project/'+fixture.relative);
  const symbols = providers.symbols.provideDocumentSymbols(doc);
  assert.equal(symbols[0].name,fixture.relative);
  const at = (line,col)=>providers.definition.provideDefinition(doc,new Position(line,col));
  const lines = at(5,1).map(l=>l.targetSelectionRange.start.line);
  assert.deepEqual(lines,[1,2]);
  assert.deepEqual(at(7,20)[0].targetSelectionRange.start,new Position(1,15));
  const complete = (line,col)=>providers.completion.provideCompletionItems(doc,new Position(line,col)).map(x=>x.label);
  assert.deepEqual(complete(2,0),['# Including:','# Excluding:','# ContextLines:']);
  assert.deepEqual(complete(1,15),['CaseSensitive','IgnoreExcludeSettings','WordMatch']);
  assert.deepEqual(complete(5,0),[]);
  console.log(JSON.stringify({commands,providers:Object.keys(providers),decorations,links,symbols,lines}));
  for (const entry of ctx.subscriptions) entry?.dispose?.();
}
main().catch(e=>{console.error(e);process.exitCode=1;});
