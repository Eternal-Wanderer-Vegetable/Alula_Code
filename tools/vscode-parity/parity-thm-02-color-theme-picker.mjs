import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { resolve } from 'node:path';
import { pathToFileURL } from 'node:url';

const ref = process.argv[2];
if (!ref) throw new Error('Usage: node parity-thm-02-color-theme-picker.mjs <built pinned checkout>');
const catalog = JSON.parse(readFileSync('app/assets/bundled_color_themes/catalog.json', 'utf8'));
assert.equal(execFileSync('git', ['rev-parse', 'HEAD'], { cwd: ref, encoding: 'utf8' }).trim(),
  catalog.sourceRef);
const load = (path) => import(pathToFileURL(resolve(ref, 'out/vs', path)));
const { ConfigurationTarget } = await load('platform/configuration/common/configuration.js');
const { equals } = await load('base/common/objects.js');
const { default: ts } = await import(pathToFileURL(resolve(ref, 'node_modules/typescript/lib/typescript.js')));
const key = 'workbench.colorTheme';
function compiledMethod(path, className, methodName, bindings = {}) {
  const sourcePath = resolve(ref, 'out/vs', path);
  const source = ts.createSourceFile(sourcePath, readFileSync(sourcePath, 'utf8'),
    ts.ScriptTarget.Latest, true, ts.ScriptKind.JS);
  const definition = source.statements.find((node) => ts.isClassDeclaration(node) && node.name?.text === className);
  assert.ok(definition);
  const method = definition.members.find((node) => ts.isMethodDeclaration(node) && node.name.getText(source) === methodName);
  assert.ok(method);
  return new Function(...Object.keys(bindings), 'return ({' + method.getText(source) + '}).' + methodName)(
    ...Object.values(bindings));
}
const derive = compiledMethod('workbench/services/configuration/browser/configurationService.js',
  'WorkspaceService', 'deriveConfigurationTargets', { ConfigurationTarget, equals });
const writeConfiguration = compiledMethod('workbench/services/themes/common/themeConfiguration.js',
  'ThemeConfiguration', 'writeConfiguration', { ConfigurationTarget });
const cases = [
  ['unspecified', { value: 'Dark 2026' }, [ConfigurationTarget.USER]],
  ['user', { value: 'Dark 2026', userLocalValue: 'Dark 2026' }, [ConfigurationTarget.USER_LOCAL]],
  ['workspace', { value: 'Abyss', userLocalValue: 'Dark 2026', workspaceValue: 'Abyss' }, [ConfigurationTarget.WORKSPACE]],
  ['effective value unchanged', { value: 'Light 2026', workspaceValue: 'Light 2026' }, []],
];
for (const [label, inspected, expected] of cases) {
  const actual = derive.call({}, key, 'Light 2026', inspected);
  assert.deepEqual(actual, expected);
  console.log(label, actual.map((target) => ConfigurationTarget[target]));
}

const settingCalls = [];
const subject = {
  configurationService: {
    inspect: () => ({}),
    updateValue: (...args) => settingCalls.push(args),
  },
};
for (const target of ['preview', undefined, 'auto']) {
  await writeConfiguration.call(subject, key, 'Light 2026', target);
}
assert.deepEqual(settingCalls, [[key, 'Light 2026']]);
console.log('ThemeConfiguration preview/restore wrote 0 times, auto wrote without explicit target');

const defaults = new Set([catalog.defaults.vs, catalog.defaults['vs-dark']]);
for (const kinds of [['vs'], ['vs-dark'], ['hc-black', 'hc-light']]) {
  const group = catalog.themes.filter((entry) => kinds.includes(entry.uiTheme));
  const pinned = (a, b) => Number(defaults.has(b.id)) - Number(defaults.has(a.id));
  const locales = group.slice().sort((a, b) => pinned(a, b) || a.label.localeCompare(b.label));
  const compare = (a, b) => a < b ? -1 : Number(a > b);
  const shipped = group.slice().sort((a, b) => pinned(a, b) ||
    compare(a.label.toLowerCase(), b.label.toLowerCase()));
  assert.deepEqual(locales, shipped);
  console.log(kinds.join('/'), locales.map((entry) => entry.label));
}

const dart = readFileSync('app/lib/workbench/default_keybindings.g.dart', 'utf8');
for (const platform of ['windows', 'macOS', 'linux']) {
  const rows = JSON.parse(readFileSync(`app/assets/default_keybindings/${platform}.json`, 'utf8')).bindings
    .filter((row) => row.command === 'workbench.action.selectTheme');
  assert.equal(rows.length, 1);
  assert.equal(rows[0].when, undefined);
  const section = dart.split(`'${platform}': {`)[1].split('},')[0];
  assert.ok(section.includes(`"workbench.action.selectTheme": "${rows[0].key}"`));
  console.log(platform, rows[0].key);
}
