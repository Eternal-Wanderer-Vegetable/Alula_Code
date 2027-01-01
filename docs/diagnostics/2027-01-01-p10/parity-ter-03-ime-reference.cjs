// Use Electron and xterm versions from the pinned Code-OSS lockfile.
// Compare the same 64 x 10 grid, preedit and cursor as the native probe.
const {app, BrowserWindow, nativeImage} = require('electron');
const fs = require('node:fs');
const path = require('node:path');
const [modules,output] = process.argv.slice(2);
const prefix=path.join(output,'parity-ter-03-ime');
const root=path.join(modules,'@xterm');
const versions={xterm:'6.1.0-beta.304','addon-webgl':'0.20.0-beta.300'};
for (const [name,version] of Object.entries(versions)) {
  if(require(path.join(root,name,'package.json')).version!==version) throw Error(name);
}
if(process.versions.electron!=='43.8.3') throw Error('Electron version');
app.setPath('userData',fs.mkdtempSync(path.join(app.getPath('temp'),'alula-ime-')));
app.commandLine.appendSwitch('force-device-scale-factor','1');

async function capture() {
  const view=new BrowserWindow({show:false,width:800,height:600,useContentSize:true,
    webPreferences:{backgroundThrottling:false}});
  const web=view.webContents;
  await view.loadURL('data:text/html;charset=utf-8,'+encodeURIComponent(
    '<html lang="zh-Hans"><style>body{margin:0}</style><div id="grid"></div></html>'));
  await web.insertCSS(fs.readFileSync(path.join(root,'xterm/css/xterm.css'),'utf8'));
  for (const name of Object.keys(versions)) {
    await web.executeJavaScript(fs.readFileSync(path.join(root,name,'lib',name+'.js'),'utf8')+'\n;void 0;');
  }
  const actual=nativeImage.createFromPath(prefix+'-actual.png');
  const {pid,samples}=JSON.parse(fs.readFileSync(prefix+'-native.json','utf8'));
  const report=await web.executeJavaScript('('+render.toString()+')('+pid+')');
  const area={x:0,y:0,width:576,height:180};
  const reference=await web.capturePage(area);
  fs.writeFileSync(prefix+'-reference.png',reference.toPNG());
  const a=actual.toBitmap(), b=reference.toBitmap();
  if(a.length!==b.length||!a.length)throw Error('image dimensions');
  const delta=Buffer.alloc(a.length);
  let changed=0;
  for(let p=0;p<a.length;p+=4){
    for(let c=0;c<4;c++)delta[p+c]=Math.abs(a[p+c]-b[p+c]);
    if(delta.readUInt32LE(p))changed++;
    delta[p+3]=255;
  }
  fs.writeFileSync(prefix+'-diff.png',nativeImage.createFromBitmap(delta,area).toPNG());
  const data=await web.executeJavaScript('window.finish()');
  if(report.preedit.length||data.length!==1||data[0]!=='你好')throw Error('composition');
  const metrics={versions,electron:process.versions.electron,...report,data,actual:samples.find(s=>s.cursor),changed};
  fs.writeFileSync(prefix+'-reference.json',JSON.stringify(metrics,null,2)+'\n');
  view.destroy();
}

async function render(pid) {
  const settings={cols:64,rows:10,fontSize:14,fontFamily:'Consolas',lineHeight:1.1,
    letterSpacing:1,scrollback:0,cursorBlink:false,allowProposedApi:true};
  const t=new Terminal(settings);
  t.open(document.getElementById('grid'));
  t.loadAddon(new WebglAddon.WebglAddon());
  const pause=()=>new Promise(done=>setTimeout(done,250));
  await pause();
  const dims=()=>t._core._renderService.dimensions.css.cell;
  t.options.letterSpacing+=9-dims().width;
  t.options.lineHeight*=18/dims().height;
  await pause();
  await new Promise(done=>t.write('READY-'+pid+'\r\n',done));
  if(dims().width!==9||dims().height!==18)throw Error(JSON.stringify(dims()));
  const data=[];
  t.onData(s=>data.push(s));
  const e=t.textarea;
  const event=(name,data)=>e.dispatchEvent(new CompositionEvent(name,{data,bubbles:true}));
  event('compositionstart','');
  e.value='ni hao';
  event('compositionupdate',e.value);
  await pause();
  const rect=document.querySelector('.composition-view').getBoundingClientRect();
  window.finish=async()=>{
    e.value='你好';
    event('compositionend',e.value);
    await pause();
    return data;
  };
  return {cell:dims(),cursor:[t.buffer.active.cursorX,t.buffer.active.cursorY],
    rect:[rect.x,rect.y,rect.width,rect.height],dpr:devicePixelRatio,
    fontFamily:t.options.fontFamily,fontSize:t.options.fontSize,
    lineHeight:t.options.lineHeight,letterSpacing:t.options.letterSpacing,preedit:[...data]};
}
app.whenReady().then(capture).then(()=>app.quit()).catch(err=>{console.error(err);app.exit(1);});
