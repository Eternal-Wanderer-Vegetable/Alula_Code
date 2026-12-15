import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { writeFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const source = process.argv[2];
const output = process.argv[3] ?? fileURLToPath(
  new URL('../../scripts/html-language-server/php_symbols.json', import.meta.url));
if (!source) throw new Error('Provide the fixed Code-OSS checkout path');

const require = createRequire(import.meta.url);
const ts = require('../../app/native/tsserver/typescript/lib/typescript.js');
const pin = '4bda7217fc83e8e838b1edd9ebaf21bb9b498c7e';
if (execFileSync('git', ['-C', source, 'rev-parse', 'HEAD'], { encoding: 'utf8' }).trim() !== pin) {
  throw new Error('The Code-OSS checkout must be at ' + pin);
}

function readTable(relative) {
  const input = execFileSync('git', ['-C', source, 'show', pin + ':extensions/php-language-features/' + relative],
    { encoding: 'utf8' });
  const exports = {};
  const { outputText } = ts.transpileModule(input, {
    compilerOptions: { module: ts.ModuleKind.CommonJS },
  });
  // Only the two fixed upstream data declarations are evaluated.
  new Function('exports', outputText)(exports);
  return { exports, sha256: createHash('sha256').update(input).digest('hex') };
}

const globals = readTable('src/features/phpGlobals.ts');
const functions = readTable('src/features/phpGlobalFunctions.ts');
const tables = [
  ['variable', globals.exports.globalvariables],
  ['function', functions.exports.globalfunctions],
  ['constant', globals.exports.compiletimeconstants],
  ['keyword', globals.exports.keywords],
];
const metadata = {
  sourceCommit: pin,
  sourceSha256: { phpGlobals: globals.sha256, phpGlobalFunctions: functions.sha256 },
};
const header = JSON.stringify(metadata, null, 2).slice(0, -2);
const rows = tables.flatMap(([kind, records]) => Object.entries(records).map(([name, entry]) =>
  '    ' + JSON.stringify([name, kind, entry.description ?? null, entry.signature ?? null])));
writeFileSync(output, header + ',\n  "entries": [\n' + rows.join(',\n') + '\n  ]\n}\n', 'utf8');
