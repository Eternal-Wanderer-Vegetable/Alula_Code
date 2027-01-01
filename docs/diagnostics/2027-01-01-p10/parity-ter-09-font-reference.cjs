// Run with Electron 43.8.3. Pass the directory holding the pinned @xterm
// packages (node_modules) and a destination directory as positional arguments.
const { app, BrowserWindow } = require('electron');
const fs = require('node:fs');
const path = require('node:path');
const [modules, output] = process.argv.slice(2);
const root = path.join(modules, '@xterm');
const prefix = path.join(output, 'parity-ter-09-font');
const versions = {xterm: '6.1.0-beta.304', 'addon-webgl': '0.20.0-beta.300',
  'addon-ligatures': '0.11.0-beta.301'};
for (const [name, version] of Object.entries(versions)) {
  if (require(path.join(root, name, 'package.json')).version !== version) throw Error(name);
}
if (process.versions.electron !== '43.8.3') throw Error('Electron version');
app.setPath('userData', fs.mkdtempSync(path.join(app.getPath('temp'), 'alula-font-')));
app.commandLine.appendSwitch('force-device-scale-factor', '1');
async function capture() {
  const view = new BrowserWindow({show: false, width: 800, height: 480,
    useContentSize: true, backgroundColor: '#000000', webPreferences: {backgroundThrottling:false}});
  const web = view.webContents;
  await view.loadURL('data:text/html;charset=utf-8,' + encodeURIComponent(
    '<html lang="zh-Hans"><style>body{background:black;margin:0}</style><div id="grid"></div></html>'));
  await web.insertCSS(fs.readFileSync(path.join(root,'xterm/css/xterm.css'),'utf8'));
  for (const name of Object.keys(versions)) {
    await web.executeJavaScript(fs.readFileSync(path.join(root, name, 'lib',name+'.js'),'utf8')+'\n;void 0;');
  }
  const result = await web.executeJavaScript('('+render.toString()+')()');
  const image = await web.capturePage({x:0,y:0,width:result.width,height:result.height});
  fs.writeFileSync(prefix+'-reference.png',image.toPNG());
  fs.writeFileSync(prefix+'-reference.json',JSON.stringify({versions,electron:process.versions.electron,...result},null,2)+'\n');
  view.destroy();
}
async function render() {
  const settings = {fontFamily: '"Cascadia Code", NSimSun, monospace', fontSize:16,
    lineHeight:1.15, letterSpacing:1, cols:32, rows:5, scrollback:0};
  const terminal = new Terminal({...settings, allowProposedApi:true, theme:{foreground:'#ffffff',background:'#000000'}});
  terminal.open(document.getElementById('grid'));
  terminal.loadAddon(new LigaturesAddon.LigaturesAddon({
    fontFeatureSettings:'"calt" on',fallbackLigatures:['=>','->','===','!=']}));
  terminal.loadAddon(new WebglAddon.WebglAddon());
  await document.fonts.ready;
  const lines = ['Alula 01234 中英文','A\u0301 e\u0301\tTAB','=> -> === !=','┌───┬───┐ │ ═╬═','\x1b[1mBold\x1b[0m normal'];
  await new Promise(done=>terminal.write('\x1b[?25l'+lines.join('\r\n'),done));
  terminal.refresh(0,4);
  await new Promise(resolve=>setTimeout(resolve,1000));
  const d = terminal._core._renderService.dimensions;
  const ctx = new OffscreenCanvas(100,100).getContext('2d');
  ctx.font = settings.fontSize+'px '+settings.fontFamily;
  const m = ctx.measureText('W');
  return {settings, lines, dpr:devicePixelRatio, device:d.device,
    width:d.device.canvas.width,height:d.device.canvas.height,
    charWidth:m.width, ascent:m.fontBoundingBoxAscent,descent:m.fontBoundingBoxDescent,
    cells:lines.map((_,y)=>{
      const row = terminal.buffer.active.getLine(y);
      const cells=[];
      for(let x=0;x<settings.cols;x++) {
        const c=row.getCell(x);
        if (c.getWidth()) cells.push([x,c.getWidth(),c.getChars()||' ',!!c.isBold()]);
      }
      return cells;
    })};
}
app.whenReady().then(capture).then(()=>app.quit()).catch(e=>{console.error(e);app.exit(1);});
