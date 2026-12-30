// Offline reference generator. The checked-in JSON keeps normal tests JS-free.
const assert = require('node:assert/strict');
const fs = require('node:fs');
const { chromium } = require('playwright-core');
assert.equal(require('@xterm/xterm/package.json').version, '6.1.0-beta.304');

const cases = {
  flags: 'a\x1b[1;3;4;7;31;44mb\x1b[22;24mc\x1b[23;27md\x1b[39me\x1b[49mf',
  bright: '\x1b[2;5;8;9;93;105mA\x1b[25;28;29mB\x1b[1mC\x1b[22mD\x1b[mE',
  extended: '\x1b[38;5;0;48;5;255mZ\x1b[38;2;0;64;255;48;2;18;52;86;1mY\x1b[0mX',
  colon: '\x1b[38:2::1:2:3;48:5:128mA\x1b[38:2:4:5:6mB\x1b[0;32mC',
  erase: '\x1b[1;7;31;46mABC\r\x1b[2X',
  reset: '\x1b[4;33;46mold\x1bcnew',
  title: '\x1b]0;first\x07a\x1b]2;终端;📚\x1b\\b\x1b]1;icon\x07c',
  index: '\x1b]4;1;?;80;?\x07\x1b]4;1;#abc;80;rgb:f/8/0\x1b\\\x1b]4;1;?;80;?\x07\x1b]104;1\x07\x1b]4;1;?;80;?\x07\x1b]104\x1b\\\x1b]4;80;?\x07',
  special: '\x1b]10;#aabbcc;rgb:11/22/33;#13579bdf0246\x07\x1b]10;?;?;?\x1b\\\x1b]110\x07\x1b]111\x1b\\\x1b]112\x07\x1b]10;?;?;?\x07',
  unknown: 'A\x1b]999;payload\x07B\x1b]4;260;?;5;bad\x1b\\C',
};

(async () => {
  const browser = await chromium.launch({channel: 'msedge', headless: true});
  try {
    console.log(browser.version());
    const page = await browser.newPage();
    await page.addScriptTag({path: require.resolve('@xterm/xterm')});
    const results = [];
    for (const [name, input] of Object.entries(cases)) {
      const expected = await page.evaluate(async input => {
        const t = new Terminal({allowProposedApi: true, cols: 8, rows: 2, scrollback: 0});
        t.open(document.body);
        const titles = [];
        let reply = '';
        t.onTitleChange(title => titles.push(title));
        t.onData(data => { reply += data; });
        await new Promise(done => t.write(new TextEncoder().encode(input), done));
        const line = t.buffer.active.getLine(0);
        const cells = Array.from({length: 8}, (_, i) => {
          const c = line.getCell(i);
          const fg = c.isFgDefault() ? null : [c.isFgRGB() ? 'rgb' : 'index', c.getFgColor()];
          const bg = c.isBgDefault() ? null : [c.isBgRGB() ? 'rgb' : 'index', c.getBgColor()];
          const flags = [c.isBold(), c.isDim(), c.isItalic(), c.isUnderline(), c.isBlink(),
            c.isInverse(), c.isInvisible(), c.isStrikethrough()].map(x => x ? '1' : '0').join('');
          return [c.getChars(), flags, fg, bg];
        });
        t.dispose();
        return {cells, titles, reply};
      }, input);
      if (name === 'index' || name === 'special') assert.ok(expected.reply.length > 0);
      results.push({name, input, ...expected});
    }
    fs.writeFileSync(__filename.replace(/\.cjs$/, '.json'), '[\n' + results.map(r => JSON.stringify(r)).join(',\n') + '\n]\n');
  } finally {
    await browser.close();
  }
})();
