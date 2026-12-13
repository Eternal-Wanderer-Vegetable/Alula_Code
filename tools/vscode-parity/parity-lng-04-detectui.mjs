import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFile } from 'node:fs/promises';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const [reference] = process.argv.slice(2);
assert.ok(reference, 'Usage: node tools/vscode-parity/parity-lng-04-detectui.mjs <built-fixed-checkout>');
const revision = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
assert.equal(execFileSync('git', ['-C', reference, 'rev-parse', 'HEAD'],
  { encoding: 'utf8' }).trim(), revision);
const readSource = path => readFile(resolve(reference, 'src/vs/workbench', path), 'utf8');
const [contribution, picker, configuration, client, lock] = await Promise.all([
  readSource('contrib/languageDetection/browser/languageDetection.contribution.ts'),
  readSource('browser/parts/editor/editorStatus.ts'),
  readSource('browser/workbench.contribution.ts'),
  readSource('services/languageDetection/browser/languageDetectionWorkerServiceImpl.ts'),
  readFile(resolve(reference, 'package-lock.json'), 'utf8'),
]);
assert.match(contribution, /const detectLanguageCommandId = 'editor\.detectLanguage'/);
assert.match(contribution, /_id = 'status\.languageDetectionStatus'/);
assert.match(contribution, /ThrottledDelayer\(1000\)/);
assert.match(contribution, /editorUri\?\.scheme !== Schemas\.untitled/);
assert.match(contribution, /'jsonc': 'json'/);
assert.match(contribution, /KeyCode\.KeyD \| KeyMod\.Alt \| KeyMod\.Shift/);
assert.match(contribution, /Unable to detect editor language/);
assert.match(picker, /textModel\.getValueLength\(\) > 0\) \{\s+picks\.unshift\(autoDetectLanguage\)/);
assert.match(picker, /guessLanguageIdByFilepathOrFirstLine\(resource, textModel\.getLineContent\(1\)\)[\s\S]*?await languageDetectionService\.detectLanguage\(resource\)/);
assert.match(client, /if \(quickGuess\) \{\s+return quickGuess;\s+\}[\s\S]*?proxy\.\$detectLanguage/);
assert.match(configuration, /'workbench\.editor\.languageDetectionHints':[\s\S]*?untitledEditors': true/);
assert.match(configuration, /'workbench\.editor\.historyBasedLanguageDetection': \{\s+type: 'boolean',\s+default: true/);
assert.match(configuration, /'workbench\.editor\.preferHistoryBasedLanguageDetection': \{\s+type: 'boolean',\s+default: false/);
assert.doesNotMatch(lock, /node_modules\/vscode-regexp-languagedetection/);

const projection = await readFile(new URL('../../app/lib/workbench/default_keybindings.g.dart', import.meta.url), 'utf8');
for (const platform of ['windows', 'linux', 'macOS']) {
  const file = new URL('../../app/assets/default_keybindings/' + platform + '.json', import.meta.url);
  const catalog = JSON.parse(await readFile(file, 'utf8'));
  assert.equal(catalog.revision, revision);
  const rules = catalog.bindings.filter(row => row.command === 'editor.detectLanguage');
  assert.equal(rules.length, 1);
  const [rule] = rules;
  assert.equal(rule.key, 'shift+alt+d');
  assert.equal(rule.when, 'editorTextFocus && !notebookEditable');
  assert.equal(rule.dispatched, true);
  const section = projection.split("'" + platform + "': {")[1].split('  },')[0];
  assert.match(section, /"editor\.detectLanguage": "alt\+shift\+d"/);
}

const { LanguageDetectionWorker } = await import(pathToFileURL(resolve(reference,
  'out/vs/workbench/services/languageDetection/browser/languageDetectionWebWorker.js')));
const cases = [
  { prefer: false, neural: 'rust', historical: 'python', order: ['neural'], expected: 'rust' },
  { prefer: true, neural: 'rust', historical: 'python', order: ['history'], expected: 'python' },
  { prefer: true, neural: 'rust', order: ['history', 'neural'], expected: 'rust' },
  { prefer: false, historical: 'python', order: ['neural', 'history'], expected: 'python' },
  { prefer: true, order: ['history', 'neural'], expected: undefined },
];
for (const { prefer, neural, historical, order, expected } of cases) {
  const calls = [];
  const worker = Object.assign(Object.create(LanguageDetectionWorker.prototype), {
    getTextForDetection: () => 'fixture',
    async *detectLanguagesImpl() {
      calls.push('neural');
      if (neural) yield { languageId: neural, confidence: 1 };
    },
    async runRegexpModel() {
      calls.push('history');
      return historical;
    },
    _host: { $getLanguageId: async id => id, $sendTelemetryEvent: () => {} },
    modelIdToCoreId: new Map(),
  });
  assert.equal(await worker.$detectLanguage('fixture', undefined, prefer), expected);
  assert.deepEqual(calls, order);
}
console.log('Verified fixed command, picker, status contribution, 3 keymaps and 5 worker preference paths.');
