// Node 24. Pass the compiled Code-OSS root. No extension host or browser UI.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { registerHooks } from 'node:module';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

registerHooks({
  load(url, context, next) {
    return url.endsWith('.css')
      ? { format: 'module', source: '', shortCircuit: true }
      : next(url, context);
  },
});
globalThis.window = globalThis;
globalThis.location = { href: 'file:///' };
globalThis.HTMLElement = class {};
globalThis.customElements = { get() {}, define() {} };
const load = file => import(pathToFileURL(resolve(process.argv[2], 'out/vs/editor', file)).href);
const { InlineCompletionsModel } = await load('contrib/inlineCompletions/browser/model/inlineCompletionsModel.js');
const { DEFAULT_WORD_REGEXP } = await load('common/core/wordHelper.js');
const { Range } = await load('common/core/range.js');
const { createTextModel } = await load('test/common/testTextModel.js');
const cases = JSON.parse(readFileSync(new URL('./fixtures/lng-21-accept.json', import.meta.url)));

for (const { initial, suggestion, steps } of cases) {
  const model = createTextModel(initial);
  try {
    let rest = suggestion.replaceAll('\r\n', '\n');
    const start = model.getPositionAt(initial.length);
    for (const [kind, expected, referenceLength] of steps) {
      const before = model.getValue();
      const pos = model.getPositionAt(before.length);
      const events = [];
      let partial;
      let stops = 0;
      const completion = {
        editRange: Range.fromPositions(start, pos),
        addRef() {}, removeRef() {},
        reportPartialAccept(length, info, stats) {
          // The cumulative provider notification can differ from the UTF-16
          // length. stats.characters counts the current edit, not the prefix.
          const cumulativeUtf16 = model.getValue().length - initial.length;
          assert.equal(stats.characters, expected.length);
          partial = { acceptedLength: info.acceptedLength, characters: stats.characters, cumulativeUtf16 };
          assert.equal(length, info.acceptedLength);
          events.push([kind, length]);
        },
      };
      const editor = {
        getModel: () => model,
        getPosition: () => pos,
        pushUndoStop: () => stops++,
        edit: edit => model.applyEdits(edit.replacements),
        setSelections() {}, revealPositionInCenterIfOutsideViewport() {},
      };
      const ghost = { lineNumber: pos.lineNumber, parts: [{ column: pos.column, text: rest }], isEmpty: () => false };
      // Exercise the pinned word/line and partial edit paths. Observe delegation
      // to full accept at the last step without starting a workbench.
      const host = {
        textModel: model, _editor: editor,
        _positions: { get: () => [pos] },
        _languageConfigurationService: { getLanguageConfiguration: () => ({ wordDefinition: DEFAULT_WORD_REGEXP }) },
        inlineCompletionState: { get: () => ({ primaryGhostText: ghost, inlineSuggestion: completion }) },
        _getMetadata() {},
        _acceptNext: InlineCompletionsModel.prototype._acceptNext,
        accept() {
          model.applyEdits([{ range: Range.fromPositions(pos, pos), text: rest }]);
          events.push(['full', model.getValue().length - initial.length]);
        },
      };
      const name = kind === 'word' ? 'acceptNextWord' : 'acceptNextLine';
      await InlineCompletionsModel.prototype[name].call(host);
      assert.equal(model.getValue(), before + expected);
      rest = rest.slice(expected.length);
      assert.equal(stops, rest ? 1 : 0);
      assert.deepEqual(events, [[rest ? kind : 'full', referenceLength ?? (model.getValue().length - initial.length)]]);
      console.log(JSON.stringify({ kind, expected, events, partial, rest }));
    }
    assert.equal(rest, '');
  } finally {
    model.dispose();
  }
}
