// Use Electron and xterm versions from the pinned Code-OSS lockfile.
// Compare the six type-ahead styles with the Flutter capture.
const {app, BrowserWindow, nativeImage} = require('electron');
const fs = require('node:fs');
const path = require('node:path');
const [modules,output] = process.argv.slice(2);
const prefix=path.join(output,'parity-ter-03-echo');
const root=path.join(modules,'@xterm');
const versions={xterm:'6.1.0-beta.304','addon-webgl':'0.20.0-beta.300'};
for (const [name,version] of Object.entries(versions)) {
  if(require(path.join(root,name,'package.json')).version!==version) throw Error(name);
}
if(process.versions.electron!=='43.8.3') throw Error('Electron version');
app.setPath('userData',fs.mkdtempSync(path.join(app.getPath('temp'),'alula-echo-')));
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
  const report=await web.executeJavaScript('('+render.toString()+')()');
  const area={x:0,y:0,width:216,height:108};
  const reference=await web.capturePage(area);
  fs.writeFileSync(prefix+'-reference.png',reference.toPNG());
  const a=actual.toBitmap(), b=reference.toBitmap();
  if(a.length!==b.length||!a.length)throw Error('image dimensions');
  const delta=Buffer.alloc(a.length);
  const rows=report.styles.map(()=>0);
  for(let p=0;p<a.length;p+=4){
    for(let c=0;c<4;c++)delta[p+c]=Math.abs(a[p+c]-b[p+c]);
    if(delta.readUInt32LE(p))rows[Math.floor(p/(4*216*18))]++;
    delta[p+3]=255;
  }
  fs.writeFileSync(prefix+'-diff.png',nativeImage.createFromBitmap(delta,area).toPNG());
  const metrics={versions,electron:process.versions.electron,...report,rows,changed:rows.reduce((a,b)=>a+b)};
  fs.writeFileSync(prefix+'-reference.json',JSON.stringify(metrics,null,2)+'\n');
  view.destroy();
}

async function render() {
  const settings={cols:24,rows:6,fontSize:14,fontFamily:'Consolas',lineHeight:1.1,
    letterSpacing:2,scrollback:0,cursorBlink:false,minimumContrastRatio:1,allowProposedApi:true,
    theme:{foreground:'#ffffff',background:'#000000'}};
  const t=new Terminal(settings);
  t.open(document.getElementById('grid'));
  t.loadAddon(new WebglAddon.WebglAddon());
  const pause=()=>new Promise(done=>setTimeout(done,350));
  await pause();
  const cell=t._core._renderService.dimensions.css.cell;
  if(cell.width!==9||cell.height!==18)throw Error(JSON.stringify(cell));
  // SGR choices from TypeAheadStyle._getArgs at the pinned revision.
  const styles=['bold','dim','italic','underlined','inverted','#ff0000'];
  const sgr=['1','2','3','4','7','38;2;255;0;0'];
  const lines=sgr.map(code=>'> a\x1b['+code+'mbcd 123\x1b[0m');
  await new Promise(done=>t.write('\x1b[?25l'+lines.join('\r\n'),done));
  await pause();
  return {settings,cell,styles,sgr,dpr:devicePixelRatio};
}
app.whenReady().then(capture).then(()=>app.quit()).catch(err=>{console.error(err);app.exit(1);});
