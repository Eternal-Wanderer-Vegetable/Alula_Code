// Regenerate with the headless package pinned by Code-OSS 4bda7217.
const fs = require('node:fs');
const assert = require('node:assert/strict');
const { Terminal } = require('@xterm/headless');
assert.equal(require('@xterm/headless/package.json').version, '6.1.0-beta.303');

const cases = [
  ['normal', 10, 4, 'demo\r\nshell> ab\bC\rX\t!'],
  ['utf8', 6, 2, '\ufeffaéΩ\r\n½€'],
  ['pending', 4, 2, 'abcd'],
  ['wrap', 4, 3, 'abcde1234'],
  ['scroll', 4, 3, 'abcdefghijklmn'],
  ['linefeed', 4, 3, 'abcd\nX\nY'],
  ['position', 8, 4, 'abc\x1b[4;6H4\x1b[2A2\x1b[B3\x1b[3D<\x1b[1;2f@'],
  ['relative', 8, 4, 'a\x1b[0C+\x1b[2E*\x1b[F=\x1b[3d\x1b[0G/\x1b[99C>'],
  ['index', 6, 3, '12\x1bD3\x1bE4\x1bMA'],
  ['reverse', 6, 3, 'abc\r\x1bMnew'],
  ['erase-right', 6, 3, 'ABCDEF1234\x1b[1;4H\x1b[K\x1b[2;2H\x1b[2X'],
  ['erase-left', 6, 3, 'ABCDEF1234\x1b[1;2H\x1b[1K\x1b[2;4H\x1b[2K'],
  ['erase-below', 5, 3, 'abcdefghijklmn\x1b[2;3H\x1b[J'],
  ['erase-above', 5, 3, 'abcdefghijklmn\x1b[2;3H\x1b[1J'],
  ['erase-all', 5, 3, 'abcdefghijklmn\x1b[2J'],
  ['cancel', 8, 2, 'ok\x1b[123\x18!'],
  ['invalid', 8, 2, Buffer.from([97, 255, 98, 0xc3, 33, 99])],
  ['reset', 6, 2, 'lost\x1b[33\x1bcnew'],
  ['unknown', 8, 2, 'a\x1b[?123h\x1b]987;hide\x07b\x1bPqhide\x1b\\c'],
  // Windows 10.0.26300 x64, cmd /d /q /c "echo 0123456789ABC&echo Second&echo Third&echo Last"
  ['conpty', 12, 4, Buffer.from('1B5B3F39303031681B5B3F31303034681B5B3F32356C1B5B324A1B5B6D1B5B48303132333435363738394142430D0A1B5D303B433A5C77696E646F77735C53797374656D33325C636D642E657865071B5B3F3235685365636F6E640D0A54686972640D0A4C61737420202020202020200D1B5B3F393030316C1B5B3F313030346C0A', 'hex')],
];

// Exercise the right margin both before and after a wrap. Identical
// cursor coordinates can mask a different continuation flag on the next line.
const prefixes = ['1234', '1234567', '12345678', '123456789\x1b[2;1H', '123456789\x1b[2;4H'];
const controls = ['\b', '\t', '\n', '\r', '\x1bD', '\x1bE', '\x1bM'];
const csi = ['A','B','C','D','E','F','G','H','f','K','J','1K','1J','2J','2K','X','d','e','a'];
const ops = controls.concat(csi.map(s => '\x1b[' + s));
prefixes.forEach((prefix, i) => ops.forEach((op, j) =>
  cases.push(['margin-' + i + '-' + j, 4, 3, prefix + op])));

async function replay(cols, rows, data, step) {
  const term = new Terminal({cols, rows, scrollback: 0, allowProposedApi: true});
  try {
    for (let i = 0; i < data.length; i += step) {
      await new Promise(done => term.write(data.subarray(i, i + step), done));
    }
    const buf = term.buffer.active;
    const lines = Array.from({length: rows}, (_, y) => {
      const line = buf.getLine(y + buf.baseY);
      const cells = Array.from({length: cols}, (_, x) => line.getCell(x).getChars() || '\0');
      return [line.isWrapped, cells.join('')];
    });
    return {cursor: [buf.cursorX, buf.cursorY], lines};
  } finally {
    term.dispose();
  }
}

(async () => {
  const fixtures = [];
  for (const [name, cols, rows, input] of cases) {
    const bytes = Buffer.from(input);
    const result = await replay(cols, rows, bytes, bytes.length);
    assert.deepEqual(await replay(cols, rows, bytes, 1), result, name);
    fixtures.push(JSON.stringify({name, cols, rows, hex: bytes.toString('hex'), ...result}));
  }
  fs.writeFileSync(__filename.replace(/\.cjs$/, '.json'), '[\n' + fixtures.join(',\n') + '\n]\n');
})();
