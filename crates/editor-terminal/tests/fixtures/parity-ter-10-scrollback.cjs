// Pinned Code-OSS reference, not required by cargo test.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const {Terminal} = require('@xterm/headless');
const {Unicode11Addon} = require('@xterm/addon-unicode11');
assert.equal(require('@xterm/headless/package.json').version, '6.1.0-beta.303');
assert.equal(require('@xterm/addon-unicode11/package.json').version, '0.10.0-beta.301');

const numbered = '0\r\n1\r\n2\r\n3\r\n4\r\n5\r\n6\r\n7';
const cases = {
  zero: [0, numbered, {page:-1}, '\r\n8'],
  scroll: [6, numbered, {page:-1}, '\r\n8', '\r\n9', {page:-2}, {page:1}, {bottom:true}, '\r\nA'],
  shrink: [8, numbered, {limit:2}, {limit:0}, {limit:5}, '\r\n8'],
  clear: [8, numbered, '\x1b[2J', '\x1b[3J', '\r\nnew\r\nlast', {clear:true}],
  alt: [8, numbered, {page:-1}, '\x1b[?1049h\x1b[H'+numbered, {clear:true}, '\x1b[?1049l'],
  region: [8, numbered, '\x1b[2;3r\x1b[3;1H\r\nZ', '\x1b[r\x1b[S'],
  reflow: [32, '01.ABCDEFGHIJK\r\n02.中界abcdEFG\r\n03.abcdefgh\r\n$', {size:[5,3]}, {size:[12,3]}],
  wide: [32, '1234567中X\r\nabcde界界X\r\n$', {size:[6,3]}, {size:[11,3]}],
  height: [8, numbered, {size:[8,5]}, {size:[8,2]}],
};

(async () => {
  const records = [];
  for (const [name,[limit,...actions]] of Object.entries(cases)){
    const t = new Terminal({allowProposedApi:true,scrollback:limit,cols:8,rows:3});
    t.loadAddon(new Unicode11Addon());
    t.unicode.activeVersion='11';
    const frames=[];
    for (const action of actions){
      if (typeof action==='string') await new Promise(done=>t.write(Buffer.from(action),done));
      else if (action.page) t.scrollPages(action.page);
      else if (action.bottom) t.scrollToBottom();
      else if (action.clear) t.clear();
      else if (action.size) t.resize(...action.size);
      else t.options.scrollback=action.limit;
      const b=t.buffer.active;
      const lines=Array.from({length:b.length},(_,i)=>{
        const line=b.getLine(i);
        return [line.isWrapped,line.translateToString(true)];
      });
      frames.push({action,lines,base:b.baseY,view:b.viewportY,cursor:[b.cursorX,b.cursorY]});
    }
    records.push({name,limit,frames});
    t.dispose();
  }
  fs.writeFileSync(__filename.replace(/\.cjs$/,'.json'),'[\n'+records.map(c=>JSON.stringify(c)).join(',\n')+'\n]\n');
})();
