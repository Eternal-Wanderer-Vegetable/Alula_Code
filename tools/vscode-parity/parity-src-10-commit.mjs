import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { basename, join, resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

assert(process.argv[2], 'Usage: node tools/vscode-parity/parity-src-10-commit.mjs <built Code-OSS checkout>');
const reference = resolve(process.argv[2]);
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'], {
  encoding: 'utf8',
}).trim(), '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e');
globalThis.document = {
  createElement: () => ({ style: {}, classList: { add() {}, remove() {} }, appendChild() {} }),
  addEventListener() {}, removeEventListener() {}, querySelectorAll: () => [],
};
globalThis.window = Object.assign(new EventTarget(), {
  location: new URL('http://localhost'), document: globalThis.document,
});
globalThis.HTMLElement = class {};
globalThis.UIEvent = class extends globalThis.Event {};
globalThis.customElements = { get() {}, define() {} };
const load = path => import(pathToFileURL(join(reference, 'out/vs', path)));
const { ReplaceService } = await load('workbench/contrib/search/browser/replaceService.js');
const { UndoRedoService } = await load('platform/undoRedo/common/undoRedoService.js');
const { URI } = await load('base/common/uri.js');

const temp = await mkdtemp(join(tmpdir(), 'alula-src10-ref-'));
try {
  const urls = ['clean.txt', 'dirty.txt', 'failed.txt'].map(path => URI.file(join(temp, path)));
  const key = url => url.fsPath;
  const original = Buffer.from('\ufeffneedle\r\n😀\r\n');
  const expectedSave = Buffer.from('\ufeffEDIT\r\n😀\r\n');
  const modelText = new Map(urls.map(url => [key(url), 'needle\n😀\n']));
  modelText.set(key(urls[1]), 'needle\n😀\nunsaved\n');
  for (const url of urls) await writeFile(key(url), original);

  const calls = [];
  const unavailable = new Set([key(urls[2])]);
  const undo = new UndoRedoService({ confirm: async () => ({ confirmed: true }) },
    { warn: message => { throw new Error(message); } });
  const bulk = {
    async apply(edits) {
      calls.push('bulk');
      const before = new Map(modelText);
      for (const edit of edits) {
        assert.equal(edit.textEdit.range.startColumn, 1);
        assert.equal(edit.textEdit.range.endColumn, 7);
        const path = key(edit.resource);
        modelText.set(path, edit.textEdit.text + modelText.get(path).slice(6));
      }
      const resources = edits.map(edit => edit.resource);
      undo.pushElement({
        type: 1, label: 'Replace', code: 'replace', resources, confirmBeforeUndo: false,
        undo: () => { for (const [path, text] of before) modelText.set(path, text); },
        redo: () => {},
      });
    },
  };
  const textFiles = {
    files: {
      get(resource) {
        const path = key(resource);
        return {
          async save() {
            calls.push('save ' + basename(path));
            if (unavailable.has(path)) throw new Error('injected save failure');
            await writeFile(path, '\ufeff' + modelText.get(path).replaceAll('\n', '\r\n'));
          },
        };
      },
    },
  };
  const service = new ReplaceService(textFiles, undefined, undefined, bulk);
  const files = urls.map(resource => {
    const file = { id: () => 'FILE_MATCH_' + key(resource), resource, count: () => 1 };
    file.matches = () => [{
      id: () => 'MATCH_' + key(resource), parent: () => file,
      range: () => ({ startLineNumber: 1, startColumn: 1, endLineNumber: 1, endColumn: 7 }),
      replaceString: 'EDIT',
    }];
    return file;
  });
  await assert.rejects(service.replace(files), /injected save failure/);
  assert.equal(calls[0], 'bulk');
  assert.equal(calls.length, 4);
  assert.deepEqual(await readFile(key(urls[0])), expectedSave);
  assert.deepEqual(await readFile(key(urls[1])), Buffer.from('\ufeffEDIT\r\n😀\r\nunsaved\r\n'));
  assert.deepEqual(await readFile(key(urls[2])), original);
  assert(modelText.get(key(urls[2])).startsWith('EDIT'));
  unavailable.clear();
  await textFiles.files.get(urls[2]).save();
  assert.deepEqual(await readFile(key(urls[2])), expectedSave);
  await undo.undo(urls[0]);
  assert.equal(modelText.get(key(urls[1])), 'needle\n😀\nunsaved\n');
  assert.deepEqual(await readFile(key(urls[0])), expectedSave);
  console.log({ bulkBeforeSaves: true, dirtySaved: true, partial: true, retries: true, undoBuffer: true });
} finally {
  await rm(temp, { recursive: true, force: true });
}
