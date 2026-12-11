import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const [ref, snapshots] = process.argv.slice(2);
const { getLanguageService, TextDocument } = await import(pathToFileURL(join(ref,
  'extensions/json-language-features/server/node_modules/vscode-json-languageservice/lib/esm/jsonLanguageService.js')));
const registered = JSON.parse(readFileSync(join(snapshots, 'settings-schema.json'), 'utf8'));
const valid = readFileSync(join(snapshots, 'native-settings.json'), 'utf8');
const invalid = valid
  .replace('#234567', 'not-a-color')
  .replace('bold underline', 'rainbow')
  .replace('"italic": true', '"italic": "yes"');
const schema = 'vscode://schemas/settings/theme-fixture';
const server = getLanguageService({
  schemaRequestService: async id => {
    if (!registered[id]) throw new Error('Missing native schema ' + id);
    return JSON.stringify(registered[id]);
  }
});
server.configure({schemas: [{uri: schema, fileMatch: ['settings.json']}]});
async function markers(source) {
  const doc = TextDocument.create(pathToFileURL(join(snapshots, 'settings.json')).href, 'jsonc', 1, source);
  const result = await server.doValidation(doc, server.parseJSONDocument(doc));
  return result.map(({range, message, severity}) =>
    ({text: doc.getText(range), range, message, severity}));
}
const good = await markers(valid);
const bad = await markers(invalid);
assert.deepEqual(good, []);
for (const value of ['"not-a-color"', '"rainbow"', '"yes"']) {
  assert.ok(bad.some(marker => marker.text === value), value);
}
console.log(JSON.stringify({valid: good, invalid: bad, repaired: await markers(valid)}, null, 2));
