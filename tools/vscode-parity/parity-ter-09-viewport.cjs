// Run with the pinned xterm.js and playwright-core on NODE_PATH.
// The default CI suite runs without a browser or the Windows font files.
const assert = require('node:assert/strict');
const { chromium } = require('playwright-core');
const path = require('node:path');
const fs = require('node:fs');
assert.equal(require('@xterm/xterm/package.json').version, '6.1.0-beta.304');
const out = process.argv[2];
if (!out) throw new Error('Supply a capture directory');
const basename = path.join(out, 'parity-ter-09-viewport');
(async () => {
  const browser = await chromium.launch({ channel: 'msedge', headless: true });
  try {
    const page = await browser.newPage({ deviceScaleFactor: 1 });
    await page.addStyleTag({path:require.resolve('@xterm/xterm/css/xterm.css')});
    await page.addScriptTag({path:require.resolve('@xterm/xterm')});
    const data = await page.evaluate(async () => {
      const term = new Terminal({
        allowProposedApi: true, cols: 24, rows: 5, fontFamily: 'Consolas',
        fontSize: 14, lineHeight: 1, theme:{foreground:'#ffffff',background:'#000000'}
      });
      term.open(document.body);
      const input = '\x1b[?25lALULA  0123456789\r\n\x1b[44m        \x1b[42m        \x1b[41m        \x1b[0m\r\n' +
        'build   \x1b[38;2;81;220;140mpassed\x1b[0m\r\n\x1b[4mstatus\x1b[0m  ready\r\n> ';
      await new Promise(done => term.write(new TextEncoder().encode(input), done));
      await document.fonts.ready;
      await new Promise(done => requestAnimationFrame(()=>requestAnimationFrame(done)));
      const screen = document.querySelector('.xterm-screen').getBoundingClientRect();
      return {input,width:screen.width,height:screen.height,
        text:Array.from({length:5},(_,i)=>term.buffer.active.getLine(i).translateToString(true))};
    });
    console.log(browser.version(), data);
    await page.locator('.xterm-screen').screenshot({path:basename+'-reference.png'});
    fs.writeFileSync(basename+'-reference.json',JSON.stringify(data,null,2)+'\n');
  } finally {
    await browser.close();
  }
})();
