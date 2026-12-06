import { existsSync, readFileSync, readdirSync } from 'node:fs';

const [query, gate = ''] = process.argv.slice(2);
const matches = [];
for (const path of readdirSync('.').filter(path => path.endsWith('.txt')).sort()) {
  const lines = readFileSync(path, 'utf8').match(/[^\n]*\n|[^\n]+$/g) ?? [];
  for (const [index, text] of lines.entries()) {
    const offset = text.indexOf(query);
    if (offset === -1) continue;
    const start = Buffer.byteLength(text.slice(0, offset));
    matches.push({
      type: 'match',
      data: {
        path: { text: path }, lines: { text }, line_number: index + 1,
        submatches: [{ start, end: start + Buffer.byteLength(query), match: { text: query } }],
      },
    });
  }
}

const write = result => process.stdout.write(JSON.stringify(result) + '\n');
for (const result of matches.splice(0, 2)) write(result);
if (gate) {
  const expires = Date.now() + 20000;
  while (!existsSync(gate)) {
    if (Date.now() > expires) throw new Error('Fixture was never released or cancelled');
    await new Promise(resolve => setTimeout(resolve, 15));
  }
}
for (const result of matches) write(result);
