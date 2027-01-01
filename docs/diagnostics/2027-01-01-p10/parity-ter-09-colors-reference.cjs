// Use Electron and xterm versions from the pinned Code-OSS lockfile.
// Theme order, overrides and inherited defaults are listed in the report.
const {app, BrowserWindow, nativeImage} = require('electron');
const fs = require('node:fs');
const path = require('node:path');
const [modules,output] = process.argv.slice(2);
const prefix=path.join(output,'parity-ter-09-colors');
const root=path.join(modules,'@xterm');
const versions={xterm:'6.1.0-beta.304','addon-webgl':'0.20.0-beta.300'};
for (const [name,version] of Object.entries(versions)) {
  if(require(path.join(root,name,'package.json')).version!==version) throw Error(name);
}
if(process.versions.electron!=='43.8.3') throw Error('Electron version');
app.setPath('userData',fs.mkdtempSync(path.join(app.getPath('temp'),'alula-colors-')));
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
  const report=await web.executeJavaScript('('+render.toString()+')()');
  const tiles=[];
  for(const state of report.states){
    await web.executeJavaScript('window.applyTheme('+JSON.stringify(state.theme)+')');
    const tile=await web.capturePage({x:0,y:0,width:state.canvas.width,height:state.canvas.height});
    tiles.push(tile.toBitmap());
  }
  const image=nativeImage.createFromBitmap(Buffer.concat(tiles),{width:report.width,height:report.height});
  fs.writeFileSync(prefix+'-reference.png',image.toPNG());
  fs.writeFileSync(prefix+'-reference.json',JSON.stringify({versions,electron:process.versions.electron,...report},null,2)+'\n');
  view.destroy();
}

async function render(){
  const settings={fontFamily:'"Cascadia Code", monospace',fontSize:16,letterSpacing:1,lineHeight:1.15,
    cols:24,rows:5,scrollback:0,minimumContrastRatio:4.5,drawBoldTextInBrightColors:true,
    cursorStyle:'block',cursorInactiveStyle:'outline',cursorBlink:false};
  const themes=[
    ['Dark 2026','#191a1b','#cccccc','#cd3131','#f14c4c','#3994bc33','#3a3d41',null,'#bfbfbf','#191a1b'],
    ['Light 2026','#fafafd','#3b3b3b','#cd3131','#f14c4c','#0069cc26','#e5ebf1',null,'#202020','#ffffff'],
    ['Default High Contrast','#000000','#ffffff','#cd0000','#ff0000','#ffffff','#ffffffb3','#000000','#ffffff','#000000'],
    ['Default High Contrast Light','#ffffff','#292929','#cd3131','#cd3131','#0f4a85','#0f4a8580','#ffffff','#292929','#ffffff']
  ];
  const lines=['Default \x1b[31mRed \x1b[1mBold','\x1b[0;38;2;90;160;220mTrue \x1b[0;2mDim \x1b[0;7mInverse',
    '\x1b[0;38;2;61;62;63;48;2;62;63;64mContrast\x1b[0m','Selected text','Cursor '];
  const t=new Terminal({...settings,allowProposedApi:true});
  t.open(document.getElementById('grid'));
  t.loadAddon(new WebglAddon.WebglAddon());
  // Hidden windows cannot take OS focus. Initialize the unfocused cursor
  // through the same DOM focus events without touching the user's desktop.
  t.textarea.dispatchEvent(new FocusEvent('focus'));
  t.textarea.dispatchEvent(new FocusEvent('blur'));
  await new Promise(done=>t.write(lines.join('\r\n'),done));
  t.select(0,3,8);
  window.applyTheme=async theme=>{
    t.options.theme=theme;
    t.refresh(0,4);
    await new Promise(done=>setTimeout(done,500));
  };
  const states=[];
  for(const [id,background,foreground,red,brightRed,selectionBackground,
      selectionInactiveBackground,selectionForeground,cursor,cursorAccent] of themes){
    const theme={background,foreground,red,brightRed,selectionBackground,selectionInactiveBackground,
      selectionForeground:selectionForeground??undefined,cursor,cursorAccent};
    const d=t._core._renderService.dimensions.device;
    states.push({id,theme,canvas:d.canvas,cell:d.cell,selection:t.getSelection(),cursorX:t.buffer.active.cursorX});
  }
  await new Promise(done=>setTimeout(done,900));
  return {settings,lines,states,focused:document.hasFocus(),width:states[0].canvas.width,
    height:states.reduce((sum,s)=>sum+s.canvas.height,0),dpr:devicePixelRatio};
}
app.whenReady().then(capture).then(()=>app.quit()).catch(err=>{console.error(err);app.exit(1);});
