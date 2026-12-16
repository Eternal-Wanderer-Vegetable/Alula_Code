// Run with node tools/vscode-parity/lng-21-ghost.mjs <compiled Code-OSS checkout>.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const root = resolve(process.argv[2], 'out/vs/editor');
const load = path => import(pathToFileURL(resolve(root, path)).href);
const { Range } = await load('common/core/range.js');
const { TextReplacement } = await load('common/core/edits/textEdit.js');
const { createTextModel } = await load('test/common/testTextModel.js');
const { computeGhostText } = await load('contrib/inlineCompletions/browser/model/computeGhostText.js');
await load('common/core/text/positionToOffset.js');

const fixture = JSON.parse(readFileSync(new URL('./fixtures/lng-21-ghost.json', import.meta.url)));
const source = fixture.initial.replaceAll('\r\n', '\n');
const model = createTextModel(source);
try {
  for (const [offset, items] of [[fixture.offsetUtf16, fixture.items], [source.length, fixture.atBlank]]) {
    const pos = model.getPositionAt(offset);
    const range = Range.fromPositions(pos, pos);
    for (const item of new Set(items.filter(Boolean))) {
      const text = item.replaceAll('\r\n', '\n');
      for (const mode of ['prefix', 'subword']) {
        const result = computeGhostText(new TextReplacement(range, text), model, mode);
        const rendered = result?.render(source, true);
        assert.equal(rendered, source.slice(0, offset) + '[' + text + ']' + source.slice(offset));
        console.log(JSON.stringify({ offset, mode, rendered }));
      }
    }
  }
  assert.equal(model.getValue(), source);
} finally {
  model.dispose();
}
