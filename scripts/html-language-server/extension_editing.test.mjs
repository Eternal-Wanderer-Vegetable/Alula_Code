import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { once } from 'node:events';
import { mkdtemp, rm, writeFile, unlink } from 'node:fs/promises';
import os from 'node:os';
import path from 'node:path';
import { test } from 'node:test';
import { setTimeout as delay } from 'node:timers/promises';
import { fileURLToPath, pathToFileURL } from 'node:url';
import { createMessageConnection, StreamMessageReader, StreamMessageWriter } from 'vscode-languageserver/node';
import { TextDocument } from 'vscode-languageserver-textdocument';
import { activationFixes, extensionDiagnostics, extensionSchema } from './extension_editing.mjs';

const data = {
  name:'demo', displayName:'%title%', description:'%title%', engines: { vscode:'^1.75.0' },
  activationEvents:['*','onCommand:demo','onNotebookSerializer:test'],
  contributes:{commands:[{command:'demo',title:'😀',enablement:'foo &&'}]},
};
const doc = text => TextDocument.create('file:///fixture/package.json','json',3,text);

test('engine gate, implicit events, image rules, when diagnostics and comma-safe edits', () => {
  const text = JSON.stringify({...data, icon:'http://test/icon.svg',badges:[{url:'badge.png'}],
    enabledApiProposals:['foo@1']},null,2).replaceAll('\n','\r\n');
  const source = doc(text);
  const issues = extensionDiagnostics(source);
  assert.equal(issues.length,8);
  assert.deepEqual(issues.filter(item => item.code).map(item=>item.code),['star-activation','redundant','reserved','when']);
  for (const item of issues.filter(item => ['reserved','redundant'].includes(item.code))) {
    const [fix] = activationFixes(source,item.range);
    const [change] = fix.edit.documentChanges;
    assert.equal(change.textDocument.version,3);
    const next = JSON.parse(TextDocument.applyEdits(source,change.edits));
    assert.equal(next.activationEvents.length,2);
    assert(!next.activationEvents.includes(JSON.parse(source.getText(item.range))));
  }
  assert.equal(extensionDiagnostics(doc(text.replace('^1.75.0','^1.74.0'))).length,6);
  assert.deepEqual(extensionDiagnostics(doc(text.replace('"vscode"','"node"'))),[]);
  assert.deepEqual(extensionDiagnostics(doc('{"engines":{"vscode":"*"},"activationEvents":[null,4]}')),[]);
  assert.deepEqual(JSON.parse(extensionSchema('vscode://schemas/vscode-extensions')).properties.contributes.properties.commands.oneOf.map(item=>item.type),['object','array']);
});

async function workspace(t, kind) {
  const folder = await mkdtemp(path.join(os.tmpdir(),'alula-ext-'));
  const uri = file => pathToFileURL(path.join(folder,file)).href;
  const file = fileURLToPath(new URL('./'+kind+'_server.mjs',import.meta.url));
  const child = spawn(process.execPath,[file],{cwd:folder,stdio:['pipe','pipe','inherit']});
  const exited = once(child,'exit');
  const raw = createMessageConnection(new StreamMessageReader(child.stdout),new StreamMessageWriter(child.stdin));
  const latest = new Map();
  raw.onNotification('textDocument/publishDiagnostics', event=>latest.set(event.uri,event));
  raw.listen();
  t.after(async()=>{
    if(child.exitCode===null)child.kill();
    await exited;
    raw.dispose();
    await rm(folder,{recursive:true,force:true,maxRetries:3});
  });
  const caps = await raw.sendRequest('initialize',{rootUri:uri(''),capabilities:{
    textDocument:{completion:{completionItem:{snippetSupport:true}}}
  }});
  await raw.sendNotification('initialized',{});
  function open(file,text,languageId=kind) {
    return raw.sendNotification('textDocument/didOpen',{textDocument:{uri:uri(file),languageId,text,version:1}});
  }
  async function wait(file,match) {
    for(let attempt=0;attempt<150;attempt++){
      const event=latest.get(uri(file));
      if(event&&match(event.diagnostics,event.version))return event.diagnostics;
      await delay(40);
    }
    assert.fail(JSON.stringify(latest.get(uri(file))));
  }
  return {raw,folder,uri,open,wait,capabilities:caps.capabilities};
}

test('live JSON worker merges schemas, resolves open NLS overlays and clears edited manifests',
  {timeout:20000}, async t=>{
    const {raw,folder,uri,open,wait,capabilities}=await workspace(t,'json');
    for(const key of ['codeActionProvider','definitionProvider','referencesProvider'])assert(capabilities[key]);
    const file='package.json';
    const text=JSON.stringify(data);
    const textDocument={uri:uri(file)};
    await open(file,text);
    await raw.sendNotification('workspace/didChangeConfiguration',{settings:{uri:uri(file),json:{packageSchemas:false}}});
    const issues=await wait(file,items=>items.some(item=>item.code==='reserved'));
    const target=issues.find(item=>item.code==='redundant');
    const fixes=await raw.sendRequest('textDocument/codeAction',{textDocument,range:target.range,context:{diagnostics:[target]}});
    assert.equal(fixes[0].title,'Remove activation event');
    const position={line:0,character:text.indexOf('%title%')+2};
    const definition=()=>raw.sendRequest('textDocument/definition',{textDocument,position});
    assert.deepEqual(await definition(),[]);
    const nls='package.nls.json';
    await writeFile(path.join(folder,nls),'\ufeff{\r\n"title":"Test"}');
    const [disk]=await definition();
    assert.equal(disk.range.start.line,1);
    await open(nls,'{"other":"😀","title":"Dirty"}');
    const [overlay]=await definition();
    assert.equal(overlay.range.start.character,14);
    for(const includeDeclaration of [true,false]){
      const refs=await raw.sendRequest('textDocument/references',{textDocument:{uri:uri(nls)},
        position:{line:0,character:16}, context:{includeDeclaration}});
      assert.equal(refs.length,includeDeclaration?3:2);
    }
    async function change(text,version) {
      await raw.sendNotification('textDocument/didChange',{textDocument:{...textDocument,version},contentChanges:[{text}]});
    }
    await change('{"engines":{"node":"18"}}',2);
    await wait(file,(items,version)=>version===2 && !items.some(item=>item.source==='extension-editing'));
    await change('{"contributes":{"commands":42}}',3);
    await wait(file,(items,version)=>version===3&&items.some(item=>item.message.includes('Expected "object"') && item.range.start.character===27));
    async function complete(prefix,suffix,version){
      await change(prefix+suffix,version);
      const result=await raw.sendRequest('textDocument/completion',{textDocument,position:{line:0,character:prefix.length}});
      return result.items;
    }
    assert((await complete('{"contributes":{','}}',4)).some(item=>item.label==='commands'));
    const langs=await complete('{"contributes":{"configurationDefaults":{"[ja',']":{}}}}',5);
    assert.equal(langs.find(item=>item.label==='javascript').textEdit.newText,'javascript]"');
    const defaults=await complete('{"contributes":{"configurationDefaults": ','}}',6);
    assert(defaults.some(item=>item.label==='Language specific editor settings'));
    await raw.sendNotification('textDocument/didClose',{textDocument});
    assert.deepEqual(await definition(),[]);
  });

test('README and CHANGELOG watch only sibling manifests, including creation and removal',
  {timeout:20000}, async t=>{
    const {folder,open,wait,raw,uri}=await workspace(t,'markdown');
    const filename=path.join(folder,'package.json');
    const files=['README.md','CHANGELOG.md'];
    for(const file of files){
      await open(file,'😀 ![x](image.png)\n\n<svg></svg>\n\n~~~\n![bad](bad.png)\n~~~');
      await wait(file,items=>!items.length);
    }
    await writeFile(filename,JSON.stringify(data));
    for(const file of files) await wait(file,items=>items.length===2);
    await writeFile(filename,JSON.stringify({...data,repository:{url:'https://example.org'}}));
    for(const file of files) await wait(file,items=>items.length===1);
    await unlink(filename);
    for(const file of files) {
      await wait(file,items=>items.length===0);
      await raw.sendNotification('textDocument/didClose',{textDocument:{uri:uri(file)}});
    }
  });

test('language configuration and icon, product icon and color theme selectors stay distinct',
  {timeout:20000}, async t => {
    const {raw,uri,open}=await workspace(t,'json');
    for (const [file,expected,other] of [
      ['example-language-configuration.json','brackets','iconDefinitions'],
      ['blue-icon-theme.json','folder','brackets'],
      ['blue-product-icon-theme.json','iconDefinitions','folder'],
      ['blue-color-theme.json','tokenColors','folder'],
    ]) {
      await open(file,'{}','jsonc');
      const result=await raw.sendRequest('textDocument/completion',{
        textDocument:{uri:uri(file)},position:{line:0,character:1},
      });
      assert(result.items.some(item=>item.label===expected),file);
      assert(!result.items.some(item=>item.label===other),file);
    }
  });
