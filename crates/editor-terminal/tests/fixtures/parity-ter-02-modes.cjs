// Run with NODE_PATH containing the version in Code-OSS 4bda7217's lock.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const {Terminal} = require('@xterm/headless');
assert.equal(require('@xterm/headless/package.json').version, '6.1.0-beta.303');

const vim = require('./parity-ter-02-modes-vim.json');
const lines = 'aaa\r\nbbb\r\nccc\r\nddd\r\neee';
const cases = {
  vim: [40, 8, vim[0], [44, 10], vim[1], vim[2]],
  swap: [8, 5, 'main\x1b[?1049h', '\x1b[2;3Halt', [10,6], '\x1b[?1049l!', '\x1b[?47h', '\x1b[Hxyz\x1b[?47l', '\x1b[?1047h', '\x1b[?1047l'],
  saved: [8,5, '12\x1b7\x1b[3;5H3\x1b8Z', '\x1b[s\x1b[H-\x1b[u+', '\x1b[?1048h\x1b[H\x1b[?7l\x1b[?1048l*'],
  region: [8,5, lines, '\x1b[2;4r', '\x1b[4;2H\n4', '\x1b[2;1H\x1bM2', '\x1b[2S', '\x1b[T', '\x1b[4;2r', '\x1b[r'],
  origin: [8,5, lines, '\x1b[2;4r\x1b[?6h', '\x1b[2;2HZ', '\x1b[99B', '\x1b[99A', '\x1b[?6l'],
  rows: [8,5, lines, '\x1b[2;4r\x1b[3;2H\x1b[L', '\x1b[2M', '\x1b[5;3H\x1b[2L'],
  columns: [8,5, lines, "\x1b[2;4r\x1b[3;2H\x1b[2'}", "\x1b[1'~", '\x1b[P', '\x1b[2@'],
  edit: [8,5, 'abcdef\r\x1b[2C\x1b[4h!', '\x1b[4l\x1b[2P', '\x1b[99@'],
  wrap: [4,3, '1234', '\x1b[?7l567', '\x1b[?7h8', '\x1b[?45h\r\b', '\x1b[?45l'],
  input: [8,5, '\x1b[?1;66;1004;2004h\x1b[?25l', '\x1b[?9h', '\x1b[?1000h', '\x1b[?1002;1006h', '\x1b[?1003h', '\x1b[?1003;1006l', '\x1b[?1;66;1004;2004l\x1b[?25h', '\x1b=', '\x1b>'],
  reset: [8,5, 'main\x1b[?1049h\x1b[Halt\x1b[?1003;2004;1004;1h\x1b=\x1b[4h', '\x1bc'],
  resize: [8,5, 'home\x1b[?1049h\x1b[Halt', [6,4], '\x1b[?1049l'],
};

(async () => {
  const records = [];
  for (const [name, [cols, rows, ...actions]] of Object.entries(cases)) {
    const term = new Terminal({cols, rows, scrollback: 0, allowProposedApi: true});
    const frames = [];
    for (const action of actions) {
      if (Array.isArray(action)) term.resize(...action);
      else await new Promise(done => term.write(Buffer.from(action), done));
      const buf = term.buffer.active;
      const lines = Array.from({length: term.rows}, (_, i) => {
        const line = buf.getLine(buf.baseY + i);
        return [line.isWrapped, Array.from({length: term.cols}, (_, j) => line.getCell(j).getChars() || '\0').join('')];
      });
      frames.push({action, cursor: [buf.cursorX, buf.cursorY], type: buf.type, modes: term.modes, lines});
    }
    term.dispose();
    records.push({name, cols, rows, frames});
  }
  fs.writeFileSync(__filename.replace(/\.cjs$/, '.json'), '[\n' + records.map(r => JSON.stringify(r)).join(',\n') + '\n]\n');
})();
